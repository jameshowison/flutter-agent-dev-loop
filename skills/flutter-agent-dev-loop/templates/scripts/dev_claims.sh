# Sourced by dev_run.sh, emu_boot.sh and dev_stop.sh. Two jobs:
#
#  1. fifo_pids: find the `flutter run` reading a given fifo and the `sleep`
#     holding its write end, so a script kills ONLY its own dev server.
#  2. Claims: record which agent session launched which dev server and booted
#     which simulator/emulator, so a SessionEnd hook can stop exactly those
#     (see references/parallel-sessions.md). Optional: with no session id,
#     nothing is recorded and everything else still works.
#
# Claim file: $DEV_CLAIMS_DIR/<session id>.tsv, one line per fifo:
#   fifo <TAB> device <TAB> booted (1 = one of our launches booted it) <TAB> agent pid
#
# Session id: $DEV_SESSION_ID, else $CLAUDE_CODE_SESSION_ID (set by Claude Code
# in the shells it spawns; check yours with `env | grep -i session`).
#
# Works on macOS and Linux hosts.

DEV_CLAIMS_DIR="${DEV_CLAIMS_DIR:-/tmp/flutter_dev_claims}"
DEV_SESSION_ID="${DEV_SESSION_ID:-${CLAUDE_CODE_SESSION_ID:-}}"
# What the pipe holder runs. Distinctive, so it is easy to tell apart from any
# other sleep, but we still match by fifo inode, never by command line alone.
PIPE_HOLDER_SECS="${PIPE_HOLDER_SECS:-86400}"

# Inode of a file, BSD or GNU stat.
_inode() { stat -f '%i' "$1" 2>/dev/null || stat -L -c '%i' "$1" 2>/dev/null; }

# Does process $1 have fd 0 or 1 open on inode $2?
_pid_on_inode() {
  local pid=$1 inode=$2 fd
  if [[ -d /proc/$pid/fd ]]; then
    for fd in 0 1; do
      [[ "$(stat -L -c '%i' "/proc/$pid/fd/$fd" 2>/dev/null)" == "$inode" ]] && return 0
    done
    return 1
  fi
  # macOS: lsof prints the inode in the NODE column (second to last).
  lsof -p "$pid" -a -d 0,1 2>/dev/null | awk -v n="$inode" '$(NF-1)==n {f=1} END {exit !f}'
}

# PIDs of the flutter run reading fifo $1 and the pipe holder writing it.
fifo_pids() {
  local fifo=$1 inode pid
  [[ -p "$fifo" ]] || return 0
  inode=$(_inode "$fifo")
  for pid in $(pgrep -f 'flutter_tools.snapshot run') $(pgrep -fx "sleep $PIPE_HOLDER_SECS"); do
    _pid_on_inode "$pid" "$inode" && echo "$pid"
  done
}

# Stop the run on fifo $1 politely, then firmly. `q` makes flutter run quit
# the app too (a desktop app can outlive a killed flutter run); the write is
# backgrounded because it blocks if nothing is reading.
stop_fifo() {
  local fifo=$1 pids i p
  pids=$(fifo_pids "$fifo")
  [[ -n "$pids" ]] || return 0
  ( echo q > "$fifo" ) 2>/dev/null &
  for i in 1 2 3 4 5; do
    sleep 1
    pids=$(fifo_pids "$fifo")
    for p in $pids; do ps -o comm= -p "$p" | grep -q sleep || continue 2; done
    break
  done
  pids=$(fifo_pids "$fifo")
  [[ -n "$pids" ]] && kill $pids 2>/dev/null
  return 0
}

# PIDs of any flutter run on device $1 (by -d argument).
device_run_pids() {
  pgrep -f "flutter_tools.snapshot run .*-d $1( |\$)"
}

# The agent process this shell runs under (walk up to a process named
# `claude`), so a claim can tell a live session from a crashed one.
agent_pid() {
  local p=$$ name
  while [[ -n "$p" && "$p" != 1 && "$p" != 0 ]]; do
    name=$(ps -o comm= -p "$p" 2>/dev/null)
    [[ "${name##*/}" == "${AGENT_PROCESS_NAME:-claude}" ]] && { echo "$p"; return 0; }
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
  done
  return 1
}

# claim_record FIFO DEVICE BOOTED_HERE
# This session now owns FIFO on DEVICE. The fifo changes hands, so it is
# dropped from every other session's claim; "booted" is inherited from any
# earlier claim on the device, so whichever session holds it last shuts it down.
claim_record() {
  local fifo=$1 device=$2 booted=$3 f tmp
  [[ -n "$DEV_SESSION_ID" ]] || return 0
  mkdir -p "$DEV_CLAIMS_DIR" || return 0
  for f in "$DEV_CLAIMS_DIR"/*.tsv; do
    [[ -f "$f" ]] || continue
    awk -F'\t' -v d="$device" '$2==d && $3==1 {x=1} END {exit !x}' "$f" && booted=1
    tmp=$(mktemp "$DEV_CLAIMS_DIR/.tmp.XXXXXX") || continue
    awk -F'\t' -v p="$fifo" '$1!=p' "$f" > "$tmp" && mv "$tmp" "$f"
    [[ -s "$f" ]] || rm -f "$f"
  done
  printf '%s\t%s\t%s\t%s\n' "$fifo" "$device" "$booted" "$(agent_pid || true)" \
    >> "$DEV_CLAIMS_DIR/$DEV_SESSION_ID.tsv"
}

# claim_device_elsewhere DEVICE SESSION: is DEVICE named by a live claim of
# another session? A claim whose agent process is gone doesn't count.
claim_device_elsewhere() {
  local device=$1 sid=$2 f pid
  for f in "$DEV_CLAIMS_DIR"/*.tsv; do
    [[ -f "$f" && "$f" != "$DEV_CLAIMS_DIR/$sid.tsv" ]] || continue
    for pid in $(awk -F'\t' -v d="$device" '$2==d {print ($4=="" ? "?" : $4)}' "$f"); do
      [[ "$pid" == "?" ]] && return 0
      kill -0 "$pid" 2>/dev/null && return 0
    done
  done
  return 1
}
