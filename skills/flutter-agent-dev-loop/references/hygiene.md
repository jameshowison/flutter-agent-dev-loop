# Hygiene: keeping an agent-built codebase healthy

There's often no PR review and no reviewer, so the habits below do that job.

## Smell check after every commit

A 30-second scan, not a review. Agents should run it after each commit and
flag failures:

1. **No `dart:io` in shared code.** File system and platform APIs belong in a
   `*_io.dart` file behind a façade.
2. **No `kIsWeb`, `Platform.isX` or `defaultTargetPlatform` branching inside
   shared widgets or services.** Put the difference behind a façade, or in
   `lib/ui/adaptive/`.
3. **UI differences between platforms live only in `lib/ui/adaptive/`.**
   Screens call its wrappers (`showAppActionSheet`, `appSelectionHaptic`,
   `isCupertino(context)`) or Flutter's `.adaptive` constructors
   (`Switch.adaptive`, `CircularProgressIndicator.adaptive`). The module reads
   the platform from `Theme.of(context).platform`, never `dart:io`, so tests
   can render either platform.
4. **New plugin dependencies declare every target platform you ship** on
   pub.dev (iOS, Android, macOS, Linux, Windows, web, as applicable). Check
   before adding, not after a desktop build fails.
5. **No hard-coded pixel widths that assume one screen.** Use LayoutBuilder
   breakpoints and flexible layouts. Test at the smallest size.
6. **Format-clean and analyzer-clean.** `test_all.sh` checks both.
7. **No content that can't be distributed** (if you have guard tests, they
   pass).

Suggested phrasing when something fails: *"Smell: `<file>:<line>` does
`<thing>`. Suggest moving it behind a façade (see `<example>.dart` /
`<example>_io.dart`)."*

## Platform façades (conditional imports)

```dart
// lib/services/storage.dart: the only file the rest of the app imports
export 'storage_stub.dart'
    if (dart.library.io) 'storage_io.dart'
    if (dart.library.js_interop) 'storage_web.dart';
```

Each implementation exposes the same API (top-level functions or a class with
the same name). Start a façade the first time platform code appears, even if
you ship only one platform today. The façade is the seam where a future port
adds a sibling file. Porting then means adding a file, not unpicking calls
spread across widgets.

For plugin-backed features, a small interface plus per-platform
implementations chosen in one place (a provider or a factory) works the same
way, and makes tests trivial (inject a fake).

## dart format from the first commit

A repo that isn't format-clean is a trap. An agent runs `dart format` on the
one file it touched, and a 3-line change becomes 180 lines of whitespace
churn. In one project, a 304-line change became 582. The review signal
drowns, and blame is ruined.

So: format the whole tree in the first commit, enforce it in `test_all.sh`,
and let agents format freely. If you inherit a repo that isn't clean, do one
whole-tree format commit when nothing else is in flight. Add it to
`.git-blame-ignore-revs`.

Until then, the tell for an accidental reformat is
`git diff --shortstat` vs `git diff -w --shortstat`. If they diverge a lot, a
formatter has been through. Undo with `git checkout HEAD -- <file>` and
re-apply the real change by hand.

## When instructions fail, change the environment

Written instructions are weak against a strong default. If agents keep doing
the wrong thing despite CLAUDE.md, make the wrong thing hard or impossible:

- **Disable the tool.** A device-orchestrator plugin kept being chosen to
  launch the app, starting its own `flutter run` that knew nothing of the fifo
  or the build stamp. A line in CLAUDE.md didn't stop it. Disabling the plugin
  in `.claude/settings.json` did.
- **Make the script refuse.** `dev_run.sh` refuses to start a second run on a
  held device. A release script refuses to build without required assets.
- **Add a hook.** A SessionStart hook warns about a second session in the same
  checkout. A SessionEnd hook cleans up emulators.
- **Add a test.** A guard test fails on a forbidden import, an unlisted asset,
  or a network client.
- **Rename to remove ambiguity.** `dev-*` device names. One canonical script
  per task.

Ask: "what would make the mistake fail loudly within seconds?"

## Docs posture

What worked after a lot of trial:

| Doc | Holds | Lifecycle |
|---|---|---|
| Design doc (`DESIGN.md` or `docs/`) | What the app is and why: users, screens, data model, decisions with reasons | Updated when the design changes |
| `PLAN.md` | **Open work only**, in rough priority order | Items are deleted as they land (the commit message records them) |
| Commit messages | Decisions: what changed in behaviour, what was measured, what was rejected and why | Permanent; the real history |
| `CLAUDE.md` | Environment facts and traps: device names, scripts, what went wrong and how to avoid it | Pruned when facts go stale; one line per trap, with a date |
| An explore or history doc (optional) | Forks taken and abandoned, with reasons | Append-only |

- Phase documents written up front ("Phase 1 ... Phase 4") went stale within a
  week. The specification came out of the work. Write it down as it settles.
- Commit messages in plain sentences about behaviour ("Ask where the tune
  starts, instead of guessing") with bodies giving evidence. They're the most
  reliable record of intent.
- CLAUDE.md grows. Most of it should be about the *environment*, not the app.
  Prune it. A trap fixed by a script becomes one line pointing at the script.
- **Domain rules the agent would "tidy up" go in writing, as rules.** For
  example, a data format with meaningful suffixes, a lookup table kept in JSON
  so a non-programmer can edit it, or an order that must be preserved. Agents
  left to their defaults normalise things.

## Measure, don't argue

Most large decisions in the source project were settled by short experiments:
benchmarks of candidate libraries, a one-day spike replacing a rendering
approach, grepping a dependency's source for a structural flaw. A confident
fix that makes a symptom vanish without explaining it often hides the real
problem. Smoothing over bad data, a heuristic guess, or a threshold
"required" one month and retired the next are typical. When a fix doesn't
explain the cause, keep looking, or turn the symptom into a visible warning
rather than hiding it.

## Dependencies

- Pin git dependencies to tags. If you use a local `pubspec_overrides.yaml` to
  develop a sibling package, gitignore it. **Never commit `pubspec.lock` while
  an override is active**, because a fresh clone would look for your local
  path. Park the override (rename to `.off`), `flutter pub get`, then commit.
- Dev-only entry points (harnesses, demo screens) go in `dev/` and run with
  `flutter run -t dev/x.dart`, not in `lib/`. Debug-only code the real app
  uses behind `kDebugMode` stays in `lib/debug/`.
