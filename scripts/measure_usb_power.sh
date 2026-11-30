#!/bin/bash
# Measure whether a tablet streaming over USB runs on the Mac's port power alone or also
# drains its battery (README, "Battery over USB").
#
# Usage:
#   scripts/measure_usb_power.sh [--header] <label> <brightness 0-255> <white|black> \
#       <motion|busy|static> [settle seconds, default 25] [samples, default 30]
#
# Start streaming to the tablet first (and pick the refresh rate in Settings > Display);
# `adb` must reach the tablet. The script sets the tablet's brightness (manual mode),
# covers the SharpScreen display with scripts/power_test_pattern.swift, waits `settle`
# seconds, then reads `dumpsys battery` "current now" every 2 s. It puts the tablet's
# brightness back when it exits.
#
# Prints one CSV row:
#   label,brightness,bg,content,avg_ma,min_ma,max_ma,samples,stream_fps,stream_mbps
# stream_fps and stream_mbps average the Mac's last 10 "Pipeline:" lines in
# /tmp/sharpscreen.log.
#
# Reading the numbers: negative is current out of the battery. Measure with the battery
# held at a charge limit (Samsung's battery protection, for one) so it is not charging:
# then about -10 mA is the gauge's resting reading, and anything more negative is the
# load the port's power does not cover. Watts ≈ mA × battery voltage (~4.36 V).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PATTERN_SRC="$ROOT_DIR/scripts/power_test_pattern.swift"
PATTERN_BIN="${TMPDIR:-/tmp}/sharpscreen_power_test_pattern"
LOG=/tmp/sharpscreen.log

if [ "${1:-}" = "--header" ]; then
    echo "label,brightness,bg,content,avg_ma,min_ma,max_ma,samples,stream_fps,stream_mbps"
    shift
    [ $# -eq 0 ] && exit 0
fi
if [ $# -lt 4 ]; then
    sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
fi
label=$1; brightness=$2; bg=$3; content=$4; settle=${5:-25}; samples=${6:-30}

if [ ! -x "$PATTERN_BIN" ] || [ "$PATTERN_SRC" -nt "$PATTERN_BIN" ]; then
    swiftc -O -o "$PATTERN_BIN" "$PATTERN_SRC"
fi

old_brightness=$(adb shell settings get system screen_brightness | tr -d '\r')
old_mode=$(adb shell settings get system screen_brightness_mode | tr -d '\r')
pattern_pid=""
cleanup() {
    [ -n "$pattern_pid" ] && kill "$pattern_pid" 2>/dev/null || true
    adb shell settings put system screen_brightness "$old_brightness" >/dev/null 2>&1 || true
    adb shell settings put system screen_brightness_mode "$old_mode" >/dev/null 2>&1 || true
}
trap cleanup EXIT

adb shell settings put system screen_brightness_mode 0
adb shell settings put system screen_brightness "$brightness"
"$PATTERN_BIN" "$bg" "$content" >/dev/null 2>&1 &
pattern_pid=$!
sleep "$settle"
kill -0 "$pattern_pid" 2>/dev/null || { echo "test pattern exited (no SharpScreen display?)" >&2; exit 1; }

readings=()
for _ in $(seq 1 "$samples"); do
    readings+=("$(adb shell dumpsys battery | awk '/current now:/ {print $3; exit}')")
    sleep 2
done

pipeline=$(grep "Pipeline:" "$LOG" | tail -n 10 || true)
stream_fps=$(sed -E 's/.*Pipeline: ([0-9.]+)fps.*/\1/' <<<"$pipeline" | awk '{s+=$1} END {if (NR) printf "%.0f", s/NR}')
stream_mbps=$(sed -E 's/.*fps, ([0-9.]+)Mbps.*/\1/' <<<"$pipeline" | awk '{s+=$1} END {if (NR) printf "%.1f", s/NR}')

# "current now" is in µA.
printf '%s\n' "${readings[@]}" | awk -v l="$label" -v b="$brightness" -v bg="$bg" -v c="$content" \
    -v fps="$stream_fps" -v mbps="$stream_mbps" '
    { ma = $1 / 1000; s += ma; if (NR == 1 || ma < mn) mn = ma; if (NR == 1 || ma > mx) mx = ma }
    END { printf "%s,%s,%s,%s,%.0f,%.0f,%.0f,%d,%s,%s\n", l, b, bg, c, s / NR, mn, mx, NR, fps, mbps }'
