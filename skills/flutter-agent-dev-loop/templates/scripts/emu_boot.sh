#!/usr/bin/env bash
# Boot an Android emulator by AVD name if it isn't running, wait for boot to
# complete, mute it, and print its adb serial on the LAST line.
#
#   SERIAL=$(bash scripts/emu_boot.sh dev-android | tail -1)    # e.g. emulator-5554
#
# The serial depends on boot order (5554, 5556, ...), so always read it; never
# assume it. Boot through this script rather than a bare `emulator -avd ... &`:
# the boot is recorded against the agent session (dev_claims.sh) so the
# SessionEnd hook can kill an emulator this session started. An idle emulator
# still costs a core or two; forgotten ones pile up and slow the host.
#
# Env: ANDROID_HOME / ANDROID_SDK_ROOT (default ~/Library/Android/sdk on macOS,
# ~/Android/Sdk on Linux), EMU_ARGS (extra emulator flags, e.g. -no-window).
set -u
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
. "$SCRIPTS/dev_claims.sh"

AVD=${1:-}
[[ -n "$AVD" ]] || { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
case "$(uname -s)" in Darwin) DEF_SDK="$HOME/Library/Android/sdk" ;; *) DEF_SDK="$HOME/Android/Sdk" ;; esac
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$DEF_SDK}}"
ADB="$SDK/platform-tools/adb"
EMU="$SDK/emulator/emulator"
"$EMU" -list-avds 2>/dev/null | grep -qx "$AVD" \
  || { echo "no AVD named $AVD (have: $("$EMU" -list-avds 2>/dev/null | tr '\n' ' '))" >&2; exit 1; }

serial_of() {
  local s
  for s in $("$ADB" devices 2>/dev/null | awk 'NR>1 && $1 ~ /^emulator-/ {print $1}'); do
    [[ "$("$ADB" -s "$s" emu avd name 2>/dev/null | head -1 | tr -d '\r')" == "$1" ]] \
      && { echo "$s"; return 0; }
  done
  return 1
}

# Detach into its own process session so it outlives the calling shell
# (Linux has setsid(1); macOS doesn't, so use perl's).
if command -v setsid >/dev/null; then DETACH=(setsid)
else DETACH=(perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV'); fi

BOOTED_HERE=0
SERIAL=$(serial_of "$AVD")
if [[ -z "$SERIAL" ]]; then
  BOOTED_HERE=1
  LOGF="/tmp/emu_${AVD}.log"
  echo "booting $AVD (log $LOGF)" >&2
  # shellcheck disable=SC2086
  nohup "${DETACH[@]}" "$EMU" -avd "$AVD" -no-snapshot-save ${EMU_ARGS:-} \
    > "$LOGF" 2>&1 < /dev/null &
  for _ in $(seq 1 90); do SERIAL=$(serial_of "$AVD") && break; sleep 2; done
  [[ -n "$SERIAL" ]] || { echo "$AVD did not appear in adb devices" >&2; exit 1; }
fi
for _ in $(seq 1 120); do
  [[ "$("$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]] && break
  sleep 2
done
# `cmd media_session volume --set 0` silently does nothing right after boot;
# this sticks. Read back: adb shell cmd media_session volume --stream 3 --get
"$ADB" -s "$SERIAL" shell cmd audio set-volume 3 0 >/dev/null 2>&1

# A boot-only claim ("emu:<avd>" in the fifo column); dev_run.sh adds its fifo's.
claim_record "emu:$AVD" "android:$AVD" "$BOOTED_HERE"
echo "$SERIAL"
