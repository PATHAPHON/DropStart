import AppKit
import QuickLookThumbnailing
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
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = cornerRadius > 0
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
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
final class ShelfThumbnailCache {
    static let shared = ShelfThumbnailCache()
    private var cache: [URL: NSImage] = [:]

    func cached(for url: URL) -> NSImage? {
        cache[url.standardizedFileURL]
    }

    func load(url: URL, maxSize: CGSize = CGSize(width: 100, height: 100), completion: @escaping @MainActor (NSImage?) -> Void) {
        let standardized = url.standardizedFileURL
        if let hit = cache[standardized] {
            completion(hit)
            return
        }
        guard FileManager.default.fileExists(atPath: standardized.path) else {
            completion(nil)
            return
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let request = QLThumbnailGenerator.Request(
            fileAt: standardized,
            size: maxSize,
            scale: scale,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            let image = rep?.nsImage
            Task { @MainActor in
                if let image {
                    self?.cache[standardized] = image
                }
                completion(image)
            }
        }
    }
}

@MainActor
private final class ShelfActionMenuController: NSObject {
    private var activeMenu: NSMenu?

    private final class ClosureMenuItem: NSMenuItem {
        private let actionBlock: () -> Void

        init(title: String, symbol: String? = nil, actionBlock: @escaping () -> Void) {
            self.actionBlock = actionBlock
            super.init(title: title, action: #selector(invoke), keyEquivalent: "")
            self.target = self
            if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
                self.image = img
            }
        }

        required init(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        @objc private func invoke() {
            actionBlock()
        }
    }

    func showMenu(for shelfID: UUID, store: ShelfStore, anchorView: NSView) {
        let menu = NSMenu()
        let items = store.shelves.first(where: { $0.id == shelfID })?.items ?? []

        if let first = items.first {
            menu.addItem(ClosureMenuItem(title: "Open", symbol: "arrow.up.forward.app") {
                store.openItem(first)
            })
            menu.addItem(ClosureMenuItem(title: "Reveal in Finder", symbol: "folder") {
                store.revealItems(in: shelfID)
            })
            menu.addItem(ClosureMenuItem(title: items.count == 1 ? "Copy File" : "Copy Files", symbol: "doc.on.doc") {
                store.copyItems(in: shelfID)
            })
            menu.addItem(ClosureMenuItem(title: items.count == 1 ? "Copy Path" : "Copy Paths", symbol: "link") {
                store.copyPaths(in: shelfID)
            })
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(title: "Add Files…", symbol: "plus") {
                store.promptAddFiles(to: shelfID)
            })
            menu.addItem(ClosureMenuItem(title: "Clear Shelf", symbol: "trash") {
                store.clearShelf(shelfID)
            })
        } else {
            menu.addItem(ClosureMenuItem(title: "Add Files…", symbol: "plus") {
                store.promptAddFiles(to: shelfID)
            })
            menu.addItem(ClosureMenuItem(title: "Paste from Clipboard", symbol: "doc.on.clipboard") {
                store.pasteClipboardFiles(to: shelfID)
            })
        }

        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Close Shelf", symbol: "xmark") {
            store.closeShelf(shelfID)
        })

        activeMenu = menu
        let location = NSPoint(x: 0, y: anchorView.bounds.height + 4)
        menu.popUp(positioning: nil, at: location, in: anchorView)
    }
}

private struct ShelfMenuButtonView: NSViewRepresentable {
    let shelfID: UUID
    let store: ShelfStore
    @Binding var isHovered: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(shelfID: shelfID, store: store)
    }

    func makeNSView(context: Context) -> NSView {
        let button = HoverCircleButton(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        button.target = context.coordinator
        button.action = #selector(Coordinator.clicked(_:))
        button.toolTip = "Shelf actions"
        button.onHoverChange = { hovered in
            DispatchQueue.main.async {
                isHovered = hovered
            }
        }
        return button
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.shelfID = shelfID
        context.coordinator.store = store
    }

    private final class HoverCircleButton: NSButton {
        var onHoverChange: ((Bool) -> Void)?
        private var tracking: NSTrackingArea?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            isBordered = false
            title = ""
            image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Shelf actions")?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
            contentTintColor = NSColor.white.withAlphaComponent(0.9)
            wantsLayer = true
            layer?.cornerRadius = 16
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking {
                removeTrackingArea(tracking)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
            contentTintColor = .white
            onHoverChange?(true)
        }

        override func mouseExited(with event: NSEvent) {
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
            contentTintColor = NSColor.white.withAlphaComponent(0.9)
            onHoverChange?(false)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var shelfID: UUID
        var store: ShelfStore
        private let menuController = ShelfActionMenuController()

        init(shelfID: UUID, store: ShelfStore) {
            self.shelfID = shelfID
            self.store = store
        }

        @objc func clicked(_ sender: NSButton) {
            menuController.showMenu(for: shelfID, store: store, anchorView: sender)
        }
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
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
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
        hostingView.sizingOptions = []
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

private struct ShelfThumbnailView: View {
    let item: ShelfItem
    let size: CGFloat
    var staticSnapshot: Bool = false

    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let image = thumbnail ?? ShelfThumbnailCache.shared.cached(for: item.url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: size, maxHeight: size)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(color: .black.opacity(0.42), radius: 8, x: 0, y: 3)
            } else if FileManager.default.fileExists(atPath: item.url.path) {
                let icon = NSWorkspace.shared.icon(forFile: item.url.path)
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: size * 0.86, maxHeight: size * 0.86)
                    .shadow(color: .black.opacity(0.32), radius: 6, x: 0, y: 2)
            } else {
                Image(systemName: symbolName(for: item.url))
                    .font(.system(size: size * 0.44, weight: .light))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: size * 0.72, height: size * 0.82)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                    )
            }
        }
        .task(id: item.url) {
            guard !staticSnapshot else { return }
            thumbnail = nil
            ShelfThumbnailCache.shared.load(url: item.url, maxSize: CGSize(width: size, height: size)) { loaded in
                if let loaded {
                    thumbnail = loaded
                }
            }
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
}

private struct ShelfItemsPopoverView: View {
    let shelfID: UUID
    @ObservedObject var store: ShelfStore

    private var items: [ShelfItem] {
        store.shelves.first(where: { $0.id == shelfID })?.items ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(items.count == 1 ? "1 item" : "\(items.count) items")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if !items.isEmpty {
                    Button("Clear") {
                        store.clearShelf(shelfID)
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }

            if items.isEmpty {
                Text("No files in this shelf.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else if items.count <= 5 {
                itemRows(items)
            } else {
                ScrollView {
                    itemRows(items)
                }
                .frame(maxHeight: 220)
            }

            Divider()

            HStack {
                Button {
                    store.promptAddFiles(to: shelfID)
                } label: {
                    Label("Add Files…", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .buttonStyle(.plain)
                Spacer()
                if !items.isEmpty {
                    Button("Reveal All") {
                        store.revealItems(in: shelfID)
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.92))
                }
            }
        }
        .padding(12)
        .frame(width: 260)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func itemRows(_ items: [ShelfItem]) -> some View {
        VStack(spacing: 6) {
            ForEach(items) { item in
                HStack(spacing: 8) {
                    ShelfThumbnailView(item: item, size: 28)
                        .frame(width: 28, height: 28)
                    Text(item.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        store.revealItem(item)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Reveal in Finder")

                    Button {
                        store.removeItem(item.id, from: shelfID)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove from shelf")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    store.openItem(item)
                }
                .onDrag {
                    NSItemProvider(contentsOf: item.url) ?? NSItemProvider(object: item.url as NSURL)
                }
            }
        }
    }
}

struct FloatingShelfView: View {
    let shelfID: UUID
    @ObservedObject var store: ShelfStore
    var staticSnapshot: Bool = false

    @State private var isDropTargeted = false
    @State private var isHovered = false
    @State private var isCloseHovered = false
    @State private var isMenuHovered = false
    @State private var isPillHovered = false
    @State private var showItemsPopover = false

    private var shelf: ShelfSession? {
        store.shelves.first(where: { $0.id == shelfID })
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ShelfMetrics.cornerRadius, style: .continuous)
        let items = shelf?.items ?? []
        let hasItems = !items.isEmpty

        ZStack {
            if staticSnapshot {
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.14, blue: 0.16),
                        Color(red: 0.08, green: 0.08, blue: 0.10),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                VisualEffectView(
                    material: .hudWindow,
                    blendingMode: .behindWindow,
                    cornerRadius: ShelfMetrics.cornerRadius
                )
                Color.black.opacity(0.24)
            }

            // Center content
            if hasItems {
                fannedStack(for: items)
                    .frame(width: ShelfMetrics.stackPreviewSize, height: ShelfMetrics.stackPreviewSize)
                    .offset(y: -4)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        if let first = items.first {
                            store.revealItem(first)
                        }
                    }
                    .onDrag {
                        guard let first = items.first else { return NSItemProvider() }
                        return NSItemProvider(contentsOf: first.url) ?? NSItemProvider(object: first.url as NSURL)
                    }
                    .contextMenu {
                        if let first = items.first {
                            Button("Open") { store.openItem(first) }
                            Button("Reveal in Finder") { store.revealItems(in: shelfID) }
                            Button(items.count == 1 ? "Copy File" : "Copy Files") { store.copyItems(in: shelfID) }
                            Button(items.count == 1 ? "Copy Path" : "Copy Paths") { store.copyPaths(in: shelfID) }
                            Divider()
                            Button("Clear Shelf") { store.clearShelf(shelfID) }
                            Divider()
                            Button("Close Shelf") { store.closeShelf(shelfID) }
                        }
                    }
            } else {
                Text(isDropTargeted ? "Release to add" : "Drop files here")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.45))
            }

            // Top-center subtle drag grabber on hover
            VStack {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(width: 35, height: 4)
                    .padding(.top, 5)
                    .opacity(isHovered && !staticSnapshot ? 1 : 0)
                    .allowsHitTesting(false)
                Spacer()
            }

            // Top-left Close (X) & top-right Actions (v) matching real Dropover
            VStack {
                HStack(alignment: .center) {
                    Button {
                        store.closeShelf(shelfID)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(isCloseHovered ? 1.0 : 0.9))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(isCloseHovered ? 0.18 : 0.10)))
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        isCloseHovered = hovering
                    }
                    .help("Close shelf")

                    Spacer()

                    if staticSnapshot {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    } else {
                        ShelfMenuButtonView(shelfID: shelfID, store: store, isHovered: $isMenuHovered)
                            .frame(width: 32, height: 32)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.top, 9)

                Spacer()
            }

            // Bottom filename pill with trailing chevron (only when shelf has items)
            if hasItems {
                VStack {
                    Spacer()
                    Button {
                        showItemsPopover.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Text(shelf?.displayTitle ?? "Shelf")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(Color.white.opacity(isPillHovered ? 0.16 : 0.10))
                        )
                        .frame(maxWidth: ShelfMetrics.compactWidth - 28)
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        isPillHovered = hovering
                    }
                    .popover(isPresented: $showItemsPopover, arrowEdge: .bottom) {
                        ShelfItemsPopoverView(shelfID: shelfID, store: store)
                    }
                    .help("View items")
                    .padding(.bottom, 14)
                }
            }
        }
        .frame(width: ShelfMetrics.compactWidth, height: ShelfMetrics.compactHeight)
        .clipShape(shape)
        .overlay(
            Group {
                if isDropTargeted {
                    shape.strokeBorder(Color.accentColor, lineWidth: 2.5)
                } else {
                    ZStack {
                        shape.strokeBorder(Color.black.opacity(0.55), lineWidth: 0.9)
                        shape.inset(by: 0.9).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                    }
                }
            }
        )
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .animation(.easeOut(duration: 0.15), value: isCloseHovered)
        .animation(.easeOut(duration: 0.15), value: isPillHovered)
        .animation(.easeOut(duration: ShelfMetrics.animationDuration), value: isDropTargeted)
        .onHover { hovering in
            isHovered = hovering
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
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

                ShelfThumbnailView(
                    item: item,
                    size: ShelfMetrics.stackPreviewSize,
                    staticSnapshot: staticSnapshot
                )
                .rotationEffect(.degrees(angle))
                .opacity(opacity)
            }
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
