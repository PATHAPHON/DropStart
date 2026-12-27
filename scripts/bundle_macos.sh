#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SWIFT_DIR="$ROOT_DIR/app/macos-swift"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/DropStart.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
BUILD_TMP="$(mktemp -d)"
INSTALL_APP=false

if [[ "${1:-}" == "--install" ]]; then
  INSTALL_APP=true
fi

cleanup() {
  rm -rf "$BUILD_TMP"
}
trap cleanup EXIT

SDK_PATH="$(xcrun --show-sdk-path)"
if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi
BINARY_PATH="$BUILD_TMP/dropstart"

echo "==> Compiling SwiftUI macOS host..."
swiftc -O \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  "$SWIFT_DIR/ShakeToShelf.swift" \
  "$SWIFT_DIR/ShelfStore.swift" \
  "$SWIFT_DIR/FloatingShelfPanel.swift" \
  "$SWIFT_DIR/MenuBarPopoverView.swift" \
  "$SWIFT_DIR/SettingsView.swift" \
  "$SWIFT_DIR/DropStartApp.swift" \
  -framework Cocoa \
  -framework SwiftUI \
  -framework ServiceManagement \
  -framework UniformTypeIdentifiers \
  -framework QuickLookThumbnailing \
  -o "$BINARY_PATH"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BINARY_PATH" "$MACOS_DIR/dropstart"
chmod +x "$MACOS_DIR/dropstart"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>DropStart</string>
    <key>CFBundleExecutable</key>
    <string>dropstart</string>
    <key>CFBundleIdentifier</key>
    <string>com.dropstart.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DropStart</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Ad-hoc codesigning $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

if [[ "$INSTALL_APP" == "true" ]]; then
  echo "==> Installing to /Applications/DropStart.app..."
  rm -rf /Applications/DropStart.app
  cp -R "$APP_BUNDLE" /Applications/DropStart.app
  codesign --verify --deep --strict /Applications/DropStart.app
  echo "==> Done! Installed /Applications/DropStart.app"
else
  echo "==> Done! Built $APP_BUNDLE (pass --install to copy to /Applications)"
fi
