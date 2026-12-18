# Platforms and devices

## Contents
- Naming devices
- Desktop (macOS, Linux, Windows)
- iOS Simulator
- Android emulator
- Web
- Physical devices: iOS
- Physical devices: Android
- Which target for which question

## Naming devices

Refer to every device by a stable name, never a UDID or serial. UDIDs are
per-machine. Agents copy them into docs and scripts, where they break on the
next machine. Recommended convention:

| Name | Kind | Typical role |
|---|---|---|
| `dev-iphone-se` | iOS Simulator, iPhone SE (3rd gen), 375×667 pt | the smallest phone layout you support |
| `dev-iphone` | iOS Simulator, a current iPhone | typical phone |
| `dev-ipad` | iOS Simulator, an 11" iPad | tablet |
| `dev-android` | AVD, a mid-range phone profile (e.g. Pixel 8a), 8 GB | Android phone |
| `dev-android-low` | AVD, same profile, 4 GB | low-end floor, if performance matters |
| `dev-android-tablet` | AVD, a tablet profile | Android tablet, if supported |
| `shots-*` | separate simulators/AVDs | store screenshots, never polluted with dev data |
| `macos` / `linux` + `DEV_VIEWPORT` | desktop | fastest loop at a device's logical size |

**iOS simulators** (the name is stored with the device and works in `simctl`
and `flutter -d`):
```bash
xcrun simctl list devices available                 # find UDIDs once
xcrun simctl rename <udid> dev-ipad                 # rename an existing one
xcrun simctl create dev-iphone-se "iPhone SE (3rd generation)"   # or create one
xcrun simctl list devicetypes                       # exact device-type names
xcodebuild -downloadPlatform iOS                    # if the runtime is missing
xcrun simctl list devices -j | grep -B2 dev-ipad    # what model a dev-* name really is
```

**Android AVDs** (the AVD name *is* the name; serials like `emulator-5554`
depend on boot order):
```bash
sdkmanager "system-images;android-35;google_apis_playstore;arm64-v8a"   # x86_64 on Intel/Linux
avdmanager create avd -n dev-android -k "system-images;android-35;google_apis_playstore;arm64-v8a" -d pixel_8a
# RAM / cores: edit ~/.android/avd/dev-android.avd/config.ini  (hw.ramSize=8192, hw.cpu.ncore=4)
emulator -list-avds
```
`avdmanager`/`sdkmanager` need a JDK. Android Studio's bundled one works:
`export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"`
(macOS). Only an AVD whose `config.ini` has `PlayStore.enabled=yes` has a
working Play Store. Keep a separate AVD for testing installs from the store,
and never `flutter run` on it: a sideloaded debug build replaces the
store-installed app.

Don't trust a tiny AVD. With 2 GB and 1 core, a heavy operation swapped and
sat with the CPU idle, which looks exactly like an app hang.

**Physical devices:** use the device's own name, set on the device (iOS:
Settings ▸ General ▸ About ▸ Name). For Android, keep an alias table in a
script if the serial is unstable (over Wi-Fi, adb's serial is an mDNS name).

## Desktop (macOS, Linux, Windows)

The fastest inner loop: no device boot, quick incremental builds, and
Marionette over the VM service. Enable once:
```bash
flutter config --enable-macos-desktop    # or --enable-linux-desktop / --enable-windows-desktop
flutter create --platforms=macos,linux,windows .    # adds the runner folders to an existing app
```

- **Size it like the target.**
  `bash scripts/dev_run.sh macos -- --dart-define=DEV_VIEWPORT=375x667` with
  `DevViewport` (template) wrapping the app. Add `@top,right,bottom,left` to
  fake safe-area insets. Fonts, keyboard insets and platform widgets are still
  the host's, so confirm layout-critical work on a simulator or emulator.
- **Input differs.** Mouse hover, right-click, scroll wheel and keyboard
  shortcuts exist; touch gestures (long-press timing, multi-touch) behave
  differently. Make the design work for both.
- **macOS sandbox.** Entitlements in `macos/Runner/*.entitlements` gate
  network, file access (user-selected files, downloads) and camera/mic.
  Missing entitlements fail silently or throw at runtime. Debug and Release
  have separate entitlement files.
- **Linux.** Needs GTK dev packages. Plugins must declare Linux support; many
  mobile-only plugins don't. Check pub.dev platform tags before adding a
  dependency.
- **Screenshots.** Marionette's screenshot tool, or
  `screencapture -x out.png` on macOS (the terminal needs Screen Recording
  permission), or `import -window root` (ImageMagick) on Linux X11.
- **Distribution** (DMG, notarisation, Flatpak/Snap/AppImage/deb, Mac App
  Store) is its own project. Plan it early if it matters, because signing and
  sandbox choices affect code.

## iOS Simulator

- Debug builds only. There's no profile or release mode on simulators.
- Boot by name: `xcrun simctl boot dev-iphone-se`. `dev_run.sh` does it.
- **The simulator can lie about orientation.** The menu showed Landscape
  ticked while the app went on laying out in portrait. Further rotate commands
  reported success and did nothing. Screenshots are always in the device's
  native (portrait) frame, so a landscape app comes out rotated and
  portrait-shaped. Ask the app (`describeLayout`). When they disagree, reboot:
  `xcrun simctl shutdown X && xcrun simctl boot X`.
- Screenshots: `xcrun simctl io dev-ipad screenshot out.png` (~0.5 s each).
  Rotate and crop with `sips -r 90` / `sips -c H W --cropOffset Y X`, into a
  different directory.
- The simulator reads the host's disk, so debug extensions can take host
  paths.
- No camera, no AirPlay, no real audio routes, no real performance. Some apps
  refuse the camera on the simulator by design.
- A bare `flutter build ios --simulator` can fail in its thinning step on some
  Flutter/Xcode combinations even though `flutter run` works. For a compile
  check, build a single architecture with `xcodebuild ... -sdk iphonesimulator
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES`.

## Android emulator

- Boot through `scripts/emu_boot.sh <avd>` (it records the boot for cleanup
  and mutes it), then `bash scripts/dev_run.sh dev-android`.
- **Agents can drive native UI** here (`scripts/android_ui.sh`). That makes
  pickers, crop screens, permission prompts and the camera (the emulator has a
  virtual camera scene) agent-testable. See `references/verification.md`.
- Muting: `cmd media_session volume --set 0` silently does nothing right after
  boot. `adb shell cmd audio set-volume 3 0` sticks.
- **Integration tests** (`flutter test integration_test/... -d <serial>`):
  the device can't read the host disk, so push fixtures to
  `/data/local/tmp/...` (`chmod -R a+rX`) and pass that path. `flutter test`
  reinstalls the app, wiping its data, and **by default uninstalls it
  afterwards**, by an app id worked out before building. With flavors, that
  id can be the wrong one. It once uninstalled the real app, with all its user
  data, from a physical tablet. Pass `--no-uninstall`, and never point
  integration tests at a device whose data matters.
- `flutter doctor` may report "Android license status unknown" with newer SDK
  command-line tools, even when builds work. Trust the build.

## Web

- `flutter run -d chrome` (opens a browser), or `-d web-server --web-port 8080`
  (no browser; open it with any browser or automation tool).
- Hot reload on web has historically been more limited than on native targets.
  Check your Flutter version. When in doubt, use `R`.
- `dart:io` doesn't exist on web. Anything using it must sit behind a façade
  with a web implementation (`references/hygiene.md`). This is the main reason
  to keep platform code behind façades from day one.
- Web storage (`shared_preferences` → localStorage, IndexedDB) is per origin.
  A different port is a different origin, so a different "install".
- Renderers: check which one your Flutter version defaults to. CanvasKit and
  Skwasm differ in text rendering and startup size.
- Static hosting: `flutter build web` gives a static folder. Mind
  `--base-href` when served from a sub-path.

## Physical devices: iOS

Two traps that cost real time:

1. **`flutter install` doesn't rebuild.** It reinstalls whatever is in
   `build/ios/iphoneos/Runner.app` and exits 0. It once installed a binary
   hours old. Always build explicitly, then check the artifact time:
   `stat -f '%Sm' build/ios/iphoneos/Runner.app/Frameworks/App.framework/App`.
2. **Install over the top with `devicectl`.** `flutter install`/`run`/`drive`
   uninstall first. iOS drops the developer-trust record when the last app
   signed by your certificate leaves the device, so the user must re-trust in
   Settings every time. `xcrun devicectl device install app --device <name>
   <path>.app` keeps trust, permissions and data.

`scripts/ios_device_install.sh` does both, checks reachability first (a locked
or asleep device fails in seconds, not after a 5-minute build), writes
`device_install.log` with a heartbeat, and prints the profile expiry.

More:
- Never `devicectl ... --remove-existing-content`. It wipes the app's data.
- The device must be unlocked to launch (`BSErrorCodeDescription = Locked`).
  Ask the user to unlock it and set Auto-Lock to Never while testing.
- Free Apple ID teams get 7-day profiles. The app stops launching after that.
  Even after moving to a paid team, Xcode can reuse a cached 7-day profile.
  Check the profile's expiry, not the membership.
- `print` from a release build is invisible (`devicectl ... --console` shows
  nothing from Dart). Have the feature write a file, then pull it (see
  `references/verification.md`).
- Debug `flutter run` on a device over Wi-Fi can be very slow or stall. Prefer
  release/profile installs plus trace files.
- `flutter -d` wants the hardware UDID or device name. `devicectl list
  devices` prints a CoreDevice id, which is a different thing.
- An iOS release build and a simulator dev server contend for `build/ios/`.
  The install script must stop the simulator run first. Warn other sessions.
- "Designed for iPad" apps can run on Apple Silicon Macs. That's a different
  route from Flutter's macOS target, with no `flutter run` and so no
  Marionette.

## Physical devices: Android

- **A bare `flutter build apk` can package stale Dart.** Gradle's merged and
  stripped copies of `libapp.so` stayed at an earlier build's for over an
  hour, while Flutter compiled fresh ones next to them. Kotlin changes got in;
  Dart changes didn't. The app looked half updated and a correct fix looked
  broken. `scripts/android_build.sh` deletes those intermediates and then
  checks that the APK's `libapp.so` contains the new stamp. Don't compare
  checksums: the APK's copy is stripped.
- Install over the top: `adb install -r app.apk` keeps data. Uninstalling
  loses it.
- A **profile** build is AOT (nearly release speed) *and* debuggable, so
  `adb run-as` works for reading app files. A good standing build for a dev
  device.
- Same signing key, or the install over the top fails. Debug-key and
  upload-key builds can't replace each other without an uninstall.
- Vendor quirks are real (hidden developer options, a USB "diagnosis mode"
  that isn't adb). Record them in the project's CLAUDE.md when found.

## Which target for which question

| Question | Target |
|---|---|
| Does the logic and layout work at all? | Widget test, then desktop at device size |
| Does it fit the smallest phone? | `dev-iphone-se` (and a small AVD), or desktop with `DEV_VIEWPORT=375x667` first |
| iOS look, safe areas, Cupertino behaviour | iOS Simulator |
| Native flows (pickers, camera, share) end to end | Android emulator (agent-drivable); iOS via pre-set state or XCUITest |
| Web-specific behaviour, storage, URL routing | `chrome` / `web-server` |
| Real performance, sensors, audio routing | Physical device, AOT build |
| Store build sanity | The exact store build on a physical device |
