#!/bin/sh
# Refresh the in-repo library-only copy of the shared Miller Suite package (Vendor/MillerSuite) from the checkout at <Apps>/_shared/MillerSuite so a clean clone and CI build without it. Run after the package changes, and commit the result.
set -eu
SRC="${1:-$HOME/Documents/mine/Personal/Apps/_shared/MillerSuite}"
DST="$(cd "$(dirname "$0")/.." && pwd)/Vendor/MillerSuite"
[ -f "$SRC/Package.swift" ] || { echo "no MillerSuite at $SRC (pass its path as \$1)" >&2; exit 1; }
rm -rf "$DST/Sources"; mkdir -p "$DST"
cp -R "$SRC/Sources" "$DST/Sources"
# Library only: the tests live with the package.
grep -v 'testTarget' "$SRC/Package.swift" > "$DST/Package.swift"
echo "synced $SRC -> $DST"
