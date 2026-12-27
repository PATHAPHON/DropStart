import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(store: ShelfStore) {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hostingController = NSHostingController(
            rootView: SettingsView(store: store).preferredColorScheme(.dark)
        )
        let win = NSWindow(contentViewController: hostingController)
        win.title = "DropStart Settings"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.setContentSize(NSSize(width: 440, height: 330))
        win.center()
        self.window = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    @ObservedObject var store: ShelfStore

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            aboutTab
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .padding(18)
        .frame(width: 440, height: 310)
    }

    private var generalTab: some View {
        Form {
            Toggle(
                "Launch DropStart at login",
                isOn: Binding(
                    get: { store.settings.launchAtLogin },
                    set: { store.setLaunchAtLogin($0) }
                )
            )

            Picker("Default shelf location", selection: $store.settings.defaultShelfLocation) {
                ForEach(DefaultShelfLocation.allCases) { location in
                    Text(location.rawValue).tag(location)
                }
            }
            .pickerStyle(.menu)

            Toggle(isOn: $store.settings.shakeToActivate) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Activate with shake gesture")
                    Text("Shake cursor while dragging files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Picker("Shake sensitivity", selection: $store.settings.shakeSensitivity) {
                ForEach(ShakeSensitivity.allCases) { sensitivity in
                    Text(sensitivity.rawValue).tag(sensitivity)
                }
            }
            .pickerStyle(.menu)
            .disabled(!store.settings.shakeToActivate)
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.accentColor.gradient)
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 64, height: 64)

            Text("DropStart")
                .font(.system(size: 18, weight: .semibold))
            Text("Version 0.1.0")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text("Native macOS SwiftUI menu bar shelf.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
