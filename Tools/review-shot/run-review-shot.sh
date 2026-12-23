#!/bin/bash
# Ultimate Lifetime App Review screenshot of Blip's Pro screen, in the soren27 guest only (never the host).
# usage: run-review-shot.sh <out.png>   (the project is generated here, on the host, without building)
set -u
OUTPNG=$1
WT=$(cd "$(dirname "$0")/../.." && pwd)
LOCK=/var/folders/sq/mrnkl0jn0xx4qmfddyt90vd80000gn/T/soren-vm.lock
SSHO=(-i "$HOME/.ssh/soren_vm_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no -o ServerAliveInterval=30)
load() { uptime | awk '{gsub(",","",$(NF-2)); print int($(NF-2))}'; }
(cd "$WT" && xcodegen generate >/dev/null 2>&1) || { echo "xcodegen failed"; exit 1; }
LOCAL=$(mktemp -u /tmp/review-shot.XXXXXX)
node "$WT/Tools/review-shot/gen-review-storekit.mjs" com.blainemiller.Blip --own-nc com.blainemiller.Blip.pro=4.99 > "$LOCAL.storekit" || exit 1
until [ "$(load)" -lt 15 ]; do sleep 60; done
until mkdir "$LOCK" 2>/dev/null; do sleep 20; done
printf '{"pid":%d,"at":%d000,"label":"blip-review-shot"}' $$ "$(date +%s)" > "$LOCK/owner.json"
G=admin@$(tart ip soren27); B=/Volumes/QA/tmp/blip-review
cleanup() { ssh "${SSHO[@]}" "$G" "rm -rf $B; xcrun simctl shutdown all 2>/dev/null; xcrun simctl delete \"Review Shot iPhone 17 Pro Max\" 2>/dev/null; true" >/dev/null 2>&1; rm -f "$LOCAL.storekit"; rm -rf "$LOCK"; }
trap cleanup EXIT
gs() { ssh "${SSHO[@]}" "$G" "$@"; }
gs "rm -rf $B; mkdir -p $B/src"
rsync -a --delete --exclude .git --exclude build --exclude DerivedData --exclude .build --exclude '*.xcresult' --exclude android --exclude desktop -e "ssh ${SSHO[*]}" "$WT/" "$G:$B/src/" >/dev/null 2>&1
scp -q "${SSHO[@]}" "$LOCAL.storekit" "$G:$B/review.storekit"
RT=$(gs "xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]+' | tail -1")
SIM=$(gs "xcrun simctl create 'Review Shot iPhone 17 Pro Max' com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max $RT")
echo "sim=$SIM"
gs "xcrun simctl shutdown all 2>/dev/null; cd $B/src && TEST_RUNNER_STOREKIT_CONFIG=$B/review.storekit TEST_RUNNER_REVIEW_SHOT_OUT=$B/shot.png xcodebuild test -project Blip.xcodeproj -scheme BlipMobileUITests -destination 'platform=iOS Simulator,id=$SIM' -only-testing:BlipMobileUITests/BlipReviewShotUITests -skipPackagePluginValidation -skipMacroValidation CODE_SIGNING_ALLOWED=NO -parallel-testing-enabled NO -derivedDataPath $B/dd > $B/t.log 2>&1; echo \$? > $B/t.exit" >/dev/null 2>&1
echo "exit=$(gs cat $B/t.exit)"
scp -q "${SSHO[@]}" "$G:$B/t.log" "$(dirname "$OUTPNG")/blip-review-t.log"
scp -q "${SSHO[@]}" "$G:$B/shot.png" "$OUTPNG" && echo "png=$OUTPNG"
