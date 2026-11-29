#!/bin/sh
# Builds build/HexOverlay.app with SwiftPM.
# Usage: scripts/build-app.sh [release|debug]
set -eu
cd "$(dirname "$0")/.."
config=${1:-release}

swift build -c "$config" --product HexOverlay
bin=$(swift build -c "$config" --show-bin-path)

app=build/HexOverlay.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/HexOverlay" "$app/Contents/MacOS/HexOverlay"
cp Support/Icons/*.svg Support/AppIcon.icns "$app/Contents/Resources/"
cp Support/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "$PWD/$app"
