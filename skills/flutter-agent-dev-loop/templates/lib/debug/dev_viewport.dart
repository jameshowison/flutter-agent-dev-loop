// Template: run a desktop (or web) debug build at a target device's size.
//
//   bash scripts/dev_run.sh macos -- --dart-define=DEV_VIEWPORT=375x667
//   DEV_VIEWPORT=390x844@47,0,34,0 bash scripts/dev_run.sh linux   # with notch + home-indicator insets
//
// Format: WIDTHxHEIGHT[@TOP,RIGHT,BOTTOM,LEFT]  (logical pixels; the optional
// part fakes safe-area insets, e.g. a notch or home indicator).
//
// Desktop is the fastest inner loop (no device boot, quick builds), but a
// resizable window hides phone-size layout bugs. This wraps the app in a box
// of the target size and overrides MediaQuery to match, so LayoutBuilder and
// MediaQuery-based breakpoints behave as on the device. It is not a full
// emulation: fonts, platform widgets, keyboard insets and pixel density are
// the host's. Confirm layout-critical work on the simulator/emulator.
//
// Plugin-free on purpose. If you want the real OS window resized instead, the
// window_manager package can do it, or set the default size natively
// (macos/Runner/MainFlutterWindow.swift, linux/runner/my_application.cc).

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const String _spec = String.fromEnvironment('DEV_VIEWPORT');

class DevViewport extends StatelessWidget {
  const DevViewport({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode || _spec.isEmpty) return child;
    final parsed = _parse(_spec);
    if (parsed == null) return child;
    final (size, padding) = parsed;
    final outer = MediaQueryData.fromView(View.of(context));
    return ColoredBox(
      color: const Color(0xFF303030),
      child: Center(
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: outer.copyWith(size: size, padding: padding, viewPadding: padding),
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }

  static (Size, EdgeInsets)? _parse(String s) {
    final m = RegExp(r'^(\d+)x(\d+)(?:@(\d+),(\d+),(\d+),(\d+))?$').firstMatch(s.trim());
    if (m == null) return null;
    double g(int i) => double.parse(m.group(i) ?? '0');
    return (
      Size(g(1), g(2)),
      EdgeInsets.fromLTRB(g(6), g(3), g(4), g(5)),
    );
  }
}
