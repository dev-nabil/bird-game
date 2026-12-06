import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

/// Writes the frame-timing report of `integration_test/perf_test.dart` to
/// `build/perf/<label>.json`. Set the label with `--dart-define=PERF_LABEL=...`
/// on the host (read here from the environment as PERF_LABEL).
Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data == null) return;
    final label = Platform.environment['PERF_LABEL'] ?? 'run';
    final file = File('build/perf/$label.json')..createSync(recursive: true);
    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
    stdout.writeln('Frame report written to ${file.path}');
  },
);
