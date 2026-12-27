# DropStart

Native **macOS SwiftUI + AppKit** menu bar file shelf (`LSUIElement` + `MenuBarExtra` + floating `NSPanel`), structured after Lookcraft.

## Repository Structure

```text
DropStart/
├── app/
│   ├── macos-swift/
│   │   ├── DropStartApp.swift        # @main App, .accessory delegate, MenuBarExtra, preview renderer
│   │   ├── ShelfStore.swift          # ObservableObject state, config persistence, NSPanel manager
│   │   ├── MenuBarPopoverView.swift  # Top menu bar popover (New Shelf, Clipboard, Settings, Quit)
│   │   ├── FloatingShelfPanel.swift  # Borderless floating NSPanel (198x207, r=24) with file drop
│   │   └── SettingsView.swift        # General & About settings window
│   ├── MECHANICS.md                  # Shelf geometry and interaction reference
│   └── mechanics.json                # Extracted geometry/timing values
├── scripts/
│   └── bundle_macos.sh               # Build and ad-hoc codesign dist/DropStart.app
└── dist/                             # Build output (gitignored)
```

## Build

Requires macOS 13+ with Xcode Command Line Tools (`swiftc`).

```bash
./scripts/bundle_macos.sh
```

To build and install to `/Applications/DropStart.app`:

```bash
./scripts/bundle_macos.sh --install
```

## Preview Snapshots

Render static snapshots of the popover and floating shelves:

```bash
./dist/DropStart.app/Contents/MacOS/dropstart --screenshot-preview ./dist/preview
```

## Configuration

Settings are saved as JSON at `~/Library/Application Support/DropStart/config.json`.
