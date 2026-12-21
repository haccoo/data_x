// Benchmark: Hive CE, data_x Box, data_x Table and ObjectBox. Run in profile mode:
//   flutter drive --profile --driver=test_driver/integration_test.dart \
//     --target=integration_test/benchmark_test.dart -d macos
// Results: build/benchmark/results.json and results.md (written by the driver).
import 'dart:io';

import 'package:data_x_flutter_example/benchmark/runner.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('benchmark', (tester) async {
    const config = BenchConfig();
    final engines = defaultEngines();
    late List<BenchResult> results;
    await tester.runAsync(() async {
      // Warm-up pass, discarded: the first engine measured right after launch
      // was several times slower on Android (CPU ramp-up, cold caches).
      await runBenchmarks(
        config: const BenchConfig(records: 2000, randomReads: 200, singleWrites: 20, rangeQueries: 10, blobs: 4),
        engines: defaultEngines(),
      );
      results = await runBenchmarks(config: config, engines: engines, log: debugPrint);
    });
    final platform = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}'.trim();
    final mode = kReleaseMode
        ? 'release'
        : kProfileMode
        ? 'profile'
        : 'debug';
    binding.reportData = {
      'benchmark': {
        'platform': platform,
        'mode': mode,
        'records': config.records,
        'results': [for (final r in results) r.toJson()],
        'markdown': benchMarkdown(results, platform: platform, mode: mode, engines: engines, config: config),
      },
    };
    expect(results.where((r) => r.value != null), isNotEmpty);
  }, timeout: Timeout.none);
}
