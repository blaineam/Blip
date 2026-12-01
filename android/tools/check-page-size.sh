#!/bin/bash
# Fails unless every 64-bit native library in an APK or AAB can load on 16 KB memory pages
# (Google Play's requirement). Uses the NDK's llvm-readelf: ANDROID_NDK_HOME must be set.
#   tools/check-page-size.sh app-release.aab
set -euo pipefail
package=$1
readelf=$(ls -d "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin/llvm-readelf | head -1)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
unzip -q "$package" '*.so' -d "$dir"
checked=0
bad=0
while IFS= read -r so; do
    checked=$((checked + 1))
    for align in $("$readelf" -lW "$so" | awk '$1 == "LOAD" { print $NF }'); do
        if [ $((align)) -lt 16384 ]; then
            echo "::error::${so#"$dir"/} has a LOAD segment aligned to $align"
            bad=1
            break
        fi
    done
done < <(find "$dir" -name '*.so' \( -path '*arm64-v8a*' -o -path '*x86_64*' \))
[ "$checked" -gt 0 ] || { echo "no 64-bit native libraries in $package" >&2; exit 1; }
[ "$bad" -eq 0 ] && echo "16 KB pages: $checked libraries ok"
exit "$bad"
