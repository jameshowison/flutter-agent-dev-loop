#!/usr/bin/env bash
# Start a detached burst of screenshots BEFORE you trigger transient UI
# (a snackbar, a count-in, an animation, a toast). Tool calls are seconds
# apart, so tap-then-screenshot samples a moment several seconds late and
# makes it look as if the feature never fired.
#
#   bash scripts/burst_screenshots.sh DEVICE [COUNT=20] [DELAY_S=2] [OUTDIR=/tmp/shots_<device>]
#   ... now send the tap (Marionette, adb, etc.) ...
#   bash scripts/burst_screenshots.sh --dedupe /tmp/shots_<device>   # which frames differ
#
# DEVICE: an iOS Simulator name, an adb serial (emulator-5554), or "macos"
# (whole screen; macOS needs Screen Recording permission for the terminal).
# Each simctl capture takes ~0.5 s, so 20 frames cover ~10 s.
#
# Simulator screenshots are always in the device's NATIVE frame: a landscape
# app comes out portrait-shaped and rotated. Don't infer orientation from them.
# Write crops/rotations to a different directory, or the dedupe list doubles.
set -u
if [[ "${1:-}" == --dedupe ]]; then
  dir=${2:?dir}
  if command -v md5 >/dev/null; then sum() { md5 -q "$@"; }; else sum() { md5sum "$@" | cut -d' ' -f1; }; fi
  for f in "$dir"/f*.png; do printf '%s %s\n' "$(sum "$f")" "$(basename "$f")"; done \
    | awk '$1!=prev {print $2 "  (new frame)"} {prev=$1}'
  exit 0
fi
DEVICE=${1:?device}; COUNT=${2:-20}; DELAY=${3:-2}
OUT=${4:-/tmp/shots_$(printf '%s' "$DEVICE" | tr -c 'A-Za-z0-9_.-' '_')}
rm -rf "$OUT" && mkdir -p "$OUT"

case "$DEVICE" in
  emulator-*|*:*) CAP="adb -s '$DEVICE' exec-out screencap -p > \"\$f\"" ;;
  macos) CAP="screencapture -x \"\$f\"" ;;
  *) CAP="xcrun simctl io '$DEVICE' screenshot \"\$f\" >/dev/null 2>&1" ;;
esac
# Android serials of physical devices are plain strings: pass ADB_SERIAL=1 to force adb.
[[ -n "${ADB_SERIAL:-}" ]] && CAP="adb -s '$DEVICE' exec-out screencap -p > \"\$f\""

nohup bash -c "sleep $DELAY; for i in \$(seq -w 1 $COUNT); do f=$OUT/f\$i.png; $CAP; done" \
  >/dev/null 2>&1 &
echo "burst armed: $COUNT frames into $OUT, starting in ${DELAY}s -- act now"
