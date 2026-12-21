import 'package:data_x_flutter_example/benchmark/engines.dart';
import 'package:data_x_flutter_example/benchmark/runner.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs every benchmark workload on a tiny data set so the benchmark itself
/// stays correct; the real numbers come from integration_test/benchmark_test.dart.
void main() {
  test('every engine reports every metric it supports', () async {
    // ObjectBox's native library ships with app builds (objectbox_flutter_libs);
    // host unit tests would need a separate download, so it runs only in the
    // integration benchmark.
    final engines = [
      for (final e in defaultEngines())
        if (e is! ObjectBoxEngine) e,
    ];
    const config = BenchConfig(records: 200, randomReads: 20, singleWrites: 5, rangeQueries: 5, blobs: 2);
    final results = await runBenchmarks(config: config, engines: engines);
    expect(results, hasLength(Metric.values.length * engines.length));
    for (final e in engines) {
      for (final m in Metric.values) {
        final value = results.singleWhere((r) => r.metric == m && r.engine == e.name).value;
        final supported = switch (m) {
          .findByEmail || .countRanges => e.hasIndexes,
          .encryptedBatchWrite || .encryptedOpenRead => e.canEncrypt,
          .compaction || .compactionPeak || .sizeAfterCompaction => e.canCompact,
          _ => true,
        };
        expect(value != null, supported, reason: '${e.name}: ${m.label}');
      }
    }
    final md = benchMarkdown(results, platform: 'test', mode: 'debug', engines: engines, config: config);
    expect(md, contains('| Batch write | ms |'));
    expect(md, contains('| Database size | MB |'));
  });
}
