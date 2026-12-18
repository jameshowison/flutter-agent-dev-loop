# The dev server: flutter run behind a fifo

## Why a fifo

`flutter run` is interactive. It takes `r` (hot reload), `R` (hot restart) and
`q` (quit) on stdin. An agent's Bash tool starts a fresh shell for every call.
So:

- Run it in the foreground and the call blocks until it times out.
- Run it in the background with no stdin and you can't send it keys.
- Kill and relaunch on every edit and each change costs a cold build (30 s to
  several minutes) and loses app state.

The fix is to make `flutter run` a long-lived server that reads its stdin from
a named pipe (fifo), and to keep that pipe open with a detached writer.

## By hand (to see the parts)

```bash
FIFO=/tmp/flutter_ctl_myapp_macos; LOG=flutter_run_macos.log
rm -f $FIFO && mkfifo $FIFO
nohup bash -c "flutter run -d macos < $FIFO > $LOG 2>&1" >/dev/null 2>&1 &
nohup sleep 86400 > $FIFO 2>/dev/null &      # holds the write end open
```

Then:

```bash
echo r > $FIFO                               # hot reload
echo R > $FIFO                               # hot restart
tail -n 30 $LOG | grep -v '════'             # read output
```

**The detached pipe holder is the non-obvious part.** A fifo reader sees EOF
when the last writer closes. Without the `sleep`, the first `echo r` delivers
`r`, closes, and `flutter run` sees end-of-input. `exec 3>$FIFO` keeps it open
only as long as *that shell*, and the tool call's shell exits when the call
returns. `nohup sleep 86400 > $FIFO &` is a writer that outlives the shell.

`scripts/dev_run.sh` does all of this, plus:
- a per-device fifo and log by default (`/tmp/flutter_ctl_<project>_<device>`,
  `flutter_run_<device>.log`), so two targets never collide;
- it kills only the run and pipe holder attached to *its* fifo, matched by the
  fifo's inode, not by command line;
- it refuses if another `flutter run` already holds the device, unless
  `--takeover`;
- it boots the simulator or emulator by name if needed;
- it regenerates the build stamp and prints it;
- it records the launch against the agent session, for cleanup at session end.

## Reading the log

- `Flutter run key commands.` or `A Dart VM Service on ... is available at:
  http://127.0.0.1:PORT/TOKEN=/` means it's up. Marionette connects to the
  `ws://127.0.0.1:PORT/TOKEN=/ws` form of that URI.
- `Reloaded N of M libraries in X ms` after `r`. `Restarted application in X ms`
  after `R`.
- Compile errors appear in the log, not in the app. Check the log after every
  reload, not just the screen.
- Strip the box-drawing noise: `grep -v '════'`, or use whatever banner
  characters your Flutter version prints.

Wait for readiness with a loop rather than a long `sleep`:

```bash
for i in $(seq 1 120); do grep -q "VM Service" "$LOG" && break; sleep 2; done
```

The first build for a new simulator or a fresh clone is a cold native build.
That's 2 to 3 minutes for iOS and longer for Android Gradle. Later launches
are incremental.

## Reload, restart or relaunch

| Change | Needs |
|---|---|
| Widget code, most Dart logic | `r` (keeps state) |
| Initializers, static fields, `initState` logic, enum changes, generic type changes | `R` |
| Asset edited that Dart reads through `rootBundle` | `R` was enough in one measured case; verify |
| New asset file, `pubspec.yaml`, `main()` | relaunch (`dev_run.sh`) |
| Native code (Swift/Kotlin/C++), Podfile, Gradle, Info.plist, entitlements, plugins added or removed | relaunch |
| Asset read by *native* code (e.g. a plugin opening a file by path) | relaunch; hot restart doesn't reinstall the native bundle |
| `--dart-define` change | relaunch |

## The build stamp: proving the build is live

**Problem:** a long-lived `flutter run` can stop noticing file changes. In one
case it was inherited from an earlier session and its watcher had died. Every
"verification" after that tested old code. It cost ~40 minutes and produced
two false bug reports before anyone suspected the build.

**Mechanism:**
1. `scripts/gen_build_info.sh` writes `lib/build_info.dart` with
   `kBuildRef = '<short hash>[*] <HH:MM:SS>'`. The `*` marks a dirty tree. It
   prints the value.
2. A `BuildStamp` widget shows `kBuildRef` as plain `Text` in debug builds.
3. After each reload, read it back from the widget tree (Marionette
   `get_interactive_elements`, or `tap`/find by key `build_stamp`).

**Rules:**
- Re-stamp before *every* reload or restart. The stamp only moves when you
  regenerate it.
- Stamp on screen ≠ stamp just printed → stale build. Only a cold relaunch
  reliably fixes it.
- `Reloaded 0 libraries` *right after stamping* proves the watcher is dead,
  because `build_info.dart` just changed. Relaunch.
- A sub-second `Restarted application` after an edit you can't see on screen
  means suspect the build before the code.
- When a change "has no effect", check the build first.

The stamp is debug-only. On release builds, confirm by the feature itself, and
on Android by `android_build.sh`'s check that the stamp is inside `libapp.so`.

Don't run `gen_build_info.sh` before release builds. It changes a Dart file
on every run and forces a full AOT recompile.

## Stopping

```bash
echo q > $FIFO                              # graceful; also quits a desktop app
bash scripts/dev_stop.sh --fifo $FIFO       # q, then kill what's left on that fifo
bash scripts/dev_stop.sh                    # everything this session launched
```

Never `pkill -f flutter_tools.snapshot`, `pkill -f "sleep 86400"` or
`killall dart`. Each kills every session's server and pipe holder. Some
scripts genuinely need the device to themselves (an iOS release build
contends with a simulator dev server for `build/ios/`). Those should say so
and stop only what they must.

## Other things that look like "flutter is broken"

- **Two `flutter run`s on one device** fight over the install and the VM
  service. `dev_run.sh` refuses this.
- **`flutter -d` name matching** takes an exact name or a unique *prefix*, not
  a substring. `-d dev-ip` is ambiguous if you have `dev-iphone` and
  `dev-ipad`, and `-d ipad` matches neither.
- **Worktrees** lack every gitignored file: `lib/build_info.dart`, local
  overrides (`pubspec_overrides.yaml`), downloaded models, fonts and other
  large assets. Run `gen_build_info.sh` and any fetch scripts in a new worktree
  before building. Some tools create worktrees from `origin/main`, not your
  current HEAD. Check `git log --oneline -1` before working.
- **A stale `.dart_tool/`** after switching Flutter versions or branches with
  different dependencies: `flutter pub get`, and if that fails,
  `flutter clean`. Cleaning costs a cold build, so it's the last resort, not
  the first.
- **iOS builds strip extended attributes from the whole project tree** before
  each build. In a big tree (large `build/`, leftover worktrees under the
  repo) that pass can take tens of seconds. Remove merged worktrees that live
  inside the repo.

## Linux host notes

- No iOS. Desktop target is `linux`. It needs `clang cmake ninja-build
  pkg-config libgtk-3-dev`.
- The Android SDK defaults to `~/Android/Sdk`. The emulator needs KVM
  (`/dev/kvm` access).
- `stat -c`, `md5sum`, `setsid` and `xdg-open` replace the macOS `stat -f`,
  `md5 -q`, the perl setsid wrapper and `open`. The templates handle the first
  three.
- `/proc/<pid>/fd` is used instead of `lsof` for matching fifo owners.
