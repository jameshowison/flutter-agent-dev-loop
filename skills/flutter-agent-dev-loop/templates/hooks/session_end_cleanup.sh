#!/usr/bin/env bash
# Claude Code SessionEnd hook (/clear, exit, logout): stop the dev servers this
# session launched with scripts/dev_run.sh and shut down the simulators and
# emulators it booted, via scripts/dev_stop.sh. Session end gives hooks very
# little time and `simctl shutdown` takes seconds, so the work runs detached
# in its own process session (it must outlive the claude process).
# Log: $DEV_CLAIMS_DIR/stop.log. Always exits 0.

claims=${DEV_CLAIMS_DIR:-/tmp/flutter_dev_claims}
sid=$(python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("session_id",""))' 2>/dev/null)
[[ -n "$sid" && -f "$claims/$sid.tsv" ]] || exit 0

stop="$(cd "$(dirname "$0")/../.." && pwd)/scripts/dev_stop.sh"
if command -v setsid >/dev/null; then DETACH=(setsid)
else DETACH=(perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV'); fi
nohup "${DETACH[@]}" bash "$stop" --session "$sid" >> "$claims/stop.log" 2>&1 < /dev/null &
exit 0
