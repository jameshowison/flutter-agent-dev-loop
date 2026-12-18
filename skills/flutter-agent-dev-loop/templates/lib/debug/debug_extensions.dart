// Template: register every debug-only Marionette extension in one place.
//
// In lib/main.dart:
//
//   import 'package:flutter/foundation.dart';
//   import 'package:flutter/widgets.dart';
//   import 'package:marionette_flutter/marionette_flutter.dart';
//   import 'debug/debug_extensions.dart';
//
//   Future<void> main() async {
//     if (kDebugMode) {
//       MarionetteBinding.ensureInitialized(); // must be the FIRST binding created
//     } else {
//       WidgetsFlutterBinding.ensureInitialized();
//     }
//     // ... build your ProviderContainer / services ...
//     if (kDebugMode) registerDebugExtensions(/* container */);
//     runApp(const DevViewport(child: MyApp()));
//   }
//
// Everything here is behind kDebugMode at the call site, so release builds
// tree-shake it away. Check the registration API against the upstream skill
// for your pinned marionette_flutter version (references/marionette.md):
// these templates were written against the 0.7-era API
// (registerMarionetteExtension + MarionetteExtensionResult), and newer
// versions also offer typed input schemas that turn an extension into a
// first-class MCP tool.

import 'describe_layout.dart';
import 'open_files.dart';
import 'reset_ui.dart';
import 'seed_state.dart';

void registerDebugExtensions() {
  registerResetUi();
  registerOpenFiles();
  registerSeedState();
  registerDescribeLayout();
}
