#!/bin/bash
# The Google Play edition never mentions a paid version, a licence key, a purchase or a donation
# (docs/PRO.md). Fails if one of those words or addresses is in the bundle: code, string catalog,
# resources and native libraries alike.
#   tools/check-play-purity.sh app-release.aab
#   tools/check-play-purity.sh --expect-paid app-release.apk
# The second form is the control: the direct build does carry the words, so a scan that finds none
# there is broken. BUNDLE-METADATA (R8's name map, for Play Console only) is not installed on a
# device, and is not scanned.
set -euo pipefail
expect_paid=
if [ "${1:-}" = --expect-paid ]; then expect_paid=1; shift; fi
[ $# -eq 1 ] || { echo "usage: $0 [--expect-paid] <app.aab|app.apk>" >&2; exit 2; }
package=$1
words=(
    'Blip Pro' 'license key' 'licence key' 'Miller Suite' 'BLP1' 'BLPR1' 'checkout'
    'licensed.wemiller.com' 'licensed-test.wemiller.com' '/v1/claim'
    'com/blainemiller/blip/pro/DirectLicensing' 'com/blainemiller/blip/pro/License;'
    'com.android.billingclient' 'com/android/billingclient'
    'ko-fi.com' 'github.com/sponsors'
)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
unzip -q "$package" -x 'BUNDLE-METADATA/*' -d "$dir" 2>/dev/null || [ $? -eq 11 ]
# A bundle keeps these under base/, an APK at its top.
for part in 'classes.dex' 'strings.json' 'libblip_android.so'; do
    [ -n "$(find "$dir" -name "$part" -print -quit)" ] || { echo "::error::no $part in $package: nothing was checked"; exit 1; }
done
found=0
for word in "${words[@]}"; do
    while IFS= read -r file; do
        found=$((found + 1))
        [ -n "$expect_paid" ] || echo "::error::\"$word\" is in ${file#"$dir"/}"
    done < <(grep -rlaiF -- "$word" "$dir" || true)
done
if [ -n "$expect_paid" ]; then
    [ "$found" -gt 0 ] || { echo "::error::no paid wording in $package, which has it: the scan is broken"; exit 1; }
    echo "control: $found matches in the direct build, as expected"
    exit 0
fi
[ "$found" -eq 0 ] || exit 1
echo "no mention of a paid version in $(basename "$package") ($(find "$dir" -type f | wc -l | tr -d ' ') files, ${#words[@]} words)"
