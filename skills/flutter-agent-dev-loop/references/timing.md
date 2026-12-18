# Timing and performance

## Two rules

1. **Absolute numbers come from a physical device running an AOT build**
   (profile or release). Debug builds run JIT with asserts on and can be
   several times slower. Simulators run debug only.
2. **Simulator, emulator and desktop debug runs are still useful for relative
   questions**: where time goes, the order of stages, what contends with what,
   and before/after on the same build. Label their numbers as debug and don't
   quote them as what users will see.

## Methods

| Goal | Where | How |
|---|---|---|
| Stage breakdown (startup, opening a screen) | simulator/desktop | Tagged lines (`[launch] +123ms stage`) from a `Stopwatch`, read from the log |
| Real startup or operation time, before vs after | device, AOT | Marks in an in-memory list, written once to a file afterwards, then pulled (`devicectl device copy from` / `adb run-as`) |
| Time before `main()` | device, profile | `flutter run --profile --trace-startup`, then read `build/start_up_info.json` (iOS: costs a developer re-trust, since it uninstalls first) |
| Scripted, repeatable samples | device, profile | `integration_test` with `binding.reportData` / `traceAction`, run by `flutter drive --profile` |
| Spans in DevTools | profile | `dart:developer` `Timeline.startSync` / `finishSync` |
| Native or plugin cost | device | `os_signpost` + `xcrun xctrace` (iOS), Perfetto/systrace (Android) |
| Frame build/raster, jank | any (AOT for absolutes) | `SchedulerBinding.instance.addTimingsCallback`. Aggregate count, p50, p90, max and frames over budget; don't log every frame |

Instrumentation pattern: a static flag that is off by default (or a
`--dart-define`), one tagged line per stage. Don't write files at each mark;
I/O in the measured path changes what you measure. Strip it, or switch it off,
before committing.

On iOS simulators, `print` output reaches the unified log even without
`flutter run` attached:
`xcrun simctl spawn <sim> log stream --predicate 'eventMessage CONTAINS "[launch]"'`.
`simctl launch --console-pty` does *not* show Dart output.
`simctl launch` runs the last full install, not hot-reloaded code.

## Hygiene

- `Stopwatch` (monotonic), never `DateTime.now()` differences. A clock
  started in `main()` misses process and engine start.
- No debugger attached while timing. Stop `flutter run` and launch with
  `simctl launch`, `devicectl device process launch` or `am start`.
- Discard 1–2 warm-up runs. Then take **at least 5 samples** and report
  **median and p90**, not one run and not only the mean.
- The first run after an install can be much slower, for example while assets
  are copied out of the package. Measure cold and warm separately and say
  which is which.
- Same device, same build mode, same data state for before and after.
  Interleave variants (A B A B ...) if you can.
- Check you measured the build you think you did: the stamp in debug, the
  artifact time or `libapp.so` stamp in release.
- Device plugged in, unlocked, screen on, not in low-power mode.

## Reporting

A short table per variant: metric, median, p90, n, and the delta. Note the
device, OS version, build mode, commit (`git rev-parse --short HEAD`, with `*`
if dirty), and cold or warm. Say whether the delta is bigger than the
run-to-run spread. If it isn't, call the result inconclusive.
