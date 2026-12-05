#!/usr/bin/env bash
#
# The same Duo captures as capture_duo.sh (every scene once, on the panel DUO_PLAN in .local-screenshots.conf assigns it; English plus
# CAP_LOCALES through launch arguments only), driven by Hank (see _shared/screenshots/hank-capture.sh: hank_capture_duo). Same
# precondition: two booted iPhone Duo simulators, one folded and one unfolded; this never boots or shuts one down.
# Output: docs/appstore-screenshots/iphone-duo-cover/ and iphone-duo-inner/ (+ <locale>/ with CAP_LOCALES). (CAP_SCENES-style retakes stay in capture_duo.sh.)
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
SHARED=""; d="$PROJECT_ROOT"
while [ "$d" != "/" ]; do [ -d "$d/_shared/screenshots" ] && { SHARED="$d/_shared"; break; }; d="$(dirname "$d")"; done
[ -n "$SHARED" ] || { echo "could not locate _shared" >&2; exit 1; }
# shellcheck disable=SC1091
source "$SHARED/screenshots/hank-capture.sh"
# shellcheck disable=SC1091
source "$PROJECT_ROOT/.local-screenshots.conf"
BUNDLE_ID="com.blainemiller.Blip"
SCHEME="BlipMobile"; PROJECT="Blip.xcodeproj"
SCENES_FILE="Tools/blip-duo.shots.json"
OUT_DIR="${HANK_DUO_OUT:-$PROJECT_ROOT/docs/appstore-screenshots}"
XCODEGEN=1
BUILD_SDK="iphonesimulator"
export CAP_APP_NAME="Blip"
[ -n "${DUO_PLAN+x}" ] || DUO_PLAN=(01:inner 02:cover 03:inner 04:cover 05:inner)
export HANK_BASE=true; [ "${CAP_SKIP_CLEAN:-0}" = 1 ] && HANK_BASE=false
[ "${CAP_SKIP_CLEAN:-0}" = 1 ] && CAP_SKIP_BASE=1
hank_capture_duo
