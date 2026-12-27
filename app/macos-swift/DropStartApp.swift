import AppKit
import SwiftUI

private final class DropStartAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct DropStartApp: App {
    @NSApplicationDelegateAdaptor(DropStartAppDelegate.self) private var appDelegate
    @StateObject private var store = ShelfStore()

    init() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--screenshot-preview"), idx + 1 < args.count {
            let outDir = args[idx + 1]
            Task { @MainActor in
                Self.renderPreviewSnapshots(to: outDir)
                NSApp.terminate(nil)
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(store: store)
                .preferredColorScheme(.dark)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        if store.shelves.isEmpty {
            Image(systemName: "tray.and.arrow.down.fill")
        } else {
            HStack(spacing: 3) {
                Image(systemName: "tray.full.fill")
                Text("\(store.shelves.count)")
                    .monospacedDigit()
            }
        }
    }

    @MainActor
    private static func renderPreviewSnapshots(to outDir: String) {
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

        let previewStore = ShelfStore(loadFromDisk: false)
        let emptyShelf = previewStore.createShelf(with: [], title: "Empty Shelf", openPanel: false)
        let sampleURLs = [
            URL(fileURLWithPath: "/tmp/Ocean_Horizon.png"),
            URL(fileURLWithPath: "/tmp/Project_Brief.pdf"),
            URL(fileURLWithPath: "/tmp/Archive_Bundle.zip"),
            URL(fileURLWithPath: "/tmp/Notes.txt"),
        ]
        let filledShelf = previewStore.createShelf(with: sampleURLs, title: "Design Drop", openPanel: false)

        func writePNG<V: View>(_ view: V, name: String, cornerRadius: CGFloat = 20) {
            let framed = view
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .padding(24)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 0.14, green: 0.20, blue: 0.30),
                            Color(red: 0.26, green: 0.18, blue: 0.26),
                            Color(red: 0.08, green: 0.10, blue: 0.14),
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                )

            let renderer = ImageRenderer(content: framed)
            renderer.scale = 2.0
            guard let nsImage = renderer.nsImage,
                  let tiff = nsImage.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:])
            else { return }
            try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
        }

        writePNG(MenuBarPopoverView(store: previewStore, staticSnapshot: true), name: "popover.png", cornerRadius: 18)
        writePNG(FloatingShelfView(shelfID: emptyShelf.id, store: previewStore, staticSnapshot: true), name: "shelf-empty.png", cornerRadius: ShelfMetrics.cornerRadius)
        writePNG(FloatingShelfView(shelfID: filledShelf.id, store: previewStore, staticSnapshot: true), name: "shelf-filled.png", cornerRadius: ShelfMetrics.cornerRadius)
    }
}
