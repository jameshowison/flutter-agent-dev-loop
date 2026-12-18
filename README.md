# flutter-agent-dev-loop

A [Claude Code](https://docs.claude.com/en/docs/claude-code) skill that
teaches a coding agent how to run, see, verify and test a Flutter app without
fooling itself. It was distilled from a multi-platform Flutter app built
almost entirely through coding agents.

It covers:

- `flutter run` as a long-lived dev server fed by a fifo (hot reload from any
  shell, and only your own process gets killed);
- a build stamp that proves which build is actually live;
- Marionette (LeanCode) for reading and driving the UI, as a shim over the
  upstream skill that ships inside the pinned package;
- the four verification layers: app UI, system UI, app belief, ground truth;
- desktop (macOS/Linux/Windows), iOS Simulator, Android emulator, web, and
  physical-device install traps;
- test patterns: widget tests at device size, golden digests, guard tests,
  drift tests;
- repo hygiene: format-clean from day one, platform façades, changing the
  environment when instructions fail, and docs posture;
- optional parallel-session hooks, and a short guide to timing.

## Layout

```
skills/flutter-agent-dev-loop/
  SKILL.md                      the skill (loaded when it triggers)
  references/*.md               detail, loaded on demand
  templates/scripts/*.sh        scripts a project copies into scripts/
  templates/hooks/              optional Claude Code SessionStart/SessionEnd hooks
  templates/lib/debug/*.dart    debug-only Marionette extensions, build stamp, device-size viewport
  templates/test/*.dart         no-network and golden-digest test templates
  templates/CLAUDE.md.snippet   project facts block to fill in
```

## Install

Either per project:

```bash
mkdir -p <project>/.claude/skills
cp -R skills/flutter-agent-dev-loop <project>/.claude/skills/
# or keep it in sync with this repo:
ln -s "$PWD/skills/flutter-agent-dev-loop" <project>/.claude/skills/flutter-agent-dev-loop
```

or for all your projects:

```bash
mkdir -p ~/.claude/skills
ln -s "$PWD/skills/flutter-agent-dev-loop" ~/.claude/skills/flutter-agent-dev-loop
```

A copy is pinned and travels with the project's repo (good for teammates and
cloud agents). A symlink tracks this repo.

## Adopt it in a project

Ask the agent to "set up the flutter agent dev loop in this project", or
follow `skills/flutter-agent-dev-loop/references/project-setup.md`:

1. Copy `templates/scripts/*.sh` to `scripts/`, and `templates/lib/debug/*.dart`
   to `lib/debug/`.
2. Gitignore `lib/build_info.dart` and `flutter_run*.log`, then run
   `bash scripts/gen_build_info.sh`.
3. Add `marionette_flutter`, activate the matching `marionette_mcp`, and wire
   up `main.dart`.
4. `dart format .`, and commit that on its own.
5. Name your simulators and AVDs `dev-*`.
6. Fill in `templates/CLAUDE.md.snippet` and paste it into `CLAUDE.md`.
7. Optional: install the hooks in `templates/hooks/`.

## What to customise

- **`CLAUDE.md.snippet`:** device table, bundle id, flavors, where the stamp
  is shown, fixtures, traps. This is the project-specific part. The skill
  stays generic.
- **Scripts:** defaults such as the default device, SDK paths and the EXTRA
  section of `test_all.sh`. They're templates: edit them in the project.
- **Debug extensions:** wire `openFiles` to your import handler and fill in
  `seedState` fixtures. Add extensions that return your app's state.
- **Guard tests:** keep `no_network_test.dart` only if the app promises to
  stay offline.

## Requirements

- macOS host for iOS work (Xcode, `xcrun simctl`, `devicectl`). Linux hosts
  work for desktop, Android and web. The scripts handle the differences
  between hosts noted in the references.
- Flutter on PATH. Android SDK at the default location or `ANDROID_HOME`.
- `python3` (small JSON and XML helpers), `lsof` (macOS) or `/proc` (Linux).

## Status

The scripts pass `bash -n`. They're adapted from scripts used daily in the
source project but generalised (per-device fifos, desktop and web targets,
Linux host support), and the generalised versions haven't yet run end to end
in a fresh project. Expect small fixes on first use, and send them back here.

The Marionette notes were checked against the 0.7.0 package and the 1.0.0
changelog. Always read the skill bundled in the version you pin.

## License

MIT
