#!/usr/bin/env bash
# Claude Code SessionStart hook: warn when another Claude Code session is
# already working in this same checkout (not a worktree of it). Two sessions
# editing one checkout mix their diffs, and a `git add -A` commits the other's
# half-done work. Prints hook JSON; always exits 0 so it never blocks a start.
# Install: see references/parallel-sessions.md.

dir=$(pwd -P)

# Inside a linked worktree the session is already isolated.
[[ "$(git rev-parse --git-dir 2>/dev/null)" != "$(git rev-parse --git-common-dir 2>/dev/null)" ]] && exit 0

proc_cwd() {   # cwd of pid $1, macOS or Linux
  if [[ -e /proc/$1/cwd ]]; then readlink "/proc/$1/cwd"
  else lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p'; fi
}

# This session's own claude process: walk up from the hook.
me=$$
while [[ -n "$me" && "$me" != 1 ]]; do
  [[ "$(basename "$(ps -o comm= -p "$me" 2>/dev/null)")" == claude ]] && break
  me=$(ps -o ppid= -p "$me" 2>/dev/null | tr -d ' ')
done

others=()
for pid in $(ps -Ao pid=,comm= | awk '{n=$2; sub(/.*\//,"",n)} n=="claude" {print $1}'); do
  [[ "$pid" == "$me" ]] && continue
  [[ "$(proc_cwd "$pid")" == "$dir" ]] && others+=("$pid")
done
[[ ${#others[@]} -eq 0 ]] && exit 0

dirty=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')
msg="Another Claude Code session (pid ${others[*]}) is already working in this checkout ($dir); $dirty uncommitted path(s) here may be its work in progress."
ctx="$msg Before editing ANY file, tell the user and recommend moving this session into a git worktree; wait for their answer. Read-only work is fine meanwhile. If you do stay here, never commit, stash, checkout or reset files you did not change yourself, and stage only your own paths explicitly (no git add -A / commit -a). To run the app, use a different device than the other session (dev_run.sh gives each device its own fifo and log)."

python3 -I -c 'import json,sys; print(json.dumps({"systemMessage": "Warning: "+sys.argv[1]+" Consider a worktree.", "hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": sys.argv[2]}}))' "$msg" "$ctx"
exit 0
