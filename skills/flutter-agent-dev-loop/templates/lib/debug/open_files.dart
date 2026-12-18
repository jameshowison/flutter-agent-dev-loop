// Template: debug-only Marionette extension `openFiles`.
//
// Native file pickers, share sheets and "Open in..." are system UI that
// Marionette cannot tap (on iOS especially). This feeds HOST file paths
// straight into the same handler those routes end in, so the app's real
// import path runs unmodified. A simulator and a desktop app read the host's
// disk directly; an Android emulator does not (adb push to /data/local/tmp/
// first and pass that path).
//
// Never delete the files you are given: they are the agent's fixtures.
//
//   call_custom_extension(extension: "openFiles", args: {"paths": "/abs/a.json,/abs/b.png"})

import 'package:marionette_flutter/marionette_flutter.dart';

/// Replace with your app's real entry point for incoming files, the one the
/// picker / share handler calls after it has a path.
Future<void> Function(List<String> paths) debugImportFiles = (paths) async {
  throw UnimplementedError('wire debugImportFiles to the app import handler');
};

void registerOpenFiles() {
  registerMarionetteExtension(
    name: 'openFiles',
    description: 'Open host files in the app as the picker / Open in would '
        '(param paths: comma-separated absolute paths).',
    callback: (params) async {
      final paths = (params['paths'] ?? '')
          .split(',')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
      if (paths.isEmpty) {
        return const MarionetteExtensionResult.error(0, 'no paths');
      }
      try {
        await debugImportFiles(paths);
      } catch (e) {
        return MarionetteExtensionResult.error(1, '$e');
      }
      return MarionetteExtensionResult.success({'opened': paths.length});
    },
  );
}
