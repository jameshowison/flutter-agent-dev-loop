# Parallel agent sessions on one machine

Optional. Use this when two or more agent sessions may run at once: several
terminals, or background agents.

## The rules

1. **One worktree per session.** Two sessions editing one checkout mix their
   diffs, and a `git add -A` commits the other's half-done work. Use
   `claude --worktree`, or `git worktree add ../<repo>-<topic> -b <topic>`.
   A new worktree lacks every gitignored file. Run
   `bash scripts/gen_build_info.sh` and any fetch scripts before building.
   Check which commit it started from (`git log --oneline -1`), because some
   tools branch from `origin/main`, not your HEAD.
2. **One device per session.** Simulators, emulators and devices are shared by
   the whole machine. `dev_run.sh` gives each device its own fifo and log by
   default, so session A on `dev-iphone-se` and session B on `dev-ipad` (or
   `macos`) don't collide. It refuses to start on a device another run holds,
   unless `--takeover`.
3. **Kill only your own processes.** No `pkill` of flutter, dart or sleep. A
   script that genuinely needs exclusive access (an iOS release build,
   something that syncs data onto a device) must say so in its header. Run it
   only when no other session is using that resource.
4. **Marionette connects per VM service URI**, so two sessions can each drive
   their own app.
5. **Logs are per device** (`flutter_run_<device>.log`). With the same device
   name in two worktrees, they're also per worktree, since the path is
   relative to the repo.

## The hooks (Claude Code)

Two hooks make the rules mostly automatic. Copy them:

```bash
mkdir -p .claude/hooks
cp $SKILL/templates/hooks/*.sh .claude/hooks/ && chmod +x .claude/hooks/*.sh
```

Merge `templates/hooks/settings.hooks.json` into `.claude/settings.json`.

**SessionStart → `parallel_session_check.sh`.** On startup, it looks for
another `claude` process whose working directory is this same checkout (not a
worktree of it). If it finds one, it injects context telling the agent to stop
before its first edit and offer a worktree. It also shows the user a warning.
It always exits 0, so it never blocks a start.

**SessionEnd → `session_end_cleanup.sh`.** On `/clear`, exit or logout, it
reads the session id from the hook input. If that session has a claim file, it
runs `scripts/dev_stop.sh --session <id>`, detached: session end allows hooks
very little time, and `simctl shutdown` takes seconds. That stops the
session's `flutter run`s and pipe holders, and shuts down simulators and
emulators *its launches booted*. A device is left running if it was already
running before the session's first launch, if another live session claims it,
or if another `flutter run` is on it. Log: `/tmp/flutter_dev_claims/stop.log`.

Why bother: an idle emulator still uses a core or two of CPU. Several left
over from earlier sessions once made the host crawl.

## How claims work

`dev_run.sh` and `emu_boot.sh` append a line to
`$DEV_CLAIMS_DIR/<session id>.tsv` (default `/tmp/flutter_dev_claims`):

```
fifo    device    booted-by-us(0/1)    agent-pid
```

- The session id comes from `$DEV_SESSION_ID`, or else
  `$CLAUDE_CODE_SESSION_ID`. Check that your Claude Code version exports it to
  tool shells: `echo $CLAUDE_CODE_SESSION_ID`. If not, set `DEV_SESSION_ID`
  yourself or skip claims. Without a session id nothing is recorded, and
  `dev_stop.sh --fifo` still works.
- A fifo moves between sessions on relaunch. The "booted" flag is inherited,
  so whichever session holds a device last shuts it down.
- A claim whose agent process has died (a crash, so no hook ran) doesn't count
  as live.
- `bash scripts/dev_stop.sh --list` shows all claims.

Devices started by hand (`emulator -avd ... &`, booting from Xcode) aren't
claimed and are never shut down by these scripts. That's deliberate, but it
means hand-started emulators leak. Boot through the scripts.
