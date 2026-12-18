#!/usr/bin/env bash
# Build an APK that really contains the current Dart code, and optionally
# install it over the top (adb install -r keeps the app's data).
#
#   bash scripts/android_build.sh --profile [--install SERIAL]... [flutter build args]
#   bash scripts/android_build.sh --release --install <serial>
#
# Why not a bare `flutter build apk`: Gradle's merged/stripped copies of the
# compiled Dart (libapp.so) can go stale -- seen for over an hour in one
# project while Flutter wrote fresh ones beside them. Native changes got in,
# Dart changes didn't, so the app looked half updated and a correct fix looked
# broken. This deletes those copies first, then checks that the APK's
# libapp.so contains the build stamp just generated. That requires kBuildRef
# to be compiled into release builds too: reference it somewhere that is not
# tree-shaken (e.g. `debugPrint` it once in main, or store it in a const map
# that is read at runtime). Don't compare checksums; the APK's copy is stripped.
#
# Env: FLUTTER_FLAVOR. ABI checked: arm64-v8a (ABI=... to change).
set -uo pipefail
cd "$(dirname "$0")/.."

MODE=""; INSTALL=(); ARGS=()
FLAVOR="${FLUTTER_FLAVOR:-}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug|--profile|--release) MODE="${1#--}"; shift ;;
    --flavor) FLAVOR="$2"; shift 2 ;;
    --install) INSTALL+=("$2"); shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
[[ -n "$MODE" ]] || { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
[[ -n "$FLAVOR" ]] && ARGS+=(--flavor "$FLAVOR")
ABI="${ABI:-arm64-v8a}"

cap() { printf '%s%s' "$(printf '%s' "${1:0:1}" | tr a-z A-Z)" "${1:1}"; }
if [[ -n "$FLAVOR" ]]; then VARIANT="$FLAVOR$(cap "$MODE")"; else VARIANT="$MODE"; fi
for d in merged_jni_libs merged_native_libs stripped_native_libs; do
  rm -rf "build/app/intermediates/$d/$VARIANT"
done

bash scripts/gen_build_info.sh >/dev/null
STAMP="$(sed -n "s/.*kBuildRef = '\(.*\)';.*/\1/p" lib/build_info.dart)"
echo "▶ flutter build apk --$MODE ${ARGS[*]:-}"
flutter build apk "--$MODE" ${ARGS[@]+"${ARGS[@]}"} || { echo "✘ build failed" >&2; exit 1; }
APK="build/app/outputs/flutter-apk/app${FLAVOR:+-$FLAVOR}-$MODE.apk"
[[ -f "$APK" ]] || { echo "✘ no $APK" >&2; exit 1; }

if [[ "$MODE" != debug ]]; then   # debug is JIT: no libapp.so to check
  tmp="$(mktemp -d)"
  unzip -q -o "$APK" "lib/$ABI/libapp.so" -d "$tmp"
  if ! grep -a -q -F "$STAMP" "$tmp/lib/$ABI/libapp.so"; then
    rm -rf "$tmp"
    echo "✘ $APK does not contain the Dart just compiled (no stamp '$STAMP')" >&2
    echo "  (or kBuildRef is tree-shaken out of release builds; see the header)" >&2
    exit 1
  fi
  rm -rf "$tmp"
  echo "✔ $APK carries this build's Dart ($STAMP)"
fi

case "$(uname -s)" in Darwin) DEF_SDK="$HOME/Library/Android/sdk" ;; *) DEF_SDK="$HOME/Android/Sdk" ;; esac
ADB="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$DEF_SDK}}/platform-tools/adb"
status=0
for s in ${INSTALL[@]+"${INSTALL[@]}"}; do
  out="$("$ADB" -s "$s" install -r "$APK" 2>&1 | tail -1)"
  echo "  $s: $out"
  [[ "$out" == Success* ]] || status=1
done
exit $status
