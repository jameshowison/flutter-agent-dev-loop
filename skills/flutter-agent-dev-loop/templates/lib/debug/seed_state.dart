// Template: debug-only Marionette extension `seedState`.
//
// Puts the app into a named fixture state in one call (empty, a typical
// user, three users, mid-task, an edge case), instead of tapping through
// setup screens before every check. The fixtures are code, so they are
// reviewable and repeatable; widget tests can use the same builders.
//
//   call_custom_extension(extension: "seedState", args: {"name": "three_users"})
//   call_custom_extension(extension: "seedState", args: {"name": "list"})   // names available
//
// Write through the app's real stores/services (repositories, providers),
// not around them, so what you verify is what a user would get.

import 'package:marionette_flutter/marionette_flutter.dart';

/// Fill in: fixture name -> function that writes that state through the
/// app's own services. Keep each one idempotent (wipe, then write).
final Map<String, Future<void> Function()> debugFixtures = {
  // 'empty': () async { await appStore.clearAll(); },
  // 'three_users': () async { await appStore.clearAll(); await appStore.addUsers([...]); },
};

void registerSeedState() {
  registerMarionetteExtension(
    name: 'seedState',
    description: 'Load a named fixture state (param name; "list" lists them).',
    callback: (params) async {
      final name = params['name'] ?? 'list';
      if (name == 'list') {
        return MarionetteExtensionResult.success({'fixtures': debugFixtures.keys.join(',')});
      }
      final seed = debugFixtures[name];
      if (seed == null) {
        return MarionetteExtensionResult.error(0, 'no fixture "$name"');
      }
      await seed();
      return MarionetteExtensionResult.success({'seeded': name});
    },
  );
}
