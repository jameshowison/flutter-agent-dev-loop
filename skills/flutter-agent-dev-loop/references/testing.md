# Automated tests

The live app is for confirming behaviour across layers. Tests are for keeping
it confirmed. Anything you verify by hand that can be expressed as a test
should become one: logic, layout at given sizes, state transitions, timing
with fake time.

## Contents
- test_all.sh
- Widget tests at the target size
- Providers and SharedPreferences
- Golden-digest snapshot tests
- Guard tests (no network, asset licences, repo content)
- Drift tests (docs and prompts that must match code)
- Platform-adaptive tests
- Integration tests
- What not to test in the live app

## test_all.sh

`flutter test` at the root runs only the root `test/` directory. Packages
under `packages/`, scripts' own tests and format checks run nowhere unless
something runs them. `scripts/test_all.sh` (template) runs the format check,
`flutter analyze`, the app's tests, every package's tests, and an EXTRA
section. It keeps going past failures and lists them at the end, so one run
shows everything that's broken. Run it before every commit. Agents should
report its final lines.

## Widget tests at the target size

The default test surface is 800×600 at DPR 3.0 (check your Flutter version).
That matches no phone. Set the size explicitly, and test the smallest target
you support:

```dart
testWidgets('home fits the smallest phone', (tester) async {
  tester.view.physicalSize = const Size(375 * 2, 667 * 2); // iPhone SE, logical 375x667
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(const MyApp());
  await tester.pumpAndSettle();

  expect(tester.takeException(), isNull);       // no RenderFlex overflow
  expect(find.text('Start'), findsOneWidget);
});
```

Logical size = physical size / DPR. Test both orientations if you support
them (swap width and height). A helper that runs a body at a list of named
sizes (`phoneSmall`, `phone`, `tablet`, `desktop`) keeps this cheap. For text
scaling, wrap the app in
`MediaQuery(data: ...copyWith(textScaler: TextScaler.linear(1.5)))`.

Overflow errors surface as exceptions in widget tests, which is the cheapest
way to catch "doesn't fit on the small phone".

## Providers and SharedPreferences

If the app reads `SharedPreferences` synchronously through a provider (opened
once in `main()` and passed in as an override), tests can do the same with
mock values:

```dart
Future<ProviderContainer> containerWith(Map<String, Object> saved) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [
    sharedPreferencesProvider.overrideWithValue(prefs),
  ]);
  addTearDown(c.dispose);
  return c;
}

test('switching user switches only what is theirs', () async {
  final c = await containerWith({'users': '["a","b"]', 'a.theme': 'dark'});
  c.read(currentUserProvider.notifier).select('b');
  expect(c.read(themeProvider), ThemeMode.system);
});
```

For widget tests, wrap in `UncontrolledProviderScope(container: c, child: ...)`
or `ProviderScope(overrides: [...])`. Override async loaders with fixed
notifiers (a subclass whose `build()` returns fixture data), so tests never
touch disk.

The same idea works without Riverpod: inject stores through constructors or an
InheritedWidget, and give tests in-memory implementations.

Test persisted-key compatibility explicitly. Write the old format with
`setMockInitialValues`, then read it with the new code. A migration that
silently drops a user's data is the worst kind of bug in a local-first app.

## Golden-digest snapshot tests

The safety net for refactors. Template: `templates/test/golden_digest_test.dart`.

- Run every fixture through every pure stage (parse, transform, export), turn
  each output into canonical text, and digest it (64-bit FNV-1a, with no
  dependency). Compare with a committed JSON map of `"fixture stage" ->
  digest`.
- A refactor must leave every digest identical. An intended behaviour change
  is refreshed with `UPDATE_SNAPSHOT=1`, and the JSON diff shows exactly which
  fixture × stage moved.
- `SNAPSHOT_DUMP=/dir` writes the full text, so you can `diff -r` before and
  after to see *how* it changed.
- A stage that throws records `THREW <type>: <message>` rather than failing
  the run, so error behaviour is snapshotted too.

This made a large "move code into packages" migration safe. Every step had to
leave the digests unchanged.

Flutter's pixel golden tests (`matchesGoldenFile`) are a different tool. They
work for visual regressions, but they're fragile across platforms and Flutter
versions. Generate goldens on one OS, ideally in CI, and expect churn on
Flutter upgrades.

## Guard tests

Cheap tests that enforce a promise or policy on every run:

- **No network** (`templates/test/no_network_test.dart`): if the app promises
  to stay offline, scan `lib/` for network clients and `pubspec.yaml` for
  networking and telemetry packages. Comments may mention them; code may not.
  It can't see native SDKs inside plugins, so audit those and disclose them.
- **Asset catalog and licences:** keep a catalog file listing every bundled
  content asset (images, sounds, data files) with `source` and `license`.
  Test that:
  - every catalog entry's files exist and have a non-empty source and a
    licence from an allowed set;
  - every file under the content asset folder is in the catalog (nothing
    rides along unlisted);
  - `assets/` holds only the expected top-level folders;
  - a release mode (`PUBLIC_RELEASE=1 flutter test`) also refuses
    licences that are fine for internal testing but not for distribution.
  "Don't widen a guard to get a file in; move the file or fix its entry."
- **Repo content policy:** refuse media files, large binaries or private
  material in the wrong places. If some fixtures can't be public, keep them in
  a sibling private checkout. Tests read it through an env var and *skip*
  without it. Run the suite both ways after touching those tests
  (`FIXTURES_DIR=/nonexistent flutter test`).
- **Licence page completeness:** every bundled third-party font, model or
  library has its licence registered with `LicenseRegistry`.

## Drift tests

When a document, prompt or briefing that ships with the app describes what
the code accepts, test that they agree:

- If an AI-briefing or prompt asset tells a model "produce elements X, Y, Z",
  test that every element the asset names is one the parser actually handles.
  Regex the asset for element names, then grep the parser sources for each.
- If a template has `{{slots}}`, test that filling it leaves no `{{`.
- If a doc lists settings keys, commands or file types, test the list against
  the code's enum or map.

These catch the slow drift where code changes and the shipped description of
it doesn't.

## Platform-adaptive tests

If iOS/Android/desktop UI differences go through `lib/ui/adaptive/` and read
the platform from `Theme.of(context).platform` (never `dart:io`), a test can
render either platform:

```dart
await tester.pumpWidget(MaterialApp(
  theme: ThemeData(platform: TargetPlatform.iOS),
  home: const SettingsScreen(),
));
expect(find.byType(CupertinoSwitch), findsWidgets);
```

`debugDefaultTargetPlatformOverride` also works. Reset it in `tearDown`.

## Integration tests

`integration_test/` runs on a real device or emulator. Use them for flows that
need real plugins (file system, codecs, platform channels) and for parity
across platforms.

- On Android, pass `--no-uninstall`. By default `flutter test` uninstalls the
  app afterwards, and with flavors it can pick the wrong app id.
- Fixtures go on the device (`adb push` to `/data/local/tmp/`). Pass their
  path with `--dart-define`.
- `pumpAndSettle` doesn't wait for work outside the frame pipeline (isolates,
  native callbacks). Wait for an app-side signal instead.
- Desktop integration tests (`-d macos`/`-d linux`) are fast and good for
  logic that uses real `dart:io`.

## What not to test in the live app

- Timing logic (count-ins, debounce, timeouts): unit-test it with fake time.
- Exhaustive layout permutations: widget tests at sizes.
- Long continuous behaviour (a 40-second playback): log it and assert on the
  log, or ask the user to watch.

Use the live app for: does it actually work, with real plugins, on this
platform, and do all four verification layers agree.
