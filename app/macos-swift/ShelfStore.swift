import AppKit
import Combine
import Foundation
import ServiceManagement

enum DefaultShelfLocation: String, Codable, CaseIterable, Identifiable {
    case nearCursor = "Near Cursor"
    case center = "Center"
    case topLeft = "Top Left Corner"
    case topRight = "Top Right Corner"
    case bottomLeft = "Bottom Left Corner"
    case bottomRight = "Bottom Right Corner"

    var id: String { rawValue }
}

struct AppSettings: Codable, Equatable {
    var launchAtLogin: Bool = false
    var defaultShelfLocation: DefaultShelfLocation = .nearCursor
    var shakeToActivate: Bool = true
    var shakeSensitivity: ShakeSensitivity = .normal

    init(
        launchAtLogin: Bool = false,
        defaultShelfLocation: DefaultShelfLocation = .nearCursor,
        shakeToActivate: Bool = true,
        shakeSensitivity: ShakeSensitivity = .normal
    ) {
        self.launchAtLogin = launchAtLogin
        self.defaultShelfLocation = defaultShelfLocation
        self.shakeToActivate = shakeToActivate
        self.shakeSensitivity = shakeSensitivity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        defaultShelfLocation = try container.decodeIfPresent(DefaultShelfLocation.self, forKey: .defaultShelfLocation) ?? .nearCursor
        shakeToActivate = try container.decodeIfPresent(Bool.self, forKey: .shakeToActivate) ?? true
        shakeSensitivity = try container.decodeIfPresent(ShakeSensitivity.self, forKey: .shakeSensitivity) ?? .normal
    }
}

struct ShelfItem: Identifiable, Codable, Equatable {
    let id: UUID
    let url: URL
    let name: String

    init(id: UUID = UUID(), url: URL) {
        self.id = id
        self.url = url.standardizedFileURL
        self.name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
    }
}

struct ShelfSession: Identifiable, Equatable {
    let id: UUID
    var title: String
    var items: [ShelfItem]
    let createdAt: Date

    init(id: UUID = UUID(), title: String = "Shelf", items: [ShelfItem] = [], createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.items = items
        self.createdAt = createdAt
    }

    var displayTitle: String {
        if items.isEmpty { return title }
        if items.count == 1 { return items[0].name }
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "tiff", "bmp", "svg"]
        if items.allSatisfy({ imageExts.contains($0.url.pathExtension.lowercased()) }) {
            return "\(items.count) Images"
        }
        return "\(items.count) Files"
    }
}

enum ShelfMetrics {
    static let compactWidth: CGFloat = 198
    static let compactHeight: CGFloat = 207
    static let dropBleed: CGFloat = 28
    static let cornerRadius: CGFloat = 24
    static let screenInset: CGFloat = 20
    static let stackPreviewSize: CGFloat = 100
    static let stackAnglesDegrees: [Double] = [0.0, -6.0, 8.0, -10.0]
    static let stackOpacityRange: Double = 0.8
    static let hoverScale: CGFloat = 1.0
    static let dropTargetScale: CGFloat = 1.125
    static let animationDuration: Double = 0.25
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published var shelves: [ShelfSession] = []
    @Published var settings: AppSettings {
        didSet {
            saveSettings()
            syncShakeMonitor()
        }
    }

    private var panelControllers: [UUID: FloatingShelfPanelController] = [:]
    private var shakeMonitor: ShakeDragMonitor?
    private let configURL: URL
    private let persistsToDisk: Bool
    private var shelfCounter = 0

    init(loadFromDisk: Bool = true) {
        self.persistsToDisk = loadFromDisk
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.configURL = appSupport
            .appendingPathComponent("DropStart", isDirectory: true)
            .appendingPathComponent("config.json")

        if loadFromDisk,
           let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data)
        {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }

        if loadFromDisk {
            self.shakeMonitor = ShakeDragMonitor(sensitivity: settings.shakeSensitivity) { [weak self] in
                self?.handleShakeTriggered()
            }
            syncShakeMonitor()
        }
    }

    @discardableResult
    func createShelf(
        with urls: [URL] = [],
        title: String? = nil,
        openPanel: Bool = true,
        forceNearCursor: Bool = false,
        animated: Bool = false
    ) -> ShelfSession {
        shelfCounter += 1
        let items = deduplicatedItems(from: urls)
        let session = ShelfSession(title: title ?? "Shelf \(shelfCounter)", items: items)
        shelves.insert(session, at: 0)

        if openPanel {
            let origin = nextPanelOrigin(index: shelves.count - 1, forceNearCursor: forceNearCursor)
            let controller = FloatingShelfPanelController(shelfID: session.id, store: self, origin: origin)
            panelControllers[session.id] = controller
            controller.show(animated: animated)
        }
        return session
    }

    func handleShakeTriggered() {
        createShelf(forceNearCursor: true, animated: true)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func syncShakeMonitor() {
        shakeMonitor?.updateSensitivity(settings.shakeSensitivity)
        if settings.shakeToActivate {
            shakeMonitor?.start()
        } else {
            shakeMonitor?.stop()
        }
    }

    func createShelfFromClipboard() {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty
        {
            createShelf(with: urls)
        } else {
            createShelf()
        }
    }

    func addItems(_ urls: [URL], to shelfID: UUID) {
        guard let idx = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        var existingPaths = Set(shelves[idx].items.map { $0.url.standardizedFileURL.path })
        for url in urls {
            let std = url.standardizedFileURL
            guard !existingPaths.contains(std.path) else { continue }
            existingPaths.insert(std.path)
            shelves[idx].items.append(ShelfItem(url: std))
        }
    }

    func removeItem(_ itemID: UUID, from shelfID: UUID) {
        guard let idx = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        shelves[idx].items.removeAll { $0.id == itemID }
    }

    func clearShelf(_ shelfID: UUID) {
        guard let idx = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        shelves[idx].items.removeAll()
    }

    func copyItems(in shelfID: UUID) {
        guard let shelf = shelves.first(where: { $0.id == shelfID }), !shelf.items.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(shelf.items.map { $0.url as NSURL })
    }

    func copyPaths(in shelfID: UUID) {
        guard let shelf = shelves.first(where: { $0.id == shelfID }), !shelf.items.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(shelf.items.map(\.url.path).joined(separator: "\n"), forType: .string)
    }

    func revealItems(in shelfID: UUID) {
        guard let shelf = shelves.first(where: { $0.id == shelfID }), !shelf.items.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(shelf.items.map(\.url))
    }

    func promptAddFiles(to shelfID: UUID) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.title = "Add Files to Shelf"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            addItems(panel.urls, to: shelfID)
        }
    }

    func pasteClipboardFiles(to shelfID: UUID) {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty
        {
            addItems(urls, to: shelfID)
        }
    }

    func focusShelf(_ shelfID: UUID) {
        guard let controller = panelControllers[shelfID] else {
            if shelves.contains(where: { $0.id == shelfID }) {
                let origin = nextPanelOrigin(index: 0)
                let controller = FloatingShelfPanelController(shelfID: shelfID, store: self, origin: origin)
                panelControllers[shelfID] = controller
                controller.show()
            }
            return
        }
        controller.show()
    }

    func closeShelf(_ shelfID: UUID) {
        panelControllers[shelfID]?.close()
        panelControllers.removeValue(forKey: shelfID)
        shelves.removeAll { $0.id == shelfID }
    }

    func closeAllShelves() {
        for controller in panelControllers.values {
            controller.close()
        }
        panelControllers.removeAll()
        shelves.removeAll()
    }

    func revealItem(_ item: ShelfItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func openItem(_ item: ShelfItem) {
        NSWorkspace.shared.open(item.url)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Keep UI state honest when running unsigned outside /Applications
                settings.launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }

    private func deduplicatedItems(from urls: [URL]) -> [ShelfItem] {
        var seen = Set<String>()
        var result: [ShelfItem] = []
        for url in urls {
            let std = url.standardizedFileURL
            if seen.insert(std.path).inserted {
                result.append(ShelfItem(url: std))
            }
        }
        return result
    }

    static func clampedShelfOrigin(
        for cursor: NSPoint,
        in visibleFrame: NSRect,
        size: NSSize = NSSize(width: ShelfMetrics.compactWidth, height: ShelfMetrics.compactHeight),
        inset: CGFloat = ShelfMetrics.screenInset,
        gap: CGFloat = 24
    ) -> NSPoint {
        let minX = visibleFrame.minX + inset
        let maxX = visibleFrame.maxX - size.width - inset
        let minY = visibleFrame.minY + inset
        let maxY = visibleFrame.maxY - size.height - inset

        func clampX(_ x: CGFloat) -> CGFloat { min(max(x, minX), maxX) }
        func clampY(_ y: CGFloat) -> CGFloat { min(max(y, minY), maxY) }

        let candidates: [NSPoint] = [
            // Right of cursor
            NSPoint(x: cursor.x + gap, y: clampY(cursor.y - size.height * 0.5)),
            // Left of cursor
            NSPoint(x: cursor.x - gap - size.width, y: clampY(cursor.y - size.height * 0.5)),
            // Above cursor
            NSPoint(x: clampX(cursor.x - size.width * 0.5), y: cursor.y + gap),
            // Below cursor
            NSPoint(x: clampX(cursor.x - size.width * 0.5), y: cursor.y - gap - size.height),
        ]

        let allowedRect = visibleFrame.insetBy(dx: inset, dy: inset)
        for origin in candidates {
            let rect = NSRect(origin: origin, size: size)
            if allowedRect.contains(rect) && !rect.contains(cursor) {
                return origin
            }
        }

        // Fallback on very tight displays: pick the side with the largest available space, clamped safely.
        let spaceRight = visibleFrame.maxX - cursor.x
        let spaceLeft = cursor.x - visibleFrame.minX
        let spaceAbove = visibleFrame.maxY - cursor.y
        let spaceBelow = cursor.y - visibleFrame.minY
        let best = max(spaceRight, spaceLeft, spaceAbove, spaceBelow)
        if best == spaceRight {
            return NSPoint(x: clampX(cursor.x + gap), y: clampY(cursor.y - size.height * 0.5))
        } else if best == spaceLeft {
            return NSPoint(x: clampX(cursor.x - gap - size.width), y: clampY(cursor.y - size.height * 0.5))
        } else if best == spaceAbove {
            return NSPoint(x: clampX(cursor.x - size.width * 0.5), y: clampY(cursor.y + gap))
        } else {
            return NSPoint(x: clampX(cursor.x - size.width * 0.5), y: clampY(cursor.y - gap - size.height))
        }
    }

    private func nextPanelOrigin(index: Int, forceNearCursor: Bool = false) -> NSPoint {
        let size = NSSize(width: ShelfMetrics.compactWidth, height: ShelfMetrics.compactHeight)
        let inset = ShelfMetrics.screenInset
        let cascade = CGFloat(index % 5) * 24

        if forceNearCursor || settings.defaultShelfLocation == .nearCursor {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            return Self.clampedShelfOrigin(for: mouse, in: visible, size: size, inset: inset)
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        var origin: NSPoint
        switch settings.defaultShelfLocation {
        case .nearCursor:
            return Self.clampedShelfOrigin(for: NSEvent.mouseLocation, in: visible, size: size, inset: inset)
        case .center:
            origin = NSPoint(
                x: visible.midX - size.width * 0.5 + cascade,
                y: visible.midY - size.height * 0.5 - cascade
            )
        case .topLeft:
            origin = NSPoint(
                x: visible.minX + inset + cascade,
                y: visible.maxY - size.height - inset - cascade
            )
        case .topRight:
            origin = NSPoint(
                x: visible.maxX - size.width - inset - cascade,
                y: visible.maxY - size.height - inset - cascade
            )
        case .bottomLeft:
            origin = NSPoint(
                x: visible.minX + inset + cascade,
                y: visible.minY + inset + cascade
            )
        case .bottomRight:
            origin = NSPoint(
                x: visible.maxX - size.width - inset - cascade,
                y: visible.minY + inset + cascade
            )
        }

        origin.x = min(max(origin.x, visible.minX + inset), visible.maxX - size.width - inset)
        origin.y = min(max(origin.y, visible.minY + inset), visible.maxY - size.height - inset)
        return origin
    }

    private func saveSettings() {
        guard persistsToDisk else { return }
        let dir = configURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: configURL, options: .atomic)
        }
    }
}
