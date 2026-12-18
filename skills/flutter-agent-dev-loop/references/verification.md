# Verification: closing the loop yourself

The goal is to verify a feature without handing the check back to the human.
Most hand-backs happen at a layer the agent's main tool can't see. Pick the
tool for that layer instead of stopping.

## The four layers

| Layer | What it is | Tools |
|---|---|---|
| **App UI** | The Flutter widget tree: what's on screen | Marionette `get_interactive_elements`, screenshots, widget tests |
| **System UI** | OS-drawn UI: permission alerts, file/photo pickers, share sheets, route pickers, notifications | Pre-set state so it never appears; Android `uiautomator`; Marionette's native lane if your version has it; XCUITest on iOS |
| **App belief** | What the Dart and native code think is true | Debug extensions returning state; tagged log lines; trace files the app writes (on devices) |
| **Ground truth** | What actually happened outside the app | The file on disk, the database row, the exported document, a network capture, an external receiver, a human's eyes or ears |

**A feature is verified only when every layer it touches agrees, and you have
evidence from each one**: an extension's output, a log line, a file's
contents, a screenshot.

Layers disagreeing is the most useful signal there is. The UI says "Saved",
the store says it holds 3 items, the file on disk holds 2. That disagreement
*is* the bug. Many fixes that look right only hide a disagreement between
layers. If a fix makes a symptom disappear without explaining the
disagreement, be suspicious.

## Core loop

1. **Launch the project's way.** `bash scripts/dev_run.sh <device>`. Never a
   bare `flutter run`.
2. **Prove the build is live.** Stamp, reload, read the stamp back.
3. **Connect Marionette** from the VM Service line in the log. Call `resetUi`.
4. **Pre-set state so system UI never appears** (below), and seed app state
   with `seedState`.
5. **Drive the app UI** with Marionette.
6. **Drive system UI** only when the system UI itself is what you're testing.
7. **Query app belief** with an extension or a log line.
8. **Check ground truth** with something outside the app.
9. **Report.** For each layer, what you checked and the evidence. Name any
   layer you couldn't check, and why.

## Pre-setting state (so system UI never appears)

iOS Simulator (names, not UDIDs):
```bash
xcrun simctl privacy dev-iphone-se grant photos <bundle-id>       # also camera, microphone, contacts, location...
xcrun simctl privacy dev-iphone-se reset all <bundle-id>          # to test the prompt itself (drops the Marionette connection; reconnect)
xcrun simctl openurl dev-iphone-se "file:///abs/path/fixture.ext" # "Open in" (but iOS picks whichever installed app claims the type)
xcrun simctl addmedia dev-iphone-se photo.jpg                     # Photos library only, not Files
xcrun simctl status_bar dev-iphone-se override --time 9:41 --batteryLevel 100   # stable screenshots
xcrun simctl get_app_container dev-iphone-se <bundle-id> data     # the app's sandbox on the host disk
```

Android emulator:
```bash
adb -s $SERIAL shell pm grant <application-id> android.permission.CAMERA
adb -s $SERIAL push fixture.png /sdcard/Pictures/ && \
  adb -s $SERIAL shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Pictures/fixture.png
adb -s $SERIAL shell touch /sdcard/Pictures/fixture.png   # pickers sort by mtime; adb push keeps the host's
adb -s $SERIAL shell run-as <application-id> ls files/    # app sandbox (debuggable builds only)
```

In the app: use `openFiles` instead of pickers and `seedState` instead of
setup flows.

### Traps when writing app state from outside

These were found on the iOS Simulator. Analogous problems exist elsewhere.
- **`defaults write <bundle>` doesn't reach the app** on the simulator. It
  writes the device's domain. The app reads
  `<data container>/Library/Preferences/<bundle-id>.plist`. Edit that plist
  (with Python's `plistlib`: keys with dots confuse `plutil`).
  `shared_preferences` prefixes keys with `flutter.`.
- **Stop the app before editing its prefs.** A running app holds them in
  memory and writes over your edit on exit.
- **A reinstall can relocate the data container** (new UUID path). Contents
  are carried over, but never cache the container path across a launch.
  Re-query it.

Prefer a debug extension that writes through the app's own services. It avoids
all of these.

## Driving system UI when you must

- **Android: you can.** `uiautomator dump` lists native views *and* Flutter
  semantics nodes with pixel bounds, and `adb shell input tap` taps them.
  `scripts/android_ui.sh` wraps this (`ui_wait "Allow" 20; ui_tap "Allow"`).
  Pickers, crop screens and the camera can be driven, so whole native flows
  are agent-testable on the emulator.
  - Some screens resize only by their corners or edges. A drag starting near
    the screen edge can trigger the system Back gesture. Drag away from edges.
  - Wait for the native screen to finish loading (`ui_wait`, then ~2 s more
    for images) before a drag. An early drag is silently lost.
  - Launch activities with `am start -n <pkg>/<activity>`. `monkey`'s launcher
    intent has done nothing on an emulator.
- **iOS Simulator:** Marionette's native lane if your version has it. Otherwise
  an XCUITest in `ios/RunnerUITests`. Adding a UI-test target touches the
  Xcode project and signing, so ask the user once.
  ```swift
  let app = XCUIApplication(); app.launch()
  let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  print(app.debugDescription); print(springboard.debugDescription)   // learn the real labels first
  ```
  `xcodebuild test -workspace ios/Runner.xcworkspace -scheme Runner -destination "platform=iOS Simulator,name=dev-iphone-se" -only-testing:RunnerUITests/<Class>/<test>`
  Labels change between iOS versions, so dump the trees again after an OS
  update. Start each UI test from a known position: cancel leftover system
  dialogs, then relaunch.
- **Physical iPhone:** XCUITest is the only route. First run needs
  Settings ▸ Developer ▸ Enable UI Automation, an unlocked phone, and someone
  present for the passcode prompt.
- **Desktop:** native file dialogs on macOS and Linux are OS UI too. Use
  `openFiles`.

## App belief on a physical device

Debug extensions need a debug `flutter run`. That's slow or flaky over Wi-Fi,
and impossible on a release build. On a device, have the feature write a trace
file into the app's documents directory (buffered in memory and written once,
so the I/O doesn't disturb what you measure). Then pull it:

```bash
xcrun devicectl device copy from --device <name> --domain-type appDataContainer \
  --domain-identifier <bundle-id> --source Documents/trace.jsonl --destination ./trace.jsonl
adb -s <serial> shell run-as <application-id> cat files/trace.jsonl > trace.jsonl   # debuggable build
```

Gate trace code behind a `--dart-define` so store builds leave it out.

## Ground truth recipes

- **Files and exports:** read the file the app wrote (simulator container,
  `run-as`, desktop path), and parse it. Don't just check that it exists.
- **Persistence:** relaunch cold (`dev_run.sh`), then read the state back. A
  hot restart may not exercise the load path you care about.
- **Numbers that scale:** check ranges and spans, not just "no crash". A wrong
  sample rate or unit scales every value and otherwise looks like success.
- **Network (if any):** a local mock server or proxy log, not the app's own
  claim that it sent something.
- **Audio, video, haptics, external screens:** an external observer (a
  recording, a receiver that logs what it got), and finally a human. Some
  failures need many passes or long idle times to show. One clean pass proves
  little.

## Adding a recipe for a new feature

For each feature that touches native or system behaviour, write down in the
project docs:
1. how to pre-set state;
2. which system UI must be driven, if any, and how;
3. what reports app belief (an extension on the simulator, a trace on a
   device);
4. what outside observer proves ground truth;
5. the "verified when" condition, in one sentence.

## When to stop and ask

Ask before spending money, touching data on a device someone is using,
changing signing or provisioning, uploading to a store, or doing anything
destructive outside the repo. Not knowing a tool isn't a reason to stop: try
the next layer's tool first. If you're blocked, report which layer failed and
what evidence you do have.
