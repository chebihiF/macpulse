#!/bin/bash
# Vérifie que le contrôle réseau laisse passer le code sain et bloque le code fautif.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Sources"

reset() {
    echo 'let package = 1' > "$tmp/Package.swift"
    echo "$1" > "$tmp/Sources/A.swift"
}
expect_pass() { reset "$1"; "$here/check-no-network.sh" "$tmp" > /dev/null 2>&1 || { echo "Refusé à tort : $1"; exit 1; }; }
expect_fail() { reset "$1"; ! "$here/check-no-network.sh" "$tmp" > /dev/null 2>&1 || { echo "Accepté à tort : $1"; exit 1; }; }

expect_pass 'let url = URL(filePath: "/tmp")'
expect_fail 'let s = URLSession.shared'
expect_fail 'import Network'
expect_fail 'let u = "https://example.com"'

reset 'let a = 1'
echo '.package(url: "x", from: "1.0.0")' >> "$tmp/Package.swift"
! "$here/check-no-network.sh" "$tmp" > /dev/null 2>&1 || { echo "Dépendance acceptée à tort"; exit 1; }
echo "Contrôle réseau : OK"
