#!/bin/bash
# Captures Blip's store screenshots from a booted emulator running a DEBUG build made with
# -PblipStore=play. ADB / ANDROID_SERIAL pick the adb binary and device.
#   tools/screenshots.sh out-dir [language]     (a Play language such as de-DE; default en-US)
# It cleans the status bar, sets a phone-sized display, and shows a neutral device name.
set -euo pipefail
out=$1
adb=${ADB:-adb}
pkg=com.blainemiller.blip
language=${2:-en-US}
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$out"

# The on-screen text for an English key, from the catalog the app ships.
label() {
    python3 - "$root/app/src/main/assets/strings.json" "$language" "$1" <<'PY'
import json, sys
catalog, language, key = json.load(open(sys.argv[1], encoding="utf-8")), sys.argv[2], sys.argv[3]
short = {"pt-BR": "pt-BR", "zh-CN": "zh-Hans"}.get(language, language.split("-")[0])
row = catalog["strings"].get(key)
column = catalog["langs"].index(short) if short in catalog["langs"] else None
print(row[column] if row and column is not None and row[column] else key)
PY
}
device_name=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1],encoding="utf-8"))[sys.argv[2]])' "$root/play/shots/device-names.json" "$language")

dump() {
    "$adb" shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
    "$adb" shell cat /sdcard/ui.xml 2>/dev/null || true
}
find_bounds() { # text [last]
    printf '%s' "$(dump)" | tr '>' '\n' | grep -E "(text|content-desc)=\"$1\"" |
        { if [ "${2:-}" = last ]; then tail -1; else head -1; fi; } |
        sed -E 's/.*bounds="\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\]".*/\1 \2 \3 \4/' || true
}
tap() {
    local b i
    for i in 1 2 3 4 5 6; do
        b=$(find_bounds "$1" "${2:-}")
        if [ -n "$b" ]; then
            read -r x1 y1 x2 y2 <<<"$b"
            "$adb" shell input tap $(((x1 + x2) / 2)) $(((y1 + y2) / 2))
            sleep 2
            return 0
        fi
        "$adb" shell input swipe 700 2200 700 1200 400
        sleep 2
    done
    echo "no \"$1\" on screen" >&2
    exit 1
}
wait_for() { # regex seconds
    local end=$((SECONDS + $2))
    while [ $SECONDS -lt $end ]; do
        dump | grep -qE "text=\"[^\"]*$1" && return 0
        sleep 3
    done
    echo "timed out waiting for $1" >&2
    exit 1
}
demo() { "$adb" shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
clean_status_bar() {
    "$adb" shell settings put global sysui_demo_allowed 1
    demo enter
    demo clock -e hhmm 0941
    demo battery -e level 82 -e plugged false
    demo network -e wifi show -e level 4 -e fully true
    demo network -e mobile hide
    demo notifications -e visible false
}
shot() {
    sleep 2
    clean_status_bar
    sleep 1
    "$adb" exec-out screencap -p >"$out/$1.png"
    echo "captured $1"
}
back() { "$adb" shell input keyevent KEYCODE_BACK; sleep 2; }

"$adb" shell wm size 1440x3120
"$adb" shell wm density 560
"$adb" shell cmd uimode night yes >/dev/null
"$adb" shell setprop debug.blip.device_name "'$device_name'"
"$adb" emu power capacity 82 >/dev/null
"$adb" emu power ac off >/dev/null
"$adb" emu power status discharging >/dev/null
# Old results would show in the history (and under the emulator's own name).
"$adb" shell pm clear "$pkg" >/dev/null
# The ping screen's address, saved as Settings would. Typing it fails under Japanese and Chinese
# keyboards. Emulators drop pings to the internet; their own gateway (10.0.2.2) answers.
printf '<map><string name="pingTarget">10.0.2.2</string></map>\n' |
    "$adb" shell "run-as $pkg sh -c 'mkdir -p shared_prefs && cat > shared_prefs/blip.xml'"
"$adb" shell cmd locale set-app-locales "$pkg" --locales "$language" >/dev/null
"$adb" shell am start -W -n "$pkg/.MainActivity" >/dev/null
sleep 20
shot 01-overview

tap "$(label "Bench")"
tap "$(label "Run Benchmark")"
sleep 20
wait_for "$(label "Run Benchmark")" 300
wait_for "$(label "Last result")" 10
shot 02-bench

tap "$(label "Overview")"
tap "$(label "Storage")"
tap "256 MB"
tap "$(label "Run Test")"
wait_for "$(label "Random 4K read")" 180
shot 03-storage
back

tap "$(label "Network")" last
tap "Ping" last
wait_for "$(label "Average")" 40
sleep 14
# play/shots has no 04-ping until it is retaken: the old one showed a Traceroute button, which the
# Google Play edition doesn't have. Add it back there, and to tools/play.test.mjs, once framed.
shot 04-ping
tap "$(label "Overview")"
tap "$(label "Memory")"
shot 05-memory
echo done
