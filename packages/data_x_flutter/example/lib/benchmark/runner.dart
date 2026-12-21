import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'bench_user.dart';
import 'engine.dart';
import 'engines.dart';
import 'memory.dart';

/// Benchmark sizes. Individual writes are each one committed transaction.
final class const BenchConfig({
  final int records = 10000,
  final int randomReads = 1000,
  final int singleWrites = 200,
  final int rangeQueries = 100,
  final int blobs = 32,
  final int blobBytes = 1024 * 1024,
});

enum Unit(final String label) {
  ms('ms'),
  mib('MB'),
}

/// Every reported value, in report order. The first block is the fixed list
/// every report carries; [extra] rows are further CRUD and query workloads.
enum Metric(final String label, final Unit unit, {final bool extra = false}) {
  batchWrite('Batch write', .ms),
  openRead('Open & read', .ms),
  randomReads('Random reads', .ms),
  individualWrites('Individual writes', .ms),
  encryptedBatchWrite('Encrypted batch write', .ms),
  encryptedOpenRead('Encrypted open & read', .ms),
  compaction('Compaction time', .ms),
  compactionPeak('Compaction peak memory', .mib),
  blobBatchWrite('1 MiB batch write', .ms),
  blobReopen('1 MiB reopen', .ms),
  batchWritePeak('Batch write peak', .mib),
  openPeak('Open peak', .mib),
  openReadPeak('Open and read peak', .mib),
  databaseSize('Database size', .mib),
  getEveryId('Get every id', .ms, extra: true),
  findByEmail('Find by unique email', .ms, extra: true),
  countRanges('Count age ranges', .ms, extra: true),
  update('Update all (one transaction)', .ms, extra: true),
  concurrentWrites('Individual writes, issued concurrently', .ms, extra: true),
  deleteHalf('Delete half (one transaction)', .ms, extra: true),
  sizeAfterCompaction('Database size after deleting half + compaction', .mib, extra: true);

  /// What one run of this metric does, for the report.
  String describe(BenchConfig c) => switch (this) {
    batchWrite => '${c.records} users in one transaction, into an empty database',
    openRead => 'open the database of ${c.records} users and read all into objects',
    randomReads => '${c.randomReads} gets of random ids',
    individualWrites => '${c.singleWrites} puts, each its own transaction, awaited one by one',
    encryptedBatchWrite => 'batch write into an encrypted database',
    encryptedOpenRead => 'open & read of the encrypted database',
    compaction => 'shrink the files after deleting half the users',
    compactionPeak => 'RSS growth during compaction',
    blobBatchWrite => '${c.blobs} values of ${c.blobBytes ~/ 1024} KiB in one transaction',
    blobReopen => 'open that database and read every value',
    batchWritePeak => 'RSS growth during the batch write',
    openPeak => 'RSS growth while opening the database of ${c.records} users',
    openReadPeak => 'RSS growth while opening it and reading all users',
    databaseSize => 'every file of the database after the batch write, closed',
    getEveryId => '${c.records} gets, ids in order',
    findByEmail => '${c.randomReads} unique-index lookups',
    countRanges => '${c.rangeQueries} counts over an age range (index)',
    update => '${c.records} users replaced in one transaction',
    concurrentWrites => '${c.singleWrites} puts, each its own transaction, all issued at once',
    deleteHalf => '${c.records ~/ 2} users deleted in one transaction',
    sizeAfterCompaction => 'every file after the individual writes, deleting half and compacting, closed',
  };
}

/// One value of one engine; [value] is null when the engine cannot do it.
final class BenchResult(final Metric metric, final String engine, final double? value) {
  Map<String, Object?> toJson() => {
    'metric': metric.label,
    'unit': metric.unit.label,
    'engine': engine,
    'value': value,
  };
}

/// The four databases every report compares.
List<BenchEngine> defaultEngines() => [HiveEngine(), DataXBoxEngine(), DataXTableEngine(), ObjectBoxEngine()];

double _ms(Stopwatch sw) => sw.elapsedMicroseconds / 1000;

/// Runs every workload on every engine, each in fresh directories.
Future<List<BenchResult>> runBenchmarks({
  BenchConfig config = const BenchConfig(),
  List<BenchEngine>? engines,
  void Function(String line)? log,
}) async {
  final results = <BenchResult>[];
  final n = config.records;
  final users = benchUsers(n);
  final updated = [for (final u in users) u.copyWith(age: u.age + 1)];
  final random = Random(7);
  final lookupIds = [for (var i = 0; i < config.randomReads; i++) 1 + random.nextInt(n)];
  final singles = [
    for (final u in benchUsers(config.singleWrites, seed: 9))
      u.copyWith(id: u.id + n, email: 'single${u.id + n}@example.com'),
  ];
  final concurrent = [
    for (final u in singles)
      BenchUser(u.name, id: u.id + config.singleWrites, email: 'c${u.email}', age: u.age, tags: u.tags),
  ];
  final blobs = benchBlobs(config.blobs, config.blobBytes);

  for (final engine in engines ?? defaultEngines()) {
    void add(Metric metric, double? value) {
      results.add(BenchResult(metric, engine.name, value));
      final shown = value == null ? '—' : value.toStringAsFixed(value < 10 ? 2 : 1);
      log?.call('${engine.name.padRight(13)} ${metric.label.padRight(46)} ${shown.padLeft(9)} ${metric.unit.label}');
    }

    Future<void> timed(Metric metric, FutureOr<void> Function() body, {bool supported = true}) async {
      if (!supported) return add(metric, null);
      final sw = Stopwatch()..start();
      await body();
      sw.stop();
      add(metric, _ms(sw));
    }

    /// Times [body] (ms) and the RSS growth while it runs (MiB).
    Future<(double, double)> timedWithPeak(FutureOr<void> Function() body) async {
      final sw = Stopwatch();
      final (_, peak) = await withPeak(() async {
        sw.start();
        await body();
        sw.stop();
      });
      return (_ms(sw), peak);
    }

    final base = Directory.systemTemp.createTempSync('dx_bench_');
    String dir(String name) => (Directory('${base.path}/$name')..createSync()).path;
    var open = false;
    Future<void> openIt(String path, {bool encrypted = false}) async {
      await engine.open(path, encrypted: encrypted);
      open = true;
    }

    Future<void> closeIt() async {
      open = false;
      await engine.close();
    }

    /// Opens [path] and reads every user: (ms, open peak, open-and-read peak).
    Future<(double, double, double)> openAndRead(String path, {bool encrypted = false}) async {
      final sampler = await RssSampler.start();
      final sw = Stopwatch()..start();
      await openIt(path, encrypted: encrypted);
      sw.stop();
      final openPeak = await sampler.peak();
      sw.start();
      final count = engine.readAll();
      sw.stop();
      final total = await sampler.stop();
      if (count != n) throw StateError('${engine.name}: read $count users, expected $n');
      return (_ms(sw), openPeak, total);
    }

    try {
      // Plain database: batch write, size, open & read, reads, writes, compaction.
      final plain = dir('plain');
      await openIt(plain);
      final (batchMs, batchPeak) = await timedWithPeak(() => engine.putAll(users));
      add(.batchWrite, batchMs);
      add(.batchWritePeak, batchPeak);
      await closeIt();
      add(.databaseSize, directoryMib(plain));

      final (openReadMs, openPeak, openReadPeak) = await openAndRead(plain);
      add(.openRead, openReadMs);
      add(.openPeak, openPeak);
      add(.openReadPeak, openReadPeak);

      await timed(.randomReads, () {
        for (final id in lookupIds) {
          if (engine.get(id) == null) throw StateError('${engine.name}: user $id missing');
        }
      });
      await timed(.getEveryId, () {
        for (var id = 1; id <= n; id++) {
          engine.get(id);
        }
      });
      await timed(.findByEmail, supported: engine.hasIndexes, () {
        for (final id in lookupIds) {
          engine.findByEmail('user$id@example.com');
        }
      });
      await timed(.countRanges, supported: engine.hasIndexes, () {
        for (var i = 0; i < config.rangeQueries; i++) {
          final lo = 18 + i % 50;
          engine.countAgeBetween(lo, lo + 10);
        }
      });
      await timed(.update, () => engine.putAll(updated));
      await timed(.individualWrites, () async {
        for (final u in singles) {
          await engine.put(u);
        }
      });
      await timed(.concurrentWrites, () => Future.wait([for (final u in concurrent) engine.put(u)]));
      await timed(.deleteHalf, () => engine.deleteAll([for (var id = 2; id <= n; id += 2) id]));
      if (engine.canCompact) {
        final (ms, peak) = await timedWithPeak(engine.compact);
        add(.compaction, ms);
        add(.compactionPeak, peak);
      } else {
        add(.compaction, null);
        add(.compactionPeak, null);
      }
      await closeIt();
      add(.sizeAfterCompaction, engine.canCompact ? directoryMib(plain) : null);

      // Encrypted database: batch write, then open & read.
      if (engine.canEncrypt) {
        final encrypted = dir('encrypted');
        await openIt(encrypted, encrypted: true);
        await timed(.encryptedBatchWrite, () => engine.putAll(users));
        await closeIt();
        final (ms, _, _) = await openAndRead(encrypted, encrypted: true);
        add(.encryptedOpenRead, ms);
        await closeIt();
      } else {
        add(.encryptedBatchWrite, null);
        add(.encryptedOpenRead, null);
      }

      // Large values: one batch, then reopen and read them all.
      final large = dir('blobs');
      await openIt(large);
      await timed(.blobBatchWrite, () => engine.putBlobs(blobs));
      await closeIt();
      await timed(.blobReopen, () async {
        await openIt(large);
        final bytes = engine.readBlobs();
        if (bytes != config.blobs * config.blobBytes) throw StateError('${engine.name}: read $bytes blob bytes');
      });
      await closeIt();
    } finally {
      if (open) await engine.close();
      base.deleteSync(recursive: true);
    }
  }
  return results;
}

/// Markdown report: one row per metric, one column per engine.
String benchMarkdown(
  List<BenchResult> results, {
  required String platform,
  required String mode,
  required List<BenchEngine> engines,
  BenchConfig config = const BenchConfig(),
}) {
  final names = [for (final e in engines) e.name];
  final cell = {for (final r in results) (r.metric, r.engine): r.value};
  final b = StringBuffer()
    ..writeln('# data_x benchmark')
    ..writeln()
    ..writeln(
      '$platform, $mode mode. Times in ms, memory and sizes in MB (MiB); lower is better; '
      '`—` = the engine cannot do it. Memory = growth of the process RSS while the work runs (approximate).',
    );

  void table(String title, bool extra) {
    b
      ..writeln()
      ..writeln('## $title')
      ..writeln()
      ..writeln('| Metric | Unit | ${names.join(' | ')} |')
      ..writeln('|---|---|${'---:|' * names.length}');
    for (final m in Metric.values.where((m) => m.extra == extra)) {
      final cells = [
        for (final e in names)
          switch (cell[(m, e)]) {
            null => '—',
            final v => v.toStringAsFixed(v < 10 ? 2 : 1),
          },
      ];
      b.writeln('| ${m.label} | ${m.unit.label} | ${cells.join(' | ')} |');
    }
  }

  table('Results', false);
  table('More CRUD and queries', true);
  b
    ..writeln()
    ..writeln('## What each row measures')
    ..writeln();
  for (final m in Metric.values) {
    b.writeln('- **${m.label}**: ${m.describe(config)}');
  }
  b
    ..writeln()
    ..writeln('## Settings per engine')
    ..writeln();
  for (final e in engines) {
    b.writeln('- **${e.name}**: ${e.notes}');
  }
  return b.toString();
}
