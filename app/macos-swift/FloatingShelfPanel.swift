import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = cornerRadius > 0
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.masksToBounds = cornerRadius > 0
    }
}

private final class FloatingShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func mouseDown(with event: NSEvent) {
        performDrag(with: event)
    }
}

@MainActor
final class FloatingShelfPanelController {
    private static let springDampingRatio = 0.48
    private static let springNaturalFrequency = 21.0
    private static let springDuration = 0.41
    private static let reducedMotionDuration = 0.2
    private static let minFrameDimension: CGFloat = 4.0

    private let shelfID: UUID
    private let panel: FloatingShelfPanel
    private let hostingView: NSHostingView<AnyView>
    private let targetFrame: NSRect
    private var entranceTimer: Timer?

    init(shelfID: UUID, store: ShelfStore, origin: NSPoint) {
        self.shelfID = shelfID
        let rect = NSRect(
            x: origin.x,
            y: origin.y,
            width: ShelfMetrics.compactWidth,
            height: ShelfMetrics.compactHeight
        )
        self.targetFrame = rect
        let panel = FloatingShelfPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false

        let containerView = NSView(frame: NSRect(origin: .zero, size: rect.size))
        containerView.wantsLayer = true
        let rootView = AnyView(
            FloatingShelfView(shelfID: shelfID, store: store)
                .preferredColorScheme(.dark)
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: rect.size)
        hostingView.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        hostingView.wantsLayer = true
        containerView.addSubview(hostingView)
        panel.contentView = containerView
        self.hostingView = hostingView
        self.panel = panel
    }

    func show(animated: Bool = false) {
        let wasAnimating = entranceTimer != nil
        entranceTimer?.invalidate()
        entranceTimer = nil

        guard animated else {
            if wasAnimating {
                panel.setFrame(targetFrame, display: true)
            }
            applyContentScale(1.0)
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let duration = reduceMotion ? Self.reducedMotionDuration : Self.springDuration
        if reduceMotion {
            panel.setFrame(targetFrame, display: true)
            applyContentScale(1.0)
        } else {
            panel.setFrame(centeredFrame(scale: 0.0), display: true)
            applyContentScale(0.02)
        }
        panel.alphaValue = 0.0
        panel.orderFrontRegardless()

        let startTime = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                let elapsed = CACurrentMediaTime() - startTime
                if elapsed >= duration {
                    timer.invalidate()
                    self.entranceTimer = nil
                    self.panel.setFrame(self.targetFrame, display: true)
                    self.applyContentScale(1.0)
                    self.panel.alphaValue = 1.0
                    return
                }

                let progress = min(1.0, max(0.0, elapsed / duration))
                if !reduceMotion {
                    let scale = max(0.02, Self.springStepResponse(at: elapsed))
                    self.panel.setFrame(self.centeredFrame(scale: scale), display: true)
                    self.applyContentScale(scale)
                }
                self.panel.alphaValue = progress
            }
        }
        entranceTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func close() {
        entranceTimer?.invalidate()
        entranceTimer = nil
        panel.orderOut(nil)
        panel.close()
    }

    private func applyContentScale(_ scale: Double) {
        guard let layer = hostingView.layer else { return }
        if abs(scale - 1.0) < 0.0001 {
            layer.transform = CATransform3DIdentity
            return
        }
        let cx = hostingView.bounds.midX
        let cy = hostingView.bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        layer.transform = t
    }

    private func centeredFrame(scale: Double) -> NSRect {
        let width = max(Self.minFrameDimension, targetFrame.width * scale)
        let height = max(Self.minFrameDimension, targetFrame.height * scale)
        return NSRect(
            x: targetFrame.midX - width * 0.5,
            y: targetFrame.midY - height * 0.5,
            width: width,
            height: height
        )
    }

    private static func springStepResponse(at time: TimeInterval) -> Double {
        let zeta = springDampingRatio
        let wn = springNaturalFrequency
        let sqrtTerm = sqrt(1.0 - zeta * zeta)
        let wd = wn * sqrtTerm
        let decay = exp(-zeta * wn * time)
        return 1.0 - decay * (cos(wd * time) + (zeta / sqrtTerm) * sin(wd * time))
    }
}

struct FloatingShelfView: View {
    let shelfID: UUID
    @ObservedObject var store: ShelfStore
    var staticSnapshot: Bool = false

    @State private var isDropTargeted = false
    @State private var isHovered = false

    private var shelf: ShelfSession? {
        store.shelves.first(where: { $0.id == shelfID })
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ShelfMetrics.cornerRadius, style: .continuous)

        ZStack {
            if staticSnapshot {
                LinearGradient(
                    colors: [
                        Color(red: 0.16, green: 0.18, blue: 0.24),
                        Color(red: 0.10, green: 0.11, blue: 0.15),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                VisualEffectView(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    cornerRadius: ShelfMetrics.cornerRadius
                )
                Color.black.opacity(0.18)
            }

            VStack(spacing: 0) {
                HStack {
                    if let count = shelf?.items.count, count > 0 {
                        Text("\(count)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.accentColor.opacity(0.85)))
                    }
                    Spacer()
                    Button {
                        store.closeShelf(shelfID)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(isHovered || staticSnapshot ? 0.85 : 0.45))
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .help("Close shelf")
                }
                .padding(.horizontal, 12)
                .padding(.top, 11)

                Spacer()

                if let items = shelf?.items, !items.isEmpty {
                    fannedStack(for: items)
                        .frame(width: ShelfMetrics.stackPreviewSize, height: ShelfMetrics.stackPreviewSize)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            if let first = items.first {
                                store.revealItem(first)
                            }
                        }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.65))
                        Text(isDropTargeted ? "Release to add" : "Drop files here")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }

                Spacer()

                Text(shelf?.displayTitle ?? "Shelf")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
            }
        }
        .frame(width: ShelfMetrics.compactWidth, height: ShelfMetrics.compactHeight)
        .clipShape(shape)
        .overlay(
            shape.stroke(
                isDropTargeted ? Color.accentColor : Color.white.opacity(0.18),
                style: StrokeStyle(
                    lineWidth: isDropTargeted ? 2.5 : 1,
                    dash: (shelf?.items.isEmpty ?? true) && !isDropTargeted ? [6, 4] : []
                )
            )
        )
        .scaleEffect(scaleFactor)
        .animation(.easeOut(duration: ShelfMetrics.animationDuration), value: isDropTargeted)
        .animation(.easeOut(duration: ShelfMetrics.animationDuration), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var scaleFactor: CGFloat {
        if staticSnapshot { return 1.0 }
        if isDropTargeted { return ShelfMetrics.dropTargetScale }
        if isHovered { return ShelfMetrics.hoverScale }
        return 1.0
    }

    @ViewBuilder
    private func fannedStack(for items: [ShelfItem]) -> some View {
        let visible = Array(items.prefix(4))
        let count = visible.count
        let opacityStep = count > 3 ? ShelfMetrics.stackOpacityRange / Double(count) : 0.0

        ZStack {
            ForEach(Array(visible.enumerated().reversed()), id: \.element.id) { index, item in
                let angle = index < ShelfMetrics.stackAnglesDegrees.count
                    ? ShelfMetrics.stackAnglesDegrees[index]
                    : 0.0
                let opacity = max(0.25, 1.0 - Double(index) * opacityStep)

                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.22, green: 0.24, blue: 0.30))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
                    )
                    .overlay(
                        itemThumbnail(for: item)
                    )
                    .frame(width: 68, height: 68)
                    .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 3)
                    .rotationEffect(.degrees(angle))
                    .opacity(opacity)
            }
        }
    }

    @ViewBuilder
    private func itemThumbnail(for item: ShelfItem) -> some View {
        if FileManager.default.fileExists(atPath: item.url.path) {
            let icon = NSWorkspace.shared.icon(forFile: item.url.path)
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
        } else {
            Image(systemName: symbolName(for: item.url))
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(.white.opacity(0.9))
        }
    }

    private func symbolName(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "webp", "gif", "heic", "svg":
            return "photo"
        case "pdf":
            return "doc.richtext"
        case "zip", "tar", "gz", "dmg":
            return "doc.zipper"
        case "mp3", "wav", "m4a", "aac":
            return "waveform"
        case "mp4", "mov", "webm":
            return "film"
        default:
            return "doc"
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.canLoadObject(ofClass: NSURL.self) {
            accepted = true
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let nsURL = object as? NSURL, let url = nsURL as URL? else { return }
                Task { @MainActor in
                    store.addItems([url], to: shelfID)
                }
            }
        }
        return accepted
    }
}
