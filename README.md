<div align="center">
  <img src="docs/assets/hero.svg" alt="DropStart — Shake. Drop. Done." width="100%">
</div>

<p align="center">
  <b>A floating file shelf for macOS.</b> Shake your cursor to summon a shelf beside it,<br>
  drop files onto it from anywhere, and drag them back out whenever you need them.
</p>

<p align="center">
  <a href="#build-from-source"><img alt="Platform: macOS 13+" src="https://img.shields.io/badge/platform-macOS%2013%2B-0b1020?logo=apple&logoColor=white"></a>
  <a href="app/macos-swift"><img alt="Swift: SwiftUI + AppKit" src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-f05138?logo=swift&logoColor=white"></a>
  <img alt="Version: 0.1.0" src="https://img.shields.io/badge/version-0.1.0-6ea8ff">
  <img alt="Status: early preview" src="https://img.shields.io/badge/status-early%20preview-8b5cf6">
</p>

## How it works

<div align="center">
  <img src="docs/assets/steps.svg" alt="Three animated steps: shake to summon a shelf, drop files onto the shelf, drag them out anywhere." width="100%">
</div>

## Features

- **Shake to summon** — wiggle the mouse and a fresh shelf pops up next to the cursor, sized and positioned to stay inside the visible screen.
- **Floats above everything** — a borderless `NSPanel` that follows you across Spaces and full-screen apps without stealing focus.
- **Drag in, drag out** — drop files straight from Finder onto the shelf; grab the fanned stack and drag all of it into any app.
- **Quick Look previews** — files render as native thumbnails with a Dropover-style stack (rotating cards, depth fade) and an item-count pill.
- **Drop target feedback** — while a drag hovers over the shelf it lights up with a blue glow and switches its hint to “Drop files here”.
- **Shelf actions** — right-click or tap the chevron for Open, Reveal in Finder, Copy Files, Copy Path, Add Files, Paste from Clipboard, Clear Shelf and Close Shelf.
- **Menu bar control** — the tray icon opens a popover with **New Shelf**, a clipboard shelf, and the list of active shelves. The icon shows how many shelves are open.
- **Small settings window** — launch at login, default shelf location (near cursor, center, or any corner), shake-to-activate toggle, and shake sensitivity.
- **Zero dependencies** — plain Swift + SwiftUI/AppKit, compiled with `swiftc` from a single shell script. No Xcode project, no packages.

## Screenshots

<div align="center">
  <table>
    <tr>
      <td align="center"><img src="docs/assets/shelf-filled.png" alt="Floating shelf holding four files" width="240"><br><sub><b>Floating shelf</b> — drop target with stacked previews</sub></td>
      <td align="center"><img src="docs/assets/shelf-empty.png" alt="Empty floating shelf" width="240"><br><sub><b>Empty shelf</b> — ready for files</sub></td>
      <td align="center"><img src="docs/assets/popover.png" alt="Menu bar popover" width="300"><br><sub><b>Menu bar popover</b> — new shelf, clipboard, active shelves</sub></td>
    </tr>
  </table>
</div>

## Build from source

Requires **macOS 13 or newer** and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/PATHAPHON/DropStart.git
cd DropStart
./scripts/bundle_macos.sh            # builds dist/DropStart.app
./scripts/bundle_macos.sh --install  # also copies it to /Applications
```

Then launch `dist/DropStart.app` (or `/Applications/DropStart.app`). DropStart lives in the menu bar — look for the tray icon, there is no Dock icon.

> The app is ad-hoc signed, so macOS may ask you to confirm the first launch. Right-click the app and choose **Open**.

## Usage

1. **Shake the mouse** left and right to pop a shelf beside the cursor — or click the menu bar icon and choose **New Shelf** / **Clipboard**.
2. **Drop files or folders** onto the shelf from Finder. They are referenced in place, never copied or moved.
3. **Drag the stack out** to any app or Finder window, or use the shelf menu to open, reveal, or copy the files.

Tune the shake gesture sensitivity (Default / High / Highest) and shelf placement in **Settings**.

## Preview snapshots

Render static snapshots of the popover and floating shelves (this is how the screenshots above were made):

```bash
./dist/DropStart.app/Contents/MacOS/dropstart --screenshot-preview ./dist/preview
```

## Project structure

```text
DropStart/
├── app/
│   ├── macos-swift/
│   │   ├── DropStartApp.swift        # @main App, .accessory delegate, MenuBarExtra, preview renderer
│   │   ├── ShelfStore.swift          # ObservableObject state, config persistence, NSPanel manager
│   │   ├── MenuBarPopoverView.swift  # Top menu bar popover (New Shelf, Clipboard, Settings, Quit)
│   │   ├── FloatingShelfPanel.swift  # Borderless floating NSPanel (198x207, r=24) with file drop
│   │   ├── ShakeToShelf.swift        # Shake-to-summon mouse gesture detector
│   │   └── SettingsView.swift        # General & About settings window
│   ├── MECHANICS.md                  # Shelf geometry and interaction reference
│   └── mechanics.json                # Extracted geometry/timing values
├── docs/
│   └── assets/                       # Animated README banner + preview snapshots
├── scripts/
│   └── bundle_macos.sh               # Build and ad-hoc codesign dist/DropStart.app
└── dist/                             # Build output (gitignored)
```

## Configuration

Settings are saved as JSON at `~/Library/Application Support/DropStart/config.json`.

## Notes

- DropStart is an independent, original implementation inspired by the interaction design of floating file shelves such as Dropover. It is not affiliated with Dropover.
- Geometry, timing, and gesture references live in [`app/MECHANICS.md`](app/MECHANICS.md).
