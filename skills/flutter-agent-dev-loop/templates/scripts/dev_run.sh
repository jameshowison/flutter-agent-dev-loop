#!/usr/bin/env bash
# Start (or restart) `flutter run` as a long-lived dev server fed by a fifo.
# Safe to re-run: it kills only the previous run on THIS fifo first.
#
#   bash scripts/dev_run.sh [DEVICE] [--takeover] [-- extra flutter run args]
#
# DEVICE (default: $DEVICE, else macos on a Mac host, linux on a Linux host):
#   macos | linux | windows        desktop app (fastest inner loop)
#   chrome | edge | web-server     web
#   <AVD name>, e.g. dev-android   Android emulator, booted via emu_boot.sh
#   <adb serial>                   a connected Android device
#   <simulator name>, e.g. dev-iphone-se   iOS Simulator (macOS host), booted if needed
#   anything else                  passed to `flutter run -d` as is (e.g. a physical device name)
#
# Environment (all optional):
#   FLUTTER_FIFO   control pipe   (default /tmp/flutter_ctl_<project>_<device>)
#   FLUTTER_LOG    log file       (default flutter_run_<device>.log in the repo root)
#   FLUTTER_FLAVOR build flavor   (adds --flavor)
#   FLUTTER_TARGET entrypoint     (adds -t, e.g. lib/main_dev.dart)
#   DEV_VIEWPORT   e.g. 375x667   (adds --dart-define=DEV_VIEWPORT=...; see lib/debug/dev_viewport.dart)
#   FLUTTER_BIN    flutter executable (default: flutter on PATH)
#
# Then:
#   echo r > "$FIFO"   hot reload      echo R > "$FIFO"   hot restart      echo q > "$FIFO"   quit
#   tail -n 30 "$LOG"
#
# If another flutter run already holds the device (another session's), this
# refuses unless --takeover. The launch is recorded against the agent session
# (dev_claims.sh) so a SessionEnd hook can clean up (dev_stop.sh).
set -u
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPTS/.." && pwd)"
cd "$ROOT"
. "$SCRIPTS/dev_claims.sh"

TAKEOVER=""; POS=(); FLUTTER_ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --takeover) TAKEOVER=1 ;;
    --) shift; FLUTTER_ARGS+=("$@"); break ;;
    --*) FLUTTER_ARGS+=("$1") ;;          # e.g. --dart-define=X=1, --profile
    *) POS+=("$1") ;;
  esac
  shift
done

case "$(uname -s)" in
  Darwin) HOST=macos ;;
  Linux) HOST=linux ;;
  *) HOST=windows ;;
esac
DEVICE="${POS[0]:-${DEVICE:-$HOST}}"
PROJECT="$(basename "$ROOT")"
SAFE_DEVICE="$(printf '%s' "$DEVICE" | tr -c 'A-Za-z0-9_.-' '_')"
FIFO="${FLUTTER_FIFO:-/tmp/flutter_ctl_${PROJECT}_${SAFE_DEVICE}}"
LOG="${FLUTTER_LOG:-$ROOT/flutter_run_${SAFE_DEVICE}.log}"
FLUTTER="${FLUTTER_BIN:-flutter}"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$([[ $HOST == macos ]] && echo "$HOME/Library/Android/sdk" || echo "$HOME/Android/Sdk")}}"
ADB="$SDK/platform-tools/adb"
EMU="$SDK/emulator/emulator"

[[ -n "${FLUTTER_FLAVOR:-}" ]] && FLUTTER_ARGS+=(--flavor "$FLUTTER_FLAVOR")
[[ -n "${FLUTTER_TARGET:-}" ]] && FLUTTER_ARGS+=(-t "$FLUTTER_TARGET")
[[ -n "${DEV_VIEWPORT:-}" ]] && FLUTTER_ARGS+=("--dart-define=DEV_VIEWPORT=$DEV_VIEWPORT")

# ---- Work out what kind of device this is, and boot it if needed ----------
BOOTED_HERE=0
FLUTTER_DEVICE="$DEVICE"
CLAIM_DEVICE="$DEVICE"
case "$DEVICE" in
  macos|linux|windows) KIND=desktop ;;
  chrome|edge|web-server) KIND=web ;;
  *)
    if [[ -x "$EMU" ]] && "$EMU" -list-avds 2>/dev/null | grep -qx "$DEVICE"; then
      KIND=android-emulator
      FLUTTER_DEVICE=$(bash "$SCRIPTS/emu_boot.sh" "$DEVICE" | tail -1)
      [[ "$FLUTTER_DEVICE" == emulator-* ]] || { echo "could not boot AVD $DEVICE" >&2; exit 1; }
      CLAIM_DEVICE="android:$DEVICE"   # emu_boot.sh records the boot itself
    elif [[ -x "$ADB" ]] && "$ADB" devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1}' | grep -qx "$DEVICE"; then
      KIND=android-device
      CLAIM_DEVICE="android:$DEVICE"
    elif [[ $HOST == macos ]] && xcrun simctl list devices 2>/dev/null | grep -qF "    $DEVICE ("; then
      KIND=ios-sim
      # The trailing " (" stops dev-iphone matching dev-iphone-se.
      xcrun simctl list devices | grep -F "    $DEVICE (" | grep -q Booted || BOOTED_HERE=1
      xcrun simctl boot "$DEVICE" 2>/dev/null || true
      for _ in $(seq 1 30); do
        xcrun simctl list devices | grep -F "    $DEVICE (" | grep -q Booted && break
        sleep 1
      done
      open -a Simulator 2>/dev/null || true
    else
      KIND=other
      echo "note: $DEVICE is not a desktop/web id, AVD, adb serial or simulator name;" >&2
      echo "      passing it to flutter run -d as is (see: $FLUTTER devices)" >&2
    fi ;;
esac

# ---- Stop our previous run; refuse to fight another session's -------------
OWN=$(fifo_pids "$FIFO")
OTHERS=""
for pid in $(device_run_pids "$FLUTTER_DEVICE"); do
  grep -qx "$pid" <<<"$OWN" || OTHERS+="$pid "
done
if [[ -n "$OTHERS" ]]; then
  if [[ -n "$TAKEOVER" ]]; then
    echo "taking over $DEVICE from flutter run pid(s) $OTHERS"
    kill $OTHERS 2>/dev/null
  else
    echo "error: $DEVICE already has a flutter run not on $FIFO (pid $OTHERS)." >&2
    echo "       Another session may be using it. Use another device (and so another" >&2
    echo "       fifo), or pass --takeover to kill it." >&2
    exit 1
  fi
fi
[[ -n "$OWN" ]] && stop_fifo "$FIFO"

# ---- Stamp, then launch --------------------------------------------------
STAMP=$(bash "$SCRIPTS/gen_build_info.sh")

rm -f "$FIFO"
mkfifo "$FIFO"
# Both processes detached: each agent Bash call is a fresh shell, and must not
# take the server with it when it returns. The `sleep` holds the fifo's write
# end open; without it, flutter run sees EOF and every later `echo r > fifo`
# goes nowhere. (`exec 3>fifo` would last only as long as this shell.)
nohup bash -c 'exec "$0" run -d "$1" "${@:4}" < "$2" > "$3" 2>&1' \
  "$FLUTTER" "$FLUTTER_DEVICE" "$FIFO" "$LOG" ${FLUTTER_ARGS[@]+"${FLUTTER_ARGS[@]}"} \
  >/dev/null 2>&1 &
nohup sleep "$PIPE_HOLDER_SECS" > "$FIFO" 2>/dev/null &

# (For an emulator, emu_boot.sh already recorded whether it booted it.)
claim_record "$FIFO" "$CLAIM_DEVICE" "$BOOTED_HERE"

echo "launched: device=$DEVICE ($KIND${FLUTTER_DEVICE:+, -d $FLUTTER_DEVICE})"
echo "pipe=$FIFO"
echo "log=$LOG"
echo "$STAMP"
echo "next: wait for 'VM Service' / 'Flutter run key commands' in the log, then read the stamp back from the app"
