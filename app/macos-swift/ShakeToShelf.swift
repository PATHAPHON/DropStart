import AppKit
import CoreGraphics
import Foundation

struct ShakeConfig: Equatable {
    let requiredReversals: Int
    let minReversalDistance: Double
    let timeWindow: TimeInterval
}

enum ShakeSensitivity: String, Codable, CaseIterable, Identifiable {
    case normal = "Default"
    case high = "High"
    case highest = "Highest"

    var id: String { rawValue }

    var config: ShakeConfig {
        switch self {
        case .normal:
            return ShakeConfig(requiredReversals: 4, minReversalDistance: 28.0, timeWindow: 0.65)
        case .high:
            return ShakeConfig(requiredReversals: 3, minReversalDistance: 20.0, timeWindow: 0.65)
        case .highest:
            return ShakeConfig(requiredReversals: 2, minReversalDistance: 14.0, timeWindow: 0.65)
        }
    }
}

struct ShakeDetector {
    private struct AxisState {
        var initialized = false
        var direction = 0
        var extreme = 0.0
        var anchor = 0.0
        var reversalTimestamps: [TimeInterval] = []
    }

    private(set) var config: ShakeConfig
    private(set) var hasTriggered = false
    private var xAxis = AxisState()
    private var yAxis = AxisState()

    init(config: ShakeConfig = ShakeSensitivity.normal.config) {
        self.config = config
    }

    mutating func record(point: CGPoint, timestamp: TimeInterval) -> Bool {
        guard !hasTriggered else { return false }
        let xTriggered = updateAxis(&xAxis, coord: Double(point.x), timestamp: timestamp)
        let yTriggered = updateAxis(&yAxis, coord: Double(point.y), timestamp: timestamp)
        if xTriggered || yTriggered {
            hasTriggered = true
            return true
        }
        return false
    }

    mutating func updateConfig(_ config: ShakeConfig) {
        self.config = config
        reset()
    }

    mutating func reset() {
        xAxis = AxisState()
        yAxis = AxisState()
        hasTriggered = false
    }

    private func prune(_ axis: inout AxisState, timestamp: TimeInterval) {
        axis.reversalTimestamps.removeAll { timestamp - $0 > config.timeWindow }
    }

    private func updateAxis(_ axis: inout AxisState, coord: Double, timestamp: TimeInterval) -> Bool {
        if !axis.initialized {
            axis.initialized = true
            axis.anchor = coord
            axis.extreme = coord
            axis.direction = 0
            return false
        }

        switch axis.direction {
        case 0:
            if abs(coord - axis.anchor) >= config.minReversalDistance {
                axis.direction = coord > axis.anchor ? 1 : -1
                axis.extreme = coord
            }
        case 1:
            if coord > axis.extreme {
                axis.extreme = coord
            } else if axis.extreme - coord >= config.minReversalDistance {
                axis.reversalTimestamps.append(timestamp)
                axis.direction = -1
                axis.anchor = axis.extreme
                axis.extreme = coord
            }
        case -1:
            if coord < axis.extreme {
                axis.extreme = coord
            } else if coord - axis.extreme >= config.minReversalDistance {
                axis.reversalTimestamps.append(timestamp)
                axis.direction = 1
                axis.anchor = axis.extreme
                axis.extreme = coord
            }
        default:
            axis.direction = 0
        }

        prune(&axis, timestamp: timestamp)
        return axis.reversalTimestamps.count >= config.requiredReversals
    }
}

@MainActor
final class ShakeDragMonitor {
    nonisolated(unsafe) private var globalMonitor: Any?
    nonisolated(unsafe) private var localMonitor: Any?
    private let dragPasteboard = NSPasteboard(name: .drag)
    private let onShake: () -> Void
    private var detector: ShakeDetector
    private var idleChangeCount = 0
    private var isDragSessionActive = false

    init(sensitivity: ShakeSensitivity = .normal, onShake: @escaping () -> Void) {
        self.detector = ShakeDetector(config: sensitivity.config)
        self.onShake = onShake
    }

    deinit {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
    }

    func start() {
        guard globalMonitor == nil && localMonitor == nil else { return }
        idleChangeCount = dragPasteboard.changeCount

        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            let type = event.type
            let timestamp = event.timestamp
            MainActor.assumeIsolated {
                self?.handleGlobalEvent(type: type, timestamp: timestamp)
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.resetDragState()
            }
            return event
        }
    }

    func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        resetDragState()
    }

    func updateSensitivity(_ sensitivity: ShakeSensitivity) {
        let newConfig = sensitivity.config
        guard newConfig != detector.config else { return }
        detector.updateConfig(newConfig)
    }

    private func resetDragState() {
        detector.reset()
        isDragSessionActive = false
        idleChangeCount = dragPasteboard.changeCount
    }

    private func handleGlobalEvent(type: NSEvent.EventType, timestamp: TimeInterval) {
        switch type {
        case .leftMouseDown, .leftMouseUp:
            resetDragState()
        case .leftMouseDragged:
            if !isDragSessionActive {
                guard dragPasteboard.changeCount != idleChangeCount,
                      !(dragPasteboard.types?.isEmpty ?? true)
                else { return }
                isDragSessionActive = true
            }
            if detector.record(point: NSEvent.mouseLocation, timestamp: timestamp) {
                onShake()
            }
        default:
            break
        }
    }
}
