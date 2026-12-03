#!/bin/sh
# Builds build/Hexpert.app with SwiftPM.
# Usage: scripts/build-app.sh [release|debug]
# scripts/release sets HEXPERT_VERSION, like 0.1.0, to stamp the bundle.
set -eu
cd "$(dirname "$0")/.."
config=${1:-release}

swift build -c "$config" --product Hexpert
bin=$(swift build -c "$config" --show-bin-path)

app=build/Hexpert.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Hexpert" "$app/Contents/MacOS/Hexpert"
cp Support/Icons/*.svg Support/AppIcon.icns "$app/Contents/Resources/"
cp Support/Info.plist "$app/Contents/Info.plist"
if [ -n "${HEXPERT_VERSION:-}" ]; then
  /usr/libexec/PlistBuddy \
    -c "Set :CFBundleShortVersionString $HEXPERT_VERSION" \
    -c "Set :CFBundleVersion $HEXPERT_VERSION" \
    "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
echo "$PWD/$app"
