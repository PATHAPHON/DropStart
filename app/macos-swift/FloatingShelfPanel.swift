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

        init(title: String, actionBlock: @escaping () -> Void) {
            self.actionBlock = actionBlock
            super.init(title: title, action: #selector(invoke), keyEquivalent: "")
            self.target = self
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
            menu.addItem(ClosureMenuItem(title: "Open") { store.openItem(first) })
            menu.addItem(ClosureMenuItem(title: "Reveal in Finder") { store.revealItems(in: shelfID) })
            menu.addItem(ClosureMenuItem(title: items.count == 1 ? "Copy File" : "Copy Files") { store.copyItems(in: shelfID) })
            menu.addItem(ClosureMenuItem(title: items.count == 1 ? "Copy Path" : "Copy Paths") { store.copyPaths(in: shelfID) })
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(title: "Add Files…") { store.promptAddFiles(to: shelfID) })
            menu.addItem(ClosureMenuItem(title: "Clear Shelf") { store.clearShelf(shelfID) })
        } else {
            menu.addItem(ClosureMenuItem(title: "Add Files…") { store.promptAddFiles(to: shelfID) })
            menu.addItem(ClosureMenuItem(title: "Paste from Clipboard") { store.pasteClipboardFiles(to: shelfID) })
        }

        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Close Shelf") { store.closeShelf(shelfID) })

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
        let button = TransparentMenuTriggerButton(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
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

    private final class TransparentMenuTriggerButton: NSButton {
        var onHoverChange: ((Bool) -> Void)?
        private var tracking: NSTrackingArea?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            isBordered = false
            title = ""
            image = nil
            isTransparent = true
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
            onHoverChange?(true)
        }

        override func mouseExited(with event: NSEvent) {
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

/// Transparent AppKit drag source layered over the thumbnail stack so dragging out
/// carries ALL shelf items, shows stacked previews, dims the shelf during drag,
/// and supports double-click reveal + right-click context menu.
private struct ShelfStackDragSourceView: NSViewRepresentable {
    let shelfID: UUID
    let items: [ShelfItem]
    let store: ShelfStore
    @Binding var isDraggingOut: Bool

    func makeNSView(context: Context) -> DragSourceNSView {
        let view = DragSourceNSView()
        view.update(shelfID: shelfID, items: items, store: store) { dragging in
            DispatchQueue.main.async {
                isDraggingOut = dragging
            }
        }
        return view
    }

    func updateNSView(_ nsView: DragSourceNSView, context: Context) {
        nsView.update(shelfID: shelfID, items: items, store: store) { dragging in
            DispatchQueue.main.async {
                isDraggingOut = dragging
            }
        }
    }

    final class DragSourceNSView: NSView, NSDraggingSource {
        private var shelfID: UUID = UUID()
        private var items: [ShelfItem] = []
        private weak var store: ShelfStore?
        private var onDraggingChange: ((Bool) -> Void)?
        private var mouseDownEvent: NSEvent?
        private var mouseDownLocation: NSPoint = .zero
        private var didStartDrag = false
        private let menuController = ShelfActionMenuController()

        func update(shelfID: UUID, items: [ShelfItem], store: ShelfStore, onDraggingChange: @escaping (Bool) -> Void) {
            self.shelfID = shelfID
            self.items = items
            self.store = store
            self.onDraggingChange = onDraggingChange
        }

        override func mouseDown(with event: NSEvent) {
            mouseDownEvent = event
            mouseDownLocation = convert(event.locationInWindow, from: nil)
            didStartDrag = false
            if event.clickCount == 2, let first = items.first, let store {
                Task { @MainActor in
                    store.revealItem(first)
                }
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard !didStartDrag, !items.isEmpty, let downEvent = mouseDownEvent else { return }
            let loc = convert(event.locationInWindow, from: nil)
            let dist = hypot(loc.x - mouseDownLocation.x, loc.y - mouseDownLocation.y)
            guard dist >= 4.0 else { return }

            didStartDrag = true
            let dragItems: [NSDraggingItem] = items.enumerated().map { index, item in
                let di = NSDraggingItem(pasteboardWriter: item.url as NSURL)
                let preview = Self.previewImage(for: item.url)
                let fitted = Self.fitSize(preview.size, into: NSSize(width: 78, height: 78))
                let offset = CGFloat(min(index, 3)) * 5.0
                let frame = NSRect(
                    x: bounds.midX - fitted.width * 0.5 + offset,
                    y: bounds.midY - fitted.height * 0.5 + offset,
                    width: fitted.width,
                    height: fitted.height
                )
                di.setDraggingFrame(frame, contents: preview)
                return di
            }
            let session = beginDraggingSession(with: dragItems, event: downEvent, source: self)
            session.draggingFormation = .pile
        }

        override func rightMouseDown(with event: NSEvent) {
            guard let store else { return }
            Task { @MainActor in
                menuController.showMenu(for: shelfID, store: store, anchorView: self)
            }
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            [.copy, .move, .link]
        }

        func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
            onDraggingChange?(true)
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            didStartDrag = false
            mouseDownEvent = nil
            onDraggingChange?(false)
        }

        private static func previewImage(for url: URL) -> NSImage {
            if let cached = ShelfThumbnailCache.shared.cached(for: url) {
                return cached
            }
            if FileManager.default.fileExists(atPath: url.path) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
            return NSImage(systemSymbolName: "doc", accessibilityDescription: nil) ?? NSImage()
        }

        private static func fitSize(_ source: NSSize, into maxSize: NSSize) -> NSSize {
            guard source.width > 0, source.height > 0 else { return maxSize }
            let ratio = min(maxSize.width / source.width, maxSize.height / source.height)
            return NSSize(width: source.width * ratio, height: source.height * ratio)
        }
    }
}

@MainActor
private final class ShelfPresentationState: ObservableObject {
    @Published var isAppeared = false
    @Published var showArrivalGlow = false
    @Published var isDropTargeted = false
}

/// AppKit drop destination wrapping the shelf host view so drag-enter/exit/drop
/// fire reliably for Finder drags and trigger a hardware CoreAnimation scale zoom
/// (scaling NSVisualEffectView glass, borders, and content together cleanly).
@MainActor
private final class DropTargetContainerView: NSView {
    private let shelfID: UUID
    private weak var store: ShelfStore?
    private let presentation: ShelfPresentationState
    private let scaledView: NSView
    private var isTargeted = false
    nonisolated(unsafe) private var mouseUpMonitor: Any?

    init(frame: NSRect, shelfID: UUID, store: ShelfStore, presentation: ShelfPresentationState, scaledView: NSView) {
        self.shelfID = shelfID
        self.store = store
        self.presentation = presentation
        self.scaledView = scaledView
        super.init(frame: frame)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
        scaledView.frame = bounds
        scaledView.autoresizingMask = [.width, .height]
        scaledView.wantsLayer = true
        addSubview(scaledView)

        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.forceResetIfTargeted()
            }
        }
    }

    deinit {
        if let mouseUpMonitor {
            NSEvent.removeMonitor(mouseUpMonitor)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func isSelfDrag(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingSource is ShelfStackDragSourceView.DragSourceNSView
    }

    private func forceResetIfTargeted() {
        guard isTargeted || presentation.isDropTargeted else { return }
        setTargeted(false)
    }

    private func setTargeted(_ targeted: Bool) {
        if targeted {
            guard !isTargeted else { return }
        } else if !isTargeted && !presentation.isDropTargeted {
            return
        }
        isTargeted = targeted
        withAnimation(.easeOut(duration: 0.16)) {
            presentation.isDropTargeted = targeted
        }
        let targetScale: CGFloat = targeted ? ShelfMetrics.dropTargetScale : 1.0
        animateLayerScale(to: targetScale)
    }

    func animateLayerScale(to scale: CGFloat) {
        guard let layer = scaledView.layer else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let targetTransform = centeredScaleTransform(scale)
        let current = layer.presentation()?.transform ?? layer.transform
        layer.removeAnimation(forKey: "dropScale")

        if reduceMotion {
            layer.transform = targetTransform
            return
        }

        let anim = CASpringAnimation(keyPath: "transform")
        anim.fromValue = NSValue(caTransform3D: current)
        anim.toValue = NSValue(caTransform3D: targetTransform)
        anim.mass = 1.0
        anim.stiffness = 380.0
        anim.damping = 30.0
        anim.initialVelocity = 0.0
        anim.duration = anim.settlingDuration
        anim.isRemovedOnCompletion = true
        layer.transform = targetTransform
        layer.add(anim, forKey: "dropScale")
    }

    private func centeredScaleTransform(_ scale: CGFloat) -> CATransform3D {
        if abs(scale - 1.0) < 0.0001 {
            return CATransform3DIdentity
        }
        let cx = scaledView.bounds.midX
        let cy = scaledView.bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }

    private func fileURLs(from sender: NSDraggingInfo) -> [URL] {
        (sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isSelfDrag(sender), !fileURLs(from: sender).isEmpty else { return [] }
        setTargeted(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isSelfDrag(sender), !fileURLs(from: sender).isEmpty else { return [] }
        setTargeted(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setTargeted(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !isSelfDrag(sender) && !fileURLs(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard !isSelfDrag(sender) else {
            setTargeted(false)
            return false
        }
        let urls = fileURLs(from: sender)
        setTargeted(false)
        guard !urls.isEmpty else { return false }
        store?.addItems(urls, to: shelfID)
        return true
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        setTargeted(false)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        setTargeted(false)
    }
}

@MainActor
final class FloatingShelfPanelController {
    private let shelfID: UUID
    private let panel: FloatingShelfPanel
    private let presentation = ShelfPresentationState()

    init(shelfID: UUID, store: ShelfStore, origin: NSPoint) {
        self.shelfID = shelfID
        let bleed = ShelfMetrics.dropBleed
        let rect = NSRect(
            x: origin.x - bleed,
            y: origin.y - bleed,
            width: ShelfMetrics.compactWidth + bleed * 2,
            height: ShelfMetrics.compactHeight + bleed * 2
        )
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
        // Card renders its own continuous shadow inside the bleed margin so drag zoom never clips.
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false

        let rootView = FloatingShelfView(shelfID: shelfID, store: store, presentation: presentation)
            .preferredColorScheme(.dark)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        let container = DropTargetContainerView(
            frame: NSRect(origin: .zero, size: rect.size),
            shelfID: shelfID,
            store: store,
            presentation: presentation,
            scaledView: hostingView
        )
        panel.contentView = container
        self.panel = panel
    }

    func show(animated: Bool = false) {
        if !animated {
            presentation.isAppeared = true
            panel.orderFrontRegardless()
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        presentation.isAppeared = false
        presentation.showArrivalGlow = !reduceMotion
        panel.orderFrontRegardless()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if reduceMotion {
                withAnimation(.linear(duration: 0.2)) {
                    self.presentation.isAppeared = true
                }
            } else {
                // Matches measured Dropover entrance (~410ms fade + centered spring overshoot ~1.18x -> 1.0x)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.56)) {
                    self.presentation.isAppeared = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { [weak self] in
                    withAnimation(.easeOut(duration: 0.35)) {
                        self?.presentation.showArrivalGlow = false
                    }
                }
            }
        }
    }

    func close() {
        panel.orderOut(nil)
        panel.close()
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
    @ObservedObject private var presentation: ShelfPresentationState

    @State private var isHovered = false
    @State private var isCloseHovered = false
    @State private var isMenuHovered = false
    @State private var isPillHovered = false
    @State private var showItemsPopover = false
    @State private var isDraggingOut = false

    private static let dropBlue = Color(red: 0.11, green: 0.50, blue: 1.0)

    init(shelfID: UUID, store: ShelfStore, staticSnapshot: Bool = false) {
        self.shelfID = shelfID
        self.store = store
        self.staticSnapshot = staticSnapshot
        let state = ShelfPresentationState()
        state.isAppeared = true
        self._presentation = ObservedObject(wrappedValue: state)
    }

    fileprivate init(shelfID: UUID, store: ShelfStore, presentation: ShelfPresentationState) {
        self.shelfID = shelfID
        self.store = store
        self.staticSnapshot = false
        self._presentation = ObservedObject(wrappedValue: presentation)
    }

    private var shelf: ShelfSession? {
        store.shelves.first(where: { $0.id == shelfID })
    }

    private var isDropTargeted: Bool {
        presentation.isDropTargeted
    }

    private var showBlueHighlight: Bool {
        isDropTargeted || presentation.showArrivalGlow
    }

    private var cardScale: CGFloat {
        if staticSnapshot { return 1.0 }
        if !presentation.isAppeared { return 0.08 }
        return 1.0
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ShelfMetrics.cornerRadius, style: .continuous)
        let items = shelf?.items ?? []
        let hasItems = !items.isEmpty
        // Match intro-basics.mp4: hide X/v while empty & untouched so shake-summoned shelf stays ultra-minimal
        let showControls = hasItems || isHovered || staticSnapshot || isCloseHovered || isMenuHovered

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
                Color.black.opacity(isDropTargeted ? 0.18 : 0.24)
            }

            // Center content (fades/ghosts out while dragging files out of shelf, per intro-basics.mp4)
            if hasItems {
                ZStack {
                    fannedStack(for: items)
                        .frame(width: ShelfMetrics.stackPreviewSize, height: ShelfMetrics.stackPreviewSize)
                        .offset(y: -4)
                        .opacity(isDraggingOut ? 0.18 : 1.0)
                        .scaleEffect(isDraggingOut ? 0.94 : 1.0)
                        .transition(.scale(scale: 0.72).combined(with: .opacity))

                    if !staticSnapshot {
                        ShelfStackDragSourceView(
                            shelfID: shelfID,
                            items: items,
                            store: store,
                            isDraggingOut: $isDraggingOut
                        )
                        .frame(width: ShelfMetrics.stackPreviewSize + 12, height: ShelfMetrics.stackPreviewSize + 12)
                        .offset(y: -4)
                    }
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.74), value: isDraggingOut)
                .animation(.spring(response: 0.30, dampingFraction: 0.68), value: items.count)
            } else {
                Text("Drop files here")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(.white.opacity(isDropTargeted ? 0.62 : 0.38))
                    .transition(.opacity)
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

                    ZStack {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(isMenuHovered ? 1.0 : 0.9))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(isMenuHovered ? 0.18 : 0.10)))
                        if !staticSnapshot {
                            ShelfMenuButtonView(shelfID: shelfID, store: store, isHovered: $isMenuHovered)
                                .frame(width: 32, height: 32)
                        }
                    }
                }
                .padding(.horizontal, 9)
                .padding(.top, 9)
                .opacity(showControls ? 1 : 0)
                .allowsHitTesting(showControls)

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
                    .opacity(isDraggingOut ? 0.25 : 1.0)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .frame(width: ShelfMetrics.compactWidth, height: ShelfMetrics.compactHeight)
        .clipShape(shape)
        .overlay(
            Group {
                if showBlueHighlight {
                    shape.strokeBorder(Self.dropBlue, lineWidth: 3.5)
                        .shadow(color: Self.dropBlue.opacity(0.55), radius: 6)
                } else {
                    ZStack {
                        shape.strokeBorder(Color.black.opacity(0.55), lineWidth: 0.9)
                        shape.inset(by: 0.9).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                    }
                }
            }
        )
        .shadow(color: .black.opacity(presentation.isAppeared ? 0.42 : 0.0), radius: 14, x: 0, y: 8)
        .scaleEffect(cardScale)
        .opacity(staticSnapshot ? 1.0 : (presentation.isAppeared ? 1.0 : 0.0))
        .contentShape(shape)
        .animation(.easeOut(duration: 0.18), value: showControls)
        .animation(.easeOut(duration: 0.15), value: isCloseHovered)
        .animation(.easeOut(duration: 0.15), value: isPillHovered)
        .animation(.spring(response: 0.28, dampingFraction: 0.74), value: isDraggingOut)
        .animation(.easeOut(duration: 0.22), value: showBlueHighlight)
        // Outer transparent bleed padding lets 1.125x drop zoom & ~1.18x spring entrance expand without clipping corners!
        .padding(staticSnapshot ? 0 : ShelfMetrics.dropBleed)
        .onHover { hovering in
            isHovered = hovering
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
}
