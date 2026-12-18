// Template: debug-only Marionette extension `describeLayout`.
//
// "What does the APP think the screen is?" Simulators can desync from the
// app (the orientation menu says landscape, the app lays out in portrait),
// and screenshots are always in the device's native frame, so neither proves
// orientation or size. Ask the app.
//
//   call_custom_extension(extension: "describeLayout")
//   -> {width: 375.0, height: 667.0, orientation: portrait, dpr: 2.0, textScale: 1.0, padding: "0,20,0,0", platform: iOS}

import 'package:flutter/widgets.dart';
import 'package:marionette_flutter/marionette_flutter.dart';

import 'reset_ui.dart' show appNavigatorKey;

void registerDescribeLayout() {
  registerMarionetteExtension(
    name: 'describeLayout',
    description: 'Report the MediaQuery the app is laying out with.',
    callback: (params) async {
      final ctx = appNavigatorKey.currentContext;
      if (ctx == null) {
        return const MarionetteExtensionResult.error(0, 'no context yet');
      }
      final mq = MediaQuery.of(ctx);
      final p = mq.padding;
      return MarionetteExtensionResult.success({
        'width': mq.size.width,
        'height': mq.size.height,
        'orientation': mq.orientation.name,
        'dpr': mq.devicePixelRatio,
        'textScale': mq.textScaler.scale(1.0),
        'padding': '${p.left},${p.top},${p.right},${p.bottom}',
        'platform': Theme.of(ctx).platform.name,
      });
    },
  );
}
