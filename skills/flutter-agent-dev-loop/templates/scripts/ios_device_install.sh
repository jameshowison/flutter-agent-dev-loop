#!/usr/bin/env bash
# Build and install on a physical iPhone/iPad, avoiding two traps:
#
#  1. `flutter install` does NOT rebuild. It reinstalls whatever is in
#     build/ios/iphoneos/Runner.app and exits 0, even if that binary is hours
#     old. So this always builds first, then prints the artifact's mtime.
#  2. `flutter install` / `flutter run` uninstall the old app first, and iOS
#     drops the developer-trust record when the last app signed by your
#     certificate leaves the device -- so the user has to re-trust in Settings
#     every time. `xcrun devicectl device install app` installs over the top,
#     keeping trust, permissions and the app's data.
#
#   bash scripts/ios_device_install.sh [DEVICE] [--no-build] [--profile|--release] [--dart-define=...]
#
# DEVICE: the device's name as `xcrun devicectl list devices` shows it
# (default $IOS_DEVICE). Env: FLUTTER_FLAVOR.
#
# A release build has no on-screen build stamp (it is debug-only), so confirm
# the install by the feature you came to test, plus the mtime printed below.
# Never pass --remove-existing-content to devicectl: it wipes the app's data.
#
# Progress goes to device_install.log with a heartbeat while a phase is quiet;
# run this in the background and `tail -f device_install.log`.
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=release; NO_BUILD=""; POS=(); BUILD_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --no-build) NO_BUILD=1 ;;
    --profile|--release) MODE="${arg#--}" ;;
    --*) BUILD_ARGS+=("$arg") ;;
    *) POS+=("$arg") ;;
  esac
done
DEVICE="${POS[0]:-${IOS_DEVICE:-}}"
[[ -n "$DEVICE" ]] || { echo "usage: $0 <device name> (or set IOS_DEVICE)" >&2; exit 2; }
[[ -n "${FLUTTER_FLAVOR:-}" ]] && BUILD_ARGS+=(--flavor "$FLUTTER_FLAVOR")
APP="build/ios/iphoneos/Runner.app"

LOG="device_install.log"; : > "$LOG"
exec > >(tee -a "$LOG") 2>&1
T0=$(date +%s); PHASE_FILE=$(mktemp)
phase() { printf '%s %s\n' "$(date +%s)" "$1" > "$PHASE_FILE"; echo "[$(date +%H:%M:%S)] ▶ $1"; }
( while sleep 30; do
    read -r since name < "$PHASE_FILE" 2>/dev/null || continue
    echo "[$(date +%H:%M:%S)]   ... still $name ($(( $(date +%s) - since ))s)"
  done ) & HEARTBEAT=$!
finish() {
  local code=$?; kill "$HEARTBEAT" 2>/dev/null || true
  local name; name=$(cut -d' ' -f2- "$PHASE_FILE" 2>/dev/null || echo "?"); rm -f "$PHASE_FILE"
  if [[ $code -eq 0 ]]; then echo "✔ done in $(( $(date +%s) - T0 ))s"
  else echo "✘ FAILED while $name (exit $code)"; fi
}
trap finish EXIT

# Fail in seconds, not after a long build, if the device is asleep or unreachable.
phase "checking $DEVICE is reachable"
xcrun devicectl device info details --timeout 30 --device "$DEVICE" >/dev/null \
  || { echo "can't reach $DEVICE: wake and unlock it, or plug it in" >&2; exit 1; }

if [[ -z "$NO_BUILD" ]]; then
  phase "flutter build ios --$MODE ${BUILD_ARGS[*]:-}"
  flutter build ios "--$MODE" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}
fi
[[ -d "$APP" ]] || { echo "no $APP" >&2; exit 1; }
# The exit code proves nothing; the artifact time does.
echo "installing artifact built at: $(stat -f '%Sm' -t '%F %T' "$APP/Frameworks/App.framework/App")"

phase "installing on $DEVICE (over the top)"
# --timeout: a wedged CoreDevice tunnel otherwise hangs forever.
xcrun devicectl device install app --timeout 300 --device "$DEVICE" "$APP"

# Free-team profiles expire after 7 days and the app stops launching.
if EXP=$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null); then
  echo "provisioning profile expires: $EXP"
fi
echo "If it won't launch: Settings > General > VPN & Device Management > trust the developer (once)."
