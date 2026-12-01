#!/bin/bash
# Compile et assemble build/MacPulse.app (signature locale, pour usage sur sa propre machine).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product MacPulseApp
binary="$(swift build -c release --show-bin-path)/MacPulseApp"
app="build/MacPulse.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/MacPulseApp"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
echo "Application prête : $app"
