---
name: flutter-agent-dev-loop
description: How a coding agent runs, sees, verifies and tests a Flutter app (iOS, Android, macOS, Linux, Windows, web) without fooling itself. Covers flutter run as a fifo-fed dev server, a build stamp that proves which build is live, Marionette for reading and driving the UI, the four verification layers, simulator, emulator and physical-device traps, test patterns, parallel sessions, and repo hygiene. Use it whenever you start, hot-reload or relaunch a Flutter app, check a UI change or bug fix in the running app, take screenshots, install on a phone or tablet, set up scripts or CLAUDE.md for a Flutter project, write Flutter tests, or measure performance. Also use it when a change "has no effect", hot reload output looks wrong, Marionette can't find something, or a simulator or emulator acts strangely, even if the user doesn't name this skill.
---

# Flutter agent dev loop

These are lessons from building a real multi-platform Flutter app almost
entirely through coding agents. Most of the cost was not in writing code. It
went into agents believing they had checked something when they hadn't: a
stale build, a simulator that misreported its state, a tap that never reached
native UI. This skill sets up the environment so those mistakes are hard to
make. Use it to check your own work.

The project's `CLAUDE.md` holds the facts for that project: device names,
bundle id, flavors, which scripts exist. Where it disagrees with this skill,
`CLAUDE.md` wins.

## First time in a project

If `scripts/dev_run.sh` and the CLAUDE.md block aren't there yet, set them up
before writing features. It takes about 15 minutes and repays itself on the
first stale build. See `references/project-setup.md`. In short:

1. Copy `templates/scripts/*.sh` into `scripts/` and `templates/lib/debug/`
   into `lib/debug/`. Fill in `templates/CLAUDE.md.snippet` and paste it into
   `CLAUDE.md`.
2. Gitignore `lib/build_info.dart` and `flutter_run*.log`, then run
   `bash scripts/gen_build_info.sh`.
3. Add `marionette_flutter` and register `MarionetteBinding` plus the debug
   extensions behind `kDebugMode` (`references/marionette.md`).
4. Run `dart format .` once and commit that on its own, so the repo is
   format-clean from then on (`references/hygiene.md`).
5. Name your simulators, emulators and desktop viewports `dev-*`
   (`references/platforms.md`).

## The core loop

```bash
bash scripts/dev_run.sh macos          # or dev-iphone-se, dev-android, chrome ...
# prints: pipe=/tmp/flutter_ctl_<proj>_<device>  log=flutter_run_<device>.log  stamp=1a2b3c4* 11:06:21
```

After every code edit:

```bash
bash scripts/gen_build_info.sh           # new stamp, e.g. "1a2b3c4* 11:07:02"
echo r > /tmp/flutter_ctl_<proj>_<device>   # r = hot reload, R = hot restart
tail -n 20 flutter_run_<device>.log | grep -v '════'
```

Then **read the stamp back from the running app** (Marionette
`get_interactive_elements`, looking for the stamp `Text`). If the stamp on
screen differs from the one you just printed, the build is stale. Relaunch with
`dev_run.sh`. Don't reason about the code until you have done that.

A cold relaunch (`dev_run.sh` again) is needed after changes to `main()`,
`pubspec.yaml`, native code or project files, new asset files, or assets that
native code reads. A hot restart (`R`) is enough for most Dart changes and for
assets Dart reads through `rootBundle`.

Details, by hand, and the reasons behind each step: `references/dev-server.md`.

## Rules, and why

- **Treat `flutter run` as a long-lived server, not a one-shot command.** Each
  Bash tool call is a fresh shell. So the server reads a fifo, and a detached
  `sleep` holds the fifo's write end open. `exec 3>` doesn't work, because it
  dies with the shell.
- **Kill only your own run.** `dev_run.sh` and `dev_stop.sh` find the processes
  attached to *your* fifo. Never `pkill -f flutter_tools`,
  `pkill -f "sleep 86400"` or `killall dart`: other sessions' servers die too.
  Never start a second `flutter run` on a device that already has one.
- **Don't trust reload output.** `Reloaded 0 libraries` straight after
  stamping proves the file watcher is dead, because `build_info.dart` just
  changed. So does a sub-second "Restarted" after an edit you can't see on
  screen. Relaunch cold.
- **Refer to devices by name, never by UDID or serial.** UDIDs differ per
  machine, and agents copy them into docs. `simctl` and `flutter -d` both take
  names (`flutter -d` matches an exact name or a prefix, not a substring).
- **Ask the app, not the device.** Simulators can desync. One showed
  Landscape ticked in its menu while the app went on laying out in portrait.
  Screenshots are always in the device's native frame, so their shape proves
  nothing. Read `MediaQuery`/constraints from the app (a debug extension or a
  log line). Rebooting the simulator clears a desync.
- **Prefer widget-tree text to screenshots.** A screenshot costs a lot of
  context and can mislead. Read labels and the stamp from
  `get_interactive_elements`. Take screenshots for how things look, ideally in
  a subagent.
- **For transient UI, start the screenshots before the action.** Tool calls
  are seconds apart, and a snackbar or count-in is over by the time you look.
  Start a detached burst (`templates/scripts/burst_screenshots.sh`), then tap.
  Better: make the transient state last longer in a debug build, and test the
  timing logic in a unit test.
- **If a tool can't see it, it isn't verified.** Marionette sees Flutter's
  widget tree. Native pickers, permission alerts and share sheets are outside
  it. Pick the tool for the layer (below), pre-set state so system UI never
  appears, or add a debug extension that bypasses it. Hand the user one tap
  only as a last resort, and say which layer is unverified.

## Seeing and driving the app: Marionette

Marionette (LeanCode, `marionette_flutter` plus the `marionette_mcp` server)
lets an agent list elements, tap, type, scroll, take screenshots, hot reload,
and call custom debug extensions in a debug build.

**Don't rely on what you remember of its API.** The package bundles its own
agent skills for the pinned version. Read them first, then this project's
overrides. The shim procedure, the overrides template and version-alignment
steps are in `references/marionette.md`.

Debug-only extensions in `lib/debug/` turn slow or impossible UI paths into
one call:
- `resetUi` closes every dialog, sheet and route, so each check starts from a
  known screen.
- `openFiles` / `importFile` feed host file paths into the same handler a
  native picker or "Open in" would. A simulator or desktop app reads the
  host's disk.
- `seedState` puts the app into a named fixture state (an empty library, three
  users, mid-lesson), so you don't tap through setup.
- `describeLayout` returns `MediaQuery` size, orientation, padding and text
  scale. Use it to answer "what does the app think the screen is".

Templates are in `templates/lib/debug/`.

## Verified means every relevant layer agrees

| Layer | What it is | Typical tool |
|---|---|---|
| App UI | Flutter widget tree | Marionette |
| System UI | Pickers, permission alerts, share sheets, OS dialogs | Pre-set state (`simctl privacy`, `adb shell pm grant`); Android `uiautomator`; the Marionette native lane if your version has it; XCUITest |
| App belief | What the Dart/native code thinks is true | Debug extension returning state; tagged log lines; trace file the app writes |
| Ground truth | What actually happened outside the app | The file on disk, the database row, the network capture, a receiver, the user's ears |

Report evidence from each layer the feature touches: an extension result, a
log line, a file, a screenshot. "Tests pass and it looked right" is only one
layer. See `references/verification.md` for the full loop and recipes.

## Which target for what

- **Desktop (macOS/Linux/Windows) is the fastest inner loop.** Builds are
  quick, there's no device boot, and Marionette works over the VM service.
  Size the viewport to the target device (`templates/lib/debug/dev_viewport.dart`
  and `--dart-define=DEV_VIEWPORT=375x667`), so phone layouts are tested at
  phone size.
- **iOS Simulator** is for iOS look and behaviour, safe areas, and plugins
  with iOS code. It runs debug builds only.
- **Android emulator.** Unlike iOS, an agent *can* drive native UI here with
  `uiautomator` and `adb shell input` (`templates/scripts/android_ui.sh`). So
  whole native flows (pickers, crop screens, camera) can be tested by an agent.
- **Web** is for checking web-specific behaviour (`flutter run -d chrome` or
  `-d web-server`). Keep platform code behind façades, so web stays a build
  target and isn't a separate port.
- **Physical devices** are for real performance, sensors, audio routes and
  store builds. They have their own install traps: on iOS, `flutter install`
  doesn't rebuild, and uninstalling drops developer trust. On Android, Gradle
  can package a stale `libapp.so`. See `references/platforms.md`.

## Tests

Run everything with `bash scripts/test_all.sh`, which runs all suites and lists
the failures at the end. Patterns worth having from day one are in
`references/testing.md`:
- widget tests at the target size (`tester.view.physicalSize`, with
  `addTearDown(tester.view.reset)`);
- provider overrides plus `SharedPreferences.setMockInitialValues`;
- a golden-digest snapshot test as a refactoring safety net;
- a no-network test, if the app promises to stay offline;
- an asset licence and provenance catalog test;
- drift tests that keep docs, prompts or briefing assets in step with the code
  that reads them.

## Hygiene

- The repo is `dart format`-clean from the first commit. Then a formatter can't
  turn a 3-line edit into 180 lines of churn.
- No `dart:io`, `Platform.is*` or `kIsWeb` in shared widgets or services.
  Platform code goes behind conditional-import façades (`foo.dart` exporting
  `foo_io.dart` / `foo_web.dart`). UI differences between platforms go in
  `lib/ui/adaptive/`.
- When agents keep ignoring an instruction, change the environment instead.
  Disable the plugin, add a hook, or make the wrong command fail.
- Docs posture: a design doc, a `PLAN.md` of open work pruned as items land,
  decisions recorded in commit messages, and `CLAUDE.md` for environment facts
  and traps.

See `references/hygiene.md`.

## Reference map

| Read this | When |
|---|---|
| `references/project-setup.md` | Setting up a new project or adopting the skill in an existing one |
| `references/dev-server.md` | Starting, reloading or stopping the app; anything odd about reloads |
| `references/marionette.md` | Before your first Marionette call in a session; after a version bump |
| `references/verification.md` | Verifying a feature end to end; native or system UI; "it works" claims |
| `references/platforms.md` | Choosing or naming targets; emulator setup; installing on physical devices |
| `references/parallel-sessions.md` | More than one agent session on one machine; SessionStart/SessionEnd hooks |
| `references/testing.md` | Writing tests; setting up `test_all.sh` and guard tests |
| `references/hygiene.md` | After each commit (smell check); repo structure decisions; docs |
| `references/timing.md` | Any timing, latency, startup or jank question |
