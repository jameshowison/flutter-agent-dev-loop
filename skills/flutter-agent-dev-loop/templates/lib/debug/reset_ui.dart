// Template: debug-only Marionette extension `resetUi`.
//
// Puts the app back on its first screen, closing every dialog, sheet and
// route above it, so each UI check starts from a known position whatever an
// earlier check left open. Call it at the start of every Marionette session
// and before each scripted check.
//
// It cannot close system UI (permission alerts, pickers); those are not the
// app's. Pre-set state so they never appear (references/verification.md).
//
// Needs a global navigator key passed to MaterialApp(navigatorKey: ...).
// With go_router, replace the body with `appRouter.go('/')` (and pop any
// dialogs shown on the root navigator first).

import 'package:flutter/widgets.dart';
import 'package:marionette_flutter/marionette_flutter.dart';

/// Pass this to `MaterialApp(navigatorKey: appNavigatorKey)`.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void registerResetUi() {
  registerMarionetteExtension(
    name: 'resetUi',
    description: 'Close every dialog, sheet and screen, back to the first screen.',
    callback: (params) async {
      final nav = appNavigatorKey.currentState;
      if (nav == null) {
        return const MarionetteExtensionResult.error(0, 'no navigator yet');
      }
      var closed = 0;
      nav.popUntil((route) {
        if (route.isFirst) return true;
        closed++;
        return false;
      });
      // Optionally also reset in-memory UI state here (selected tab, search
      // text, scroll positions) so "first screen" really is the same screen.
      return MarionetteExtensionResult.success({'closed': closed});
    },
  );
}
