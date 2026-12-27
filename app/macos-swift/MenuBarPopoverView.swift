import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var store: ShelfStore
    var staticSnapshot: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            quickActionsRow
            Divider().overlay(Color.white.opacity(0.12))
            shelvesSection
            Divider().overlay(Color.white.opacity(0.12))
            footerRow
        }
        .padding(14)
        .frame(width: 292)
        .background {
            if staticSnapshot {
                LinearGradient(
                    colors: [
                        Color(red: 0.13, green: 0.14, blue: 0.18),
                        Color(red: 0.09, green: 0.10, blue: 0.13),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                VisualEffectView(material: .popover, blendingMode: .behindWindow)
                    .overlay(Color.black.opacity(0.12))
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.accentColor.gradient)
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text("DropStart")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(store.shelves.isEmpty ? "No active shelves" : "\(store.shelves.count) active shelf(s)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
            }

            Spacer()

            Button {
                SettingsWindowController.shared.show(store: store)
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
    }

    private var quickActionsRow: some View {
        HStack(spacing: 8) {
            Button {
                store.createShelf()
            } label: {
                Label("New Shelf", systemImage: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.9))
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Button {
                store.createShelfFromClipboard()
            } label: {
                Label("Clipboard", systemImage: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.1))
                    )
                    .foregroundStyle(.white.opacity(0.92))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var shelvesSection: some View {
        if store.shelves.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.white.opacity(0.4))
                Text("Create a shelf to hold files temporarily.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("ACTIVE SHELVES")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    if store.shelves.count > 1 {
                        Button("Close All") {
                            store.closeAllShelves()
                        }
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.6))
                        .buttonStyle(.plain)
                    }
                }

                ForEach(store.shelves) { shelf in
                    HStack(spacing: 8) {
                        Button {
                            store.focusShelf(shelf.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: shelf.items.isEmpty ? "tray" : "tray.full.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.accentColor)
                                Text(shelf.displayTitle)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.closeShelf(shelf.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                }
            }
        }
    }

    private var footerRow: some View {
        HStack {
            Button("Settings...") {
                SettingsWindowController.shared.show(store: store)
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.78))
            .buttonStyle(.plain)
            .keyboardShortcut(",", modifiers: .command)

            Spacer()

            Button("Quit DropStart") {
                NSApp.terminate(nil)
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.78))
            .buttonStyle(.plain)
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}
