# Setting up a project for the agent dev loop

Do this before the first feature. Each step exists because its absence once
cost hours.

## 1. Scripts

```bash
SKILL=<path to>/flutter-agent-dev-loop      # wherever the skill is installed
mkdir -p scripts lib/debug
cp $SKILL/templates/scripts/*.sh scripts/
chmod +x scripts/*.sh
```

| Script | Purpose | Needed |
|---|---|---|
| `dev_run.sh` | Start or restart the fifo-fed dev server on any target | always |
| `dev_claims.sh` | Sourced helper: own-process matching, session claims | always |
| `dev_stop.sh` | Stop your run, or a session's runs and booted devices | always |
| `gen_build_info.sh` | Write `lib/build_info.dart` (the stamp) | always |
| `test_all.sh` | Format check, analyze, every test suite, list failures | always |
| `burst_screenshots.sh` | Detached screenshot burst for transient UI | handy |
| `emu_boot.sh` | Boot an AVD by name, wait, mute, print serial, claim | Android |
| `android_ui.sh` | Tap/wait by label through uiautomator (native UI too) | Android |
| `android_build.sh` | APK build that proves it holds the current Dart | Android devices |
| `ios_device_install.sh` | Build plus over-the-top install with devicectl | iOS devices |

Edit freely. They are templates, not a dependency. Keep `bash -n` passing.

## 2. Gitignore and the stamp

```gitignore
lib/build_info.dart
flutter_run*.log
device_install.log
```

```bash
bash scripts/gen_build_info.sh      # a fresh clone or worktree won't compile without it
```

Copy `templates/lib/debug/build_stamp.dart` into `lib/debug/`. Put
`const BuildStamp()` somewhere visible on every top-level screen, such as an
AppBar subtitle. Mention in the README that a fresh clone must run
`gen_build_info.sh` first.

For Android release builds, `android_build.sh` checks that the stamp string is
inside `libapp.so`. That only works if `kBuildRef` survives tree-shaking in
release. Reference it from code that runs, for example
`debugPrint('build $kBuildRef')` early in `main()`, or use it as a cache key.

## 3. Marionette and debug extensions

```bash
flutter pub add marionette_flutter            # note the version it picks
dart pub global activate marionette_mcp <same version>
claude mcp add marionette -- marionette_mcp   # or edit .mcp.json / ~/.claude.json
```

Copy `templates/lib/debug/*.dart` into `lib/debug/`. Wire up `main.dart` as
shown at the top of `debug_extensions.dart`. `MarionetteBinding` must be the
*first* binding created, and only in `kDebugMode`. Pass `appNavigatorKey` to
`MaterialApp(navigatorKey: ...)`, and wrap the app in `DevViewport`.

Then follow `references/marionette.md` to read the upstream setup skill for
your version. Setup details change between versions (log collection, device
config, session reports), so take them from upstream, not from memory.

## 4. Format-clean from the first commit

```bash
dart format .
git add -A && git commit -m "Format the whole tree with dart format"
```

From then on, `test_all.sh` fails if anything is unformatted, so agents can
run the formatter freely and diffs stay small. A repo that is *not*
format-clean is a trap: one run of the formatter on one file rewrites hundreds
of unrelated lines.

Consider `analysis_options.yaml` with `flutter_lints` (or stricter), and a
`formatter: page_width:` setting if you want something other than 80. Decide
once, at the start.

## 5. Device names

Create or rename simulators, AVDs and viewports to `dev-*` names, so docs and
scripts never contain UDIDs. See `references/platforms.md`, "Naming devices".

## 6. CLAUDE.md

Fill in `templates/CLAUDE.md.snippet` and paste it in. CLAUDE.md is for
**environment facts and traps**: device names, bundle id, which scripts exist,
what went wrong and how to avoid it. Specs go in design docs. Open work goes
in PLAN.md.

If an agent tool keeps getting chosen against instructions (for example a
"device orchestrator" plugin that starts its own `flutter run`), disable it in
`.claude/settings.json` (`"enabledPlugins": {"<plugin>": false}`) rather than
adding another line of instructions. See `references/hygiene.md`.

## 7. Optional: parallel-session hooks

If more than one agent session will run on this machine, install the hooks
from `templates/hooks/`. See `references/parallel-sessions.md`.

## 8. Permissions (optional)

Pre-allow the read-only and test commands agents run constantly, so they don't
prompt. In `.claude/settings.json`:

```json
{ "permissions": { "allow": [
  "Bash(flutter analyze*)", "Bash(flutter test*)", "Bash(dart format*)",
  "Bash(bash scripts/gen_build_info.sh)", "Bash(bash scripts/test_all.sh*)"
] } }
```

## Adopting in an existing project

The same steps apply. The format-clean commit is the disruptive one. Do it on
its own, when no other branches are in flight. Record its hash in
`.git-blame-ignore-revs` so `git blame` skips it:

```bash
git rev-parse HEAD >> .git-blame-ignore-revs
git config blame.ignoreRevsFile .git-blame-ignore-revs
```
