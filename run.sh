#!/bin/zsh
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="$SCRIPT_DIR/BusSort.app"
MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
RESOURCES_DIR="$APP_BUNDLE/Contents/Resources"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "Compiling Anya's Bus Sorting..."
swiftc \
  -module-cache-path /tmp/swift-module-cache \
  -Xcc -fmodules-cache-path=/tmp/clang-module-cache \
  "$SCRIPT_DIR/Sources/BusSortKit/Models/GameModels.swift" \
  "$SCRIPT_DIR/Sources/BusSortKit/Engine/LevelGenerator.swift" \
  "$SCRIPT_DIR/Sources/BusSortKit/Engine/GameViewModel.swift" \
  "$SCRIPT_DIR/Sources/BusSortKit/Views/StationQueuesView.swift" \
  "$SCRIPT_DIR/Sources/BusSortKit/Views/HoldingBaysView.swift" \
  "$SCRIPT_DIR/Sources/BusSortKit/Views/ParkingLotGridView.swift" \
  "$SCRIPT_DIR/Sources/BusSortKit/Views/BusSortMainView.swift" \
  "$SCRIPT_DIR/Sources/BusSortApp/BusSortApp.swift" \
  -o "$MACOS_DIR/BusSort"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDisplayName</key>
    <string>Anya's Bus Sorting</string>
    <key>CFBundleExecutable</key>
    <string>BusSort</string>
    <key>CFBundleIdentifier</key>
    <string>com.anya.BusSorting</string>
    <key>CFBundleName</key>
    <string>Anya's Bus Sorting</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>3.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "Launching Anya's Bus Sorting..."
killall BusSort 2>/dev/null || true
open -n "$APP_BUNDLE" 2>/dev/null || ("$MACOS_DIR/BusSort" >/dev/null 2>&1 &)
