#!/bin/bash
# Signale le code réseau et les dépendances externes. Filet contre les oublis, pas une preuve d'absence de trafic.
set -uo pipefail
root="${1:-$(dirname "$0")/..}"

pattern='URLSession|URLRequest|NSURLConnection|import[[:space:]]+(Network|CFNetwork|WebKit)|NWConnection|NWListener|AsyncImage|CFSocket|CFStream|socket\(|https?://|/(curl|wget)([^[:alnum:]]|$)'
failed=0

if grep -rnE "$pattern" "$root/Sources"; then
    echo "Code réseau détecté dans Sources." >&2
    failed=1
fi
if grep -nE '\.package\(' "$root/Package.swift"; then
    echo "Dépendance externe détectée dans Package.swift." >&2
    failed=1
fi
exit "$failed"
