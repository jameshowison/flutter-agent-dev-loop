# Marionette: reading and driving the running app

[Marionette](https://github.com/leancodepl/marionette_mcp) (LeanCode) has two
parts that must be the **same version**:
- `marionette_flutter`, a pub dependency. `MarionetteBinding` runs in the app,
  in debug builds only.
- `marionette_mcp`, a globally activated Dart executable registered as an MCP
  server. It also ships a `marionette` CLI.

It connects to the app's VM service and offers tools to list interactive
elements, tap, enter text, scroll, swipe, take screenshots, hot reload and
restart, and call custom extensions registered by the app.

## Rule: read upstream for your pinned version, then apply overrides

The API moves quickly. From one version to the next, tools were added, output
was compacted, setup moved into a separate skill, and system-UI support
arrived. So **don't drive Marionette from memory, and don't vendor its docs**.
The package ships agent skills inside it. Read them from the version the
project pins:

```bash
# Where the pinned marionette_flutter lives (needs .dart_tool; run `flutter pub get` first):
PKG=$(python3 -I -c "import json;print([p['rootUri'] for p in json.load(open('.dart_tool/package_config.json'))['packages'] if p['name']=='marionette_flutter'][0].removeprefix('file://'))")
ls "$PKG/skills/"                       # which skills this version ships
cat "$PKG/skills/marionette-flutter-drive-app/SKILL.md"
```

(The `rootUri` may be relative to `.dart_tool/` for path dependencies. Resolve
it if so.)

Expect, depending on version:
- `marionette-flutter-drive-app`: how to drive the app. Read it before your
  first Marionette call in a session.
- `marionette-flutter-setup` (in recent versions): app-side setup. Read it
  when changing setup.
- `marionette-flutter-to-patrol` (in recent versions): turning a verified
  session into Patrol tests.

Then apply the project's overrides, kept in its `CLAUDE.md` or in a small
project skill. Where the overrides and upstream disagree, the overrides win.
They're about this repo's environment, not about Marionette.

**Don't install the upstream skills into `.claude/skills/`** (e.g. with
`dart run skills@ get`) alongside a project shim. Both would trigger and
disagree. If you want a project skill, make it a thin shim that runs the
command above and then lists overrides. Record the version it was checked
against.

## Overrides every project in this setup needs

**Connecting.** Never ask the user for the URI. Never start your own
`flutter run`.

```bash
grep "VM Service" flutter_run_<device>.log | tail -1
# http://127.0.0.1:PORT/TOKEN=/  ->  connect(uri: "ws://127.0.0.1:PORT/TOKEN=/ws")
```

The URI changes on every cold launch. Hot reload and restart keep it.
"Connection refused" usually means the app crashed or hasn't finished
launching. Read the log.

**Reload and restart.** Marionette's `hot_reload`/`hot_restart` and
`echo r|R > fifo` both work, but neither one's success message proves
anything. Stamp first and read the stamp back
(`references/dev-server.md`).

**Logs.** If the app doesn't configure Marionette's log collection, `get_logs`
returns setup instructions, not logs. Read `flutter_run_<device>.log` instead.
Where upstream says "confirm with get_logs", the evidence is a line in that
file. Use tagged lines (`[import] ...`, `[sync] ...`) so grep finds them.

**Prefer text to pixels.** `get_interactive_elements` gives labels, keys,
types and bounds cheaply. Use it for "is X on screen", for reading values, and
for the build stamp. Screenshots cost a lot of context. Take them to judge
appearance, and preferably in a subagent that reports back in words.

**Give things keys.** A `ValueKey('save_button')` or a
`Semantics(identifier: ...)` makes taps unambiguous. Matching by text breaks
when the same text appears twice (a title shown in a list and a header).
Adding keys to interactive widgets as you build them is cheap and pays off at
once.

**Sliders and drags.** In one version, a synthetic `tap` on a `Slider` moved
the thumb without firing `onChangeEnd`, so the app never saw the value. A
coordinate `swipe` is a real drag and did fire it. Check whether your version
still behaves this way before you rely on taps for sliders.

**Coordinates** are logical pixels in the app's coordinate space. Get them
from element bounds, not by measuring screenshots, which may be scaled,
rotated or captured in the device's native frame.

## Transient UI: start the screenshots before you act

Snackbars, count-ins, progress flashes and animations can finish before your
next tool call. Tool calls are seconds apart, so tap-then-screenshot samples a
random moment several seconds late, and it *looks* as if the feature never
fired.

```bash
bash scripts/burst_screenshots.sh dev-iphone-se 20 2   # armed; starts in 2 s
# ... send the Marionette tap now ...
bash scripts/burst_screenshots.sh --dedupe /tmp/shots_dev-iphone-se
```

Better options, in order:
1. Make it last longer. Add a debug-only setting that slows or holds the
   transient state, and check the visual there.
2. Test timing *logic* in a unit or widget test with fake time
   (`tester.pump(Duration(...))`, `fake_async`). Use captures for appearance
   only.
3. Don't use bursts to verify continuous behaviour (a 40-second playback
   never jumping backwards). That needs dozens of frames in context. Log the
   behaviour and assert on the log, or ask the user to watch.

## Custom extensions: make the app answer questions

Debug-only extensions in `lib/debug/`, registered in `main()` behind
`kDebugMode`, are the most effective tool in this whole setup. Each one turns
a slow, flaky or impossible UI path into a single call that returns data:

| Extension | Why |
|---|---|
| `resetUi` | Every check starts from a known screen, whatever the last one left open |
| `openFiles` / `importFile` | Skips native pickers and share sheets by feeding host paths into the same import handler |
| `seedState` | Named fixture states (empty, three users, mid-task) without tapping through setup |
| `describeLayout` | What the app thinks the screen is (size, orientation, insets, text scale) |
| `dumpState` (write your own) | App belief: the model or provider state as JSON, to compare with what's on screen |
| A pipeline runner (write your own) | Runs a headless pipeline on host files (import, process, save) and logs results, for testing logic without UI |

Patterns:
- Call the app's real services, not a parallel path. What you verify should be
  what a user gets.
- Return plain maps. Log one tagged line per item for anything long.
- To read native state, call an existing `MethodChannel` from the extension
  rather than adding a new native API.
- Never delete files the agent passes in. They're fixtures.

Templates: `templates/lib/debug/`. Check the registration API against your
version's upstream skill. The templates use the
`registerMarionetteExtension(name:, description:, callback:)` /
`MarionetteExtensionResult` form. Newer versions also let an extension declare
a typed input schema and appear as a first-class MCP tool.

## System UI (outside the Flutter tree)

Marionette's ordinary tools act inside the Flutter engine. Anything the OS
draws (document and photo pickers, permission alerts, share sheets, the
AirPlay route picker, notifications) isn't in `get_interactive_elements`, and
taps don't reach it. Screenshots *do* show it, which makes it easy to think
you can drive it.

Recent versions add a **native lane** (tools named `native_*`: connect, get
elements, tap, enter text, wait, screenshot, notifications). It uses
UIAutomator2 on Android (emulator or device) and WebDriverAgent on the **iOS
Simulator only, one at a time**. Check your version's upstream skill for
whether it exists, how to enable it, and its host requirements. Physical
iPhones still need XCUITest. See `references/verification.md` for the full set
of routes.

## Desktop and web

Marionette works over the VM service, so it should work on desktop debug
builds. A 0.7-era release fixed gestures for apps using the desktop windowing
API. Check upstream for current desktop and web notes before relying on it
there. On web the VM service comes through DWDS and differs. If Marionette
doesn't connect, fall back to widget tests plus a browser automation tool for
web-only checks.

## Version alignment and re-sync

1. The pin in `pubspec.yaml` must equal the global tool:
   `marionette_mcp --version`, or check `~/.pub-cache/bin`. A mismatch is
   reported on connect in recent versions.
2. To upgrade: bump `marionette_flutter`, run `flutter pub get`, then
   `dart pub global activate marionette_mcp <same>`, then reconnect the MCP
   server (`/mcp` in Claude Code, or restart). The running server is still the
   old binary until you do.
3. Diff the upstream skills between versions:
   `diff ~/.pub-cache/hosted/pub.dev/marionette_flutter-{OLD,NEW}/skills/marionette-flutter-drive-app/SKILL.md`
   and `ls` the new `skills/` for added skills.
4. Re-check each project override against what changed. Drop overrides
   upstream now covers. Update the "checked against" version.
5. Read the CHANGELOG's breaking changes. For example, deprecated
   configuration callbacks have been removed in a major release.
