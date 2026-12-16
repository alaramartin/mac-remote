#!/bin/bash
# Builds "Mac Remote.app" (the menu bar app) and the mr test tool.
#   --install   also move the app to /Applications and launch it
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --arch arm64 --arch x86_64
BIN=".build/apple/Products/Release"
APP="build/Mac Remote.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MacRemote" "$APP/Contents/MacOS/MacRemote"
cp "$BIN/mr" build/mr
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Mac Remote</string>
    <key>CFBundleDisplayName</key><string>Mac Remote</string>
    <key>CFBundleIdentifier</key><string>com.alaramartin.mac-remote</string>
    <key>CFBundleExecutable</key><string>MacRemote</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSBluetoothAlwaysUsageDescription</key><string>Mac Remote turns Bluetooth on or off and connects paired headphones and speakers from your phone.</string>
</dict>
</plist>
PLIST
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"
codesign --force --sign "${SIGN_ID:--}" "$APP"
echo "Built $APP and build/mr"

if [[ " $* " == *" --install "* ]]; then
    pkill -x MacRemote || true
    rm -rf "/Applications/Mac Remote.app"
    mv "$APP" /Applications/
    open "/Applications/Mac Remote.app"
    echo "Installed to /Applications and launched"
fi
