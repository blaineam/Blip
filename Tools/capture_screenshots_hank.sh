#!/usr/bin/env bash
#
# The same captures as capture_screenshots.sh, driven by Hank (see _shared/screenshots/hank-capture.sh):
# scenes, seeds, appearance per scene and locales live in Tools/blip.shots.json.
# Usage: ./Tools/capture_screenshots_hank.sh [device-key]   # e.g. ipad-13 to redo one leg
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
# shellcheck disable=SC1091
source "$PROJECT_ROOT/../_shared/screenshots/hank-capture.sh"

BUNDLE_ID="com.blainemiller.Blip"
SCHEME="BlipMobile"
PROJECT="Blip.xcodeproj"
# DEDICATED simulators, created on first use and ERASED every run: shared ones carried another app's stuck
# permission alert into every 2026-09 frame. A foreign-app check follows the install.
DEVICES=(
    "Blip Shots iPhone 17 Pro Max|com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max:iphone-6.9"
    "Blip Shots iPad Pro 13-inch (M5)|com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB:ipad-13"
)
SCENES_FILE="Tools/blip.shots.json"
OUT_DIR="$PROJECT_ROOT/docs/appstore-screenshots"
DERIVED_PREFIX="/tmp/blip-screenshots-dd"   # outside iCloud-synced Documents (codesign rejects "detritus")
XCODEGEN=1
UNINSTALL_FIRST=1
ERASE_FIRST=1
FOREIGN_APPS_CHECK=1
[ -n "${1:-}" ] && export CAP_DEVICES="$1"
hank_capture
