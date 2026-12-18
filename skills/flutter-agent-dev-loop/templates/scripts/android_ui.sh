# Drive Android UI by label -- native screens (pickers, permission dialogs,
# crop screens, system settings) AND Flutter's semantics nodes -- via
# uiautomator and `adb shell input`. Source it, then call the functions.
#
#   SERIAL=$(bash scripts/emu_boot.sh dev-android | tail -1)
#   source scripts/android_ui.sh
#   ui_dump                       # label<TAB>cx cy, one line per labelled node
#   ui_wait "Allow|While using the app" 20
#   ui_tap  "Allow"
#   ui_swipe 540 1800 540 600 300 # x1 y1 x2 y2 ms
#   ui_text "hello world"
#
# Coordinates are physical pixels. Flutter widgets appear only if they expose
# semantics (a label, Semantics(label:), or a button's text).
# Labels are regexes matched against the whole label (anchored).

_ui_sdk() {
  case "$(uname -s)" in Darwin) echo "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}" ;;
    *) echo "${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}" ;; esac
}
uadb() { "$(_ui_sdk)/platform-tools/adb" -s "${SERIAL:?set SERIAL first}" "$@"; }

ui_dump() {
  uadb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  uadb shell cat /sdcard/ui.xml | python3 -I -c '
import sys, re, html
for m in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    n = m.group(0)
    g = lambda k: (re.search(k + r"=\"([^\"]*)\"", n) or [None, ""])[1]
    lab = html.unescape(g(" text") or g("content-desc")).replace("\n", " / ")
    b = list(map(int, re.findall(r"\d+", g("bounds"))))
    if lab and len(b) == 4 and b[2] > b[0]:
        print(f"{lab}\t{(b[0]+b[2])//2} {(b[1]+b[3])//2}")
'
}

# ui_tap LABEL_REGEX: tap the first node whose label matches; fail if none.
ui_tap() {
  local xy; xy=$(ui_dump | grep -E -m1 "^($1)	" | cut -f2)
  [[ -n "$xy" ]] || { echo "ui_tap: no node labelled '$1'" >&2; return 1; }
  # shellcheck disable=SC2086
  uadb shell input tap $xy
}

# ui_wait LABEL_REGEX [timeout_s]: wait until a label appears.
ui_wait() {
  local t=${2:-30} s; s=$(date +%s)
  until ui_dump | grep -qE "^($1)	"; do
    [[ $(( $(date +%s) - s )) -ge $t ]] && { echo "ui_wait: timeout waiting for '$1'" >&2; return 1; }
    sleep 2
  done
}

ui_swipe() { uadb shell input swipe "$1" "$2" "$3" "$4" "${5:-300}"; }
ui_text()  { uadb shell input text "$(printf '%s' "$1" | sed 's/ /%s/g')"; }
ui_back()  { uadb shell input keyevent KEYCODE_BACK; }
ui_shot()  { uadb exec-out screencap -p > "${1:-/tmp/android_shot.png}"; }
