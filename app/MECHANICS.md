# DropStart — Extracted Mechanics & Reference Specification

Reverse-engineered from `/Applications/Dropover.app` (version 5.4.2, build 964) arm64 Mach-O binaries (`Contents/MacOS/Dropover`, `Contents/Frameworks/DropoverCore.framework/DropoverCore`, `Contents/Frameworks/DropoverFileOperations.framework/DropoverFileOperations`) and localized resources (`en.lproj/*.strings`, `Assets.car`).

---

## 1. Floating Shelf Geometry & Visual Styling

| Mechanic | Value | Unit | Source |
|---|---|---|---|
| Compact shelf width | `198.0` | px | `Dropover` `DragSessionWindow` at `0x100088b64`, `0x100088bac`, `0x100088c5c` |
| Compact shelf height | `207.0` | px | `Dropover` `DragSessionWindow` at `0x100088b74`, `0x100088bbc`, `0x100088c6c` |
| Square / alternate shelf size | `240.0` | px | `Dropover` `DragSessionWindow` at `0x100088b58`, `0x100088ba0`, `0x100088c50` |
| Shelf window corner radius | `24.0` | px | `Dropover` `DragSessionWindow` at `0x10008823c`, `ShelfBackdropView` at `0x10035de80` |
| Window screen inset margin | `20.0` | px | `Dropover` `DragSessionWindow` at `0x100089444` |
| Stack preview bounding box | `100.0` | px | `Dropover` `DragSessionView` at `0x1000628d8`, `0x100063ae4`, `0x100067d10`, `0x10006a84c` |
| Title pill height / bottom clearance | `42.0` | px | `Dropover` `DragSessionView` at `0x10005f7cc` |
| Outline detail horizontal padding | `14.0` | px | `Dropover` `DragSessionOutlineViewController` at `0x1000a438c` |
| Outline detail inner spacing | `10.0` | px | `Dropover` `DragSessionOutlineViewController` at `0x1000a4548`, `0x1000a4a30` |
| Expanded detail shelf width | `340.0` | px | estimated (visual proportion from `intro-shelf.mp4`) |
| Expanded detail shelf height | `360.0` | px | estimated (visual proportion from `intro-shelf.mp4`) |
| Action panel width | `380.0` | px | estimated (visual proportion from `intro-shelf.mp4`) |
| Action panel height | `310.0` | px | estimated (visual proportion from `intro-shelf.mp4`) |

## 2. Stack Thumbnail Layout (`DropoverCore.StackLayout`)

Disassembled directly from `DropoverCore.framework/DropoverCore`:

- **`StackLayout.angles(numberOfItems:)` (`0x4c99c` -> `0x4cbb4`, data at `0xe5360..0xe5378`)**:
  - Item 0 (front): `0.0°`
  - Item 1: `-6.0°`
  - Item 2: `+8.0°`
  - Item 3: `-10.0°`
  - Item 4+: `0.0°`
- **`StackLayout.opacity(forNumberOfItems:)` (`0x4c9ec`)**:
  - Opacity falloff numerator: `0.8` (`0x3fe999999999999a` at `0x4ca10..0x4ca1c`)
  - Step per card: `0.8 / count`
  - Front card opacity: `1.0` (`0x4ca44`), decreasing by `step` for stacks with `count > 3` (at `0x4ca6c`)
- **`StackLayout.frame(forStackWithSize:itemSize:)` (`0x4c9a0`)**:
  - Fits `itemSize` inside `stackSize` preserving aspect ratio, centered horizontally and vertically (`0.5` at `0x4c9bc`)
  - Vertical nudge: `+5.0` px (`0x4c9cc`) when `itemSize.height > 50.0` (`0x4049000000000000` at `0x4c9d4`)

## 3. Animations & Interaction Feedback (`Dropover.DragSessionView`)

- Hover scale factor: `1.03` (`0x100067a34`)
- Drop-target pulse scale factor: `1.125` (`0x1000652b0`)
- Standard shelf animation duration: `0.25` s (`0x1000694c0`)
- Secondary state transition duration: `0.30` s (`0x10006c198`)
- Top indicator pill offset / spacing: `10.0` px (`0x10006a28c`), `5.0` px (`0x10006a3ac`), `3.0` px (`0x10006ac3c`)

## 4. Edge Snapping & Docking (`Dropover.DragSessionDockController`)

- Edge snap margin: `12.0` px (`0x1000099c8`, `0x100009a68`, `0x10000a360`, `0x10000a374`)
- Docked visible peek ratio: `0.16` (16% visible, `0.84` / 84% tucked off-edge at `0x100008874`, `0x100008888`, `0x10000a67c`, `0x10000afd4`, `0x10000b020`, `0x10000b060`)
- Docked peek handle thickness: `16.0` px (`0x10000b248`) / `26.0` px (`0x10000b41c`)

## 5. Shake Gesture, Folder Monitoring, Actions & Settings

- **Shake gesture sensitivity levels**: `Default`, `High`, `Highest` (`preferences.shelf.shake-sensitivity.normal`, `.high`, `.ludicrous`)
  - Direction reversals required: `4` (Default), `3` (High), `2` (Highest) — estimated
  - Shake time window: `0.65` s — estimated
  - Shake min travel distance per reversal: `28.0` px (Default), `20.0` px (High), `14.0` px (Highest) — estimated
- **Folder monitoring processing delay**: `3.0` s (`watched-folders.processing-delay.headline`: *"Wait 3 seconds after the last detected file before adding new files to a shelf."*)
- **Favorite file actions limit**: `5` (`DropoverFileOperations.strings`: *"You can select up to 5 favorite actions."*)
- **Sort modes** (`action.shelf-sort.*`):
  - `Date Added`, `Name (A-Z)`, `Name (Z-A)`, `Kind`, `Size (Largest First)`
- **Default shelf locations** (`settings-item.shelf-location.option.*`):
  - `Near Cursor`, `Center`, `Top Left Corner`, `Top Right Corner`, `Bottom Left Corner`, `Bottom Right Corner`
- **Close on drag out modes** (`settings-item.shelf-outbound-drag.option.*`):
  - `Only When Items Are Moved`, `Always`, `Never (When Possible)`
- **Double-click file actions** (`settings-item.double-click.option.*`):
  - `No Action`, `Open Files`, `Quick Look`, `Reveal in Finder`
- **Double-click shelf edge actions** (`preferences.double-click-edges.option.*`):
  - `Dock Shelf`, `Retract Shelf`, `No Action`
- **Screenshot retention options** (`screenshot-capture.retention.*`):
  - `0` (Never), `1` (1 Day), `7` (7 Days), `30` (30 Days)
- **Built-in file operations** (`DropoverFileOperations.framework`):
  - Resize Images (Custom pixels / Custom percent / Presets, max width/height, Create copy, Show output in, Save in)
  - Convert Image Format (PNG / JPEG / WEBP / BMP / TIFF / GIF, quality slider)
  - Compress Images (Low / Medium / High quality)
  - Create ZIP Archive (custom filename)
  - Batch Rename (Find & Replace / Custom Format with `#name`, `#counter`, `#date`, counter start value)
  - Stitch Images (Horizontal / Vertical)
  - Remove Image Metadata
  - Copy to Folder / Move to Folder
  - Copy Path / Copy Text Content / Reveal in Finder / Quick Look / Open / Move to Trash
