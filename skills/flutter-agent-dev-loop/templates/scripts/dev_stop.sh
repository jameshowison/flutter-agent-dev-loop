#!/usr/bin/env bash
# Stop dev servers started by dev_run.sh, and shut down the simulators and
# emulators those launches booted.
#
#   bash scripts/dev_stop.sh                 # this agent session's runs (needs a session id)
#   bash scripts/dev_stop.sh --session <id>  # another session's (the SessionEnd hook uses this)
#   bash scripts/dev_stop.sh --fifo <path>   # just the run on one fifo, no claims needed
#   bash scripts/dev_stop.sh --list          # every session's claims
#
# A simulator/emulator is left running if another live session claims it, if
# some other flutter run is still on it, or if it was already running before
# any of our launches (booted by hand or by someone else). A physical device is
# never touched beyond its flutter run.
set -u
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPTS/dev_claims.sh"

SID="$DEV_SESSION_ID"; LIST=""; ONE_FIFO=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --session) SID=${2:-}; shift ;;
    --fifo) ONE_FIFO=${2:-}; shift ;;
    --list) LIST=1 ;;
    *) echo "usage: $0 [--session <id>] [--fifo <path>] [--list]" >&2; exit 2 ;;
  esac
  shift
done

if [[ -n "$ONE_FIFO" ]]; then
  echo "stopping the run on $ONE_FIFO"
  stop_fifo "$ONE_FIFO"
  rm -f "$ONE_FIFO"
  exit 0
fi

if [[ -n "$LIST" ]]; then
  for f in "$DEV_CLAIMS_DIR"/*.tsv; do
    [[ -f "$f" ]] && awk -v s="$(basename "$f" .tsv)" '{print s "\t" $0}' "$f"
  done
  exit 0
fi

[[ -n "$SID" ]] || { echo "no session id (pass --session, or --fifo)" >&2; exit 2; }
CLAIM="$DEV_CLAIMS_DIR/$SID.tsv"
[[ -f "$CLAIM" ]] || { echo "session $SID: nothing to stop"; exit 0; }

echo "$(date '+%F %T') stopping session $SID"
SHUTDOWN=()
while IFS=$'\t' read -r fifo device booted _; do
  if [[ "$fifo" != emu:* ]]; then        # emu:<avd> = a boot with no fifo
    pids=$(fifo_pids "$fifo")
    if [[ -n "$pids" ]]; then
      echo "  $device: stopping flutter run + pipe holder on $fifo (pid $(echo $pids))"
      stop_fifo "$fifo"
    fi
    rm -f "$fifo"
  fi
  [[ "$booted" == 1 ]] && SHUTDOWN+=("$device")
done < "$CLAIM"
rm -f "$CLAIM"

[[ ${#SHUTDOWN[@]} -gt 0 ]] || exit 0
sleep 2   # let killed runs exit before asking what else is on the device

case "$(uname -s)" in Darwin) DEF_SDK="$HOME/Library/Android/sdk" ;; *) DEF_SDK="$HOME/Android/Sdk" ;; esac
ADB="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$DEF_SDK}}/platform-tools/adb"
emu_serial() {
  local s
  for s in $("$ADB" devices 2>/dev/null | awk 'NR>1 && $1 ~ /^emulator-/ {print $1}'); do
    [[ "$("$ADB" -s "$s" emu avd name 2>/dev/null | head -1 | tr -d '\r')" == "$1" ]] \
      && { echo "$s"; return 0; }
  done
  return 1
}

for device in $(printf '%s\n' "${SHUTDOWN[@]}" | sort -u); do
  if [[ "$device" == android:* ]]; then
    serial=$(emu_serial "${device#android:}")
    if [[ -z "$serial" ]]; then echo "  $device: not running"
    elif claim_device_elsewhere "$device" "$SID"; then echo "  $device: claimed by another session, leaving it"
    elif [[ -n "$(device_run_pids "$serial")" ]]; then echo "  $device: another flutter run is on it, leaving it"
    else echo "  $device: killing emulator $serial"; "$ADB" -s "$serial" emu kill 2>&1 | sed 's/^/    /'
    fi
  elif command -v xcrun >/dev/null; then
    if claim_device_elsewhere "$device" "$SID"; then echo "  $device: claimed by another session, leaving it"
    elif [[ -n "$(device_run_pids "$device")" ]]; then echo "  $device: another flutter run is on it, leaving it"
    else echo "  $device: shutting down"; xcrun simctl shutdown "$device" 2>&1 | sed 's/^/    /'
    fi
  fi
done
