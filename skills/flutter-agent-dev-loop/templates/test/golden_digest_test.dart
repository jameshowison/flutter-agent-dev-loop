// Template: a golden-digest snapshot test, the safety net for refactors.
//
// Run every fixture through every pure stage of your pipeline (parse,
// transform, serialise, ...), reduce each output to a short digest, and
// compare with a committed JSON file. A refactor (moving code, extracting a
// package, renaming) must leave every digest identical. A deliberate
// behaviour change refreshes them, and the diff of the JSON shows exactly
// which fixture x stage moved:
//
//   UPDATE_SNAPSHOT=1 flutter test test/golden_digest_test.dart
//
// To see WHAT changed, dump full outputs before and after, then diff:
//
//   SNAPSHOT_DUMP=/tmp/snap_before flutter test test/golden_digest_test.dart
//   ...change...
//   SNAPSHOT_DUMP=/tmp/snap_after flutter test test/golden_digest_test.dart
//   diff -r /tmp/snap_before /tmp/snap_after
//
// Digests keep the golden file small and reviewable; the dump gives the detail.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _goldenPath = 'test/fixtures/golden_digests.json';
const _fixturesDir = 'test/fixtures/inputs';

/// 64-bit FNV-1a over UTF-8, as hex: stable across runs and platforms, no dependency.
String digest(String s) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(s)) {
    h ^= b;
    h *= 0x100000001b3; // wraps at 64 bits on the VM
  }
  String hex32(int v) => (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return hex32(h >>> 32) + hex32(h);
}

/// Fill in: each stage's output for one input, as text. Make the text a
/// canonical rendering (sorted keys, fixed field order) so it only changes
/// when behaviour does. A stage that throws records the error, not a crash.
Map<String, String> stages(String input) {
  String guard(String Function() f) {
    try {
      return f();
    } catch (e) {
      return 'THREW ${e.runtimeType}: $e';
    }
  }

  return {
    'identity': guard(() => input),
    // 'parse': guard(() => describe(Parser().parse(input))),
    // 'export': guard(() => Exporter.export(Parser().parse(input))),
  };
}

void main() {
  test('every fixture through every stage matches the snapshot', () {
    final dumpDir = Platform.environment['SNAPSHOT_DUMP'];
    final actual = <String, String>{};
    final inputs = Directory(_fixturesDir).listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(inputs, isNotEmpty, reason: 'no fixtures in $_fixturesDir');
    for (final f in inputs) {
      final name = f.uri.pathSegments.last;
      for (final e in stages(f.readAsStringSync()).entries) {
        actual['$name ${e.key}'] = digest(e.value);
        if (dumpDir != null) {
          File('$dumpDir/$name.${e.key}.txt')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(e.value);
        }
      }
    }

    final golden = File(_goldenPath);
    if (Platform.environment['UPDATE_SNAPSHOT'] == '1' || !golden.existsSync()) {
      final sorted = Map.fromEntries(
          actual.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
      golden.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(sorted)}\n');
      return;
    }
    final expected = (json.decode(golden.readAsStringSync()) as Map).cast<String, String>();
    final changed = [
      for (final k in {...expected.keys, ...actual.keys})
        if (expected[k] != actual[k]) k,
    ]..sort();
    expect(changed, isEmpty,
        reason: '${changed.length} stage outputs changed; dump with SNAPSHOT_DUMP before '
            'and after to see how, or UPDATE_SNAPSHOT=1 if the change is intended');
  });
}
