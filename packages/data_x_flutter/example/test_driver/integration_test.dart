import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

/// Writes the benchmark report next to the build output and prints the table.
Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    final bench = data?['benchmark'] as Map<String, dynamic>?;
    if (bench == null) return;
    final dir = Directory('build/benchmark')..createSync(recursive: true);
    final markdown = bench.remove('markdown') as String;
    File('${dir.path}/results.json').writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(bench)}\n');
    File('${dir.path}/results.md').writeAsStringSync(markdown);
    stdout.writeln(markdown);
  },
);
