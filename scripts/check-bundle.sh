#!/bin/bash
# Vérifie le paquet produit par bundle.sh : structure, version et signature.
set -euo pipefail
app="${1:-$(dirname "$0")/../build/MacPulse.app}"

test -x "$app/Contents/MacOS/MacPulseApp"
plutil -lint "$app/Contents/Info.plist" > /dev/null
codesign --verify --strict "$app"
if [ -n "${VERSION:-}" ]; then
    test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$VERSION"
fi
echo "Paquet : OK"
