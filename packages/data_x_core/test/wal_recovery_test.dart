// Damage in the write-ahead log: what onWalRecovery is told, and when.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';

const _walHeader = 48;
const _frameHeader = 32;
const _frame = _frameHeader + 16384;
const _commits = 20;

class _Database(
  super.dir, {
  super.schemaVersion,
  super.upgrade,
  super.encryption,
  final void Function(_Database db, WalRecoveryReport report)? told,
}) extends TestDatabase {
  final List<WalRecoveryReport> reports = [];

  @override
  void onWalRecovery(WalRecoveryReport report) {
    reports.add(report);
    told?.call(this, report);
  }
}

void main() {
  late Directory dir;
  late File file, wal;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dx_wal');
    file = File('${dir.path}${Platform.pathSeparator}test.dx');
    wal = File('${file.path}-wal');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Leaves the files of an app that was killed after [_commits] commits, with
  /// [damage] done to its WAL.
  Future<void> crashed(void Function(Uint8List wal, int frames) damage, {Encryption? encryption}) async {
    final db = TestDatabase(dir.path, encryption: encryption);
    await db.open();
    await db.settings.put('n', 0);
    await db.close();
    final main = file.readAsBytesSync();
    await db.open();
    for (var n = 1; n <= _commits; n++) {
      await db.settings.put('n', n);
    }
    final bytes = wal.readAsBytesSync();
    await db.close();
    damage(bytes, (bytes.length - _walHeader) ~/ _frame);
    file.writeAsBytesSync(main);
    wal.writeAsBytesSync(bytes);
  }

  /// Newer frames of the same page follow, so nothing is lost.
  void harmless(Uint8List wal, int frames) => wal[_walHeader + _frame * (frames ~/ 2) + _frameHeader + 5000] ^= 0xff;

  /// Nothing tells which page this frame held.
  void harmful(Uint8List wal, int frames) {
    final at = _walHeader + _frame * (frames ~/ 2);
    wal.fillRange(at, at + _frameHeader, 0);
  }

  for (final encryption in [null, Encryption.key(() => EncryptionKey.raw(Uint8List(32)))]) {
    final kind = encryption == null ? 'plain' : 'encrypted';

    test('everything recovered: told once, no copy ($kind)', () async {
      await crashed(harmless, encryption: encryption);
      final db = _Database(dir.path, encryption: encryption);
      await db.open();
      expect(db.settings.getSync('n'), _commits);
      expect(db.reports.single.lostCommits, 0);
      expect(db.reports.single.original, isNull);
      expect(await db.damagedFiles(), isEmpty);
      await db.close();
      await db.open();
      expect(db.reports, hasLength(1));
      await db.close();
    });

    test('commits lost: how many, and where the copy is ($kind)', () async {
      await crashed(harmful, encryption: encryption);
      final bytes = (file.readAsBytesSync(), wal.readAsBytesSync());
      final db = _Database(dir.path, encryption: encryption);
      await db.open();
      final report = db.reports.single;
      final n = db.settings.getSync('n')! as int;
      expect(n, inExclusiveRange(0, _commits));
      expect(report.lostCommits, _commits - n);
      expect((await db.damagedFiles()).single.path, report.original);
      expect(File(report.original!).readAsBytesSync(), bytes.$1);
      expect(File('${report.original}-wal').readAsBytesSync(), bytes.$2);
      await db.close();
    });
  }

  test('not called for an intact WAL or one cut short by a crash', () async {
    await crashed((_, _) {});
    final db = _Database(dir.path);
    await db.open();
    expect(db.settings.getSync('n'), _commits);
    await db.close();
    await crashed((wal, frames) => harmful(Uint8List.sublistView(wal, _frame * (frames - 1)), 0));
    await db.open();
    expect(db.settings.getSync('n'), _commits - 1);
    await db.close();
    expect(db.reports, isEmpty);
  });

  test('the database can be used inside, and open() does not wait', () async {
    await crashed(harmful);
    final go = Completer<void>(), done = Completer<void>();
    final db = _Database(
      dir.path,
      told: (db, report) async {
        expect(db.isOpen, isTrue);
        db.settings.putSync('lost', report.lostCommits);
        await go.future;
        await db.settings.put('later', true);
        done.complete();
      },
    );
    await db.open();
    expect(db.settings.getSync('lost'), greaterThan(0));
    expect(db.settings.getSync('later'), isNull);
    go.complete();
    await done.future;
    expect(db.settings.getSync('later'), isTrue);
    await db.close();
  });

  test('an error inside is uncaught, the database stays open', () async {
    await crashed(harmful);
    final errors = <Object>[];
    final db = _Database(dir.path, told: (_, _) => throw const FormatException('app'));
    final opened = Completer<void>();
    runZonedGuarded(() => db.open().then((_) => opened.complete()), (e, _) => errors.add(e));
    await opened.future;
    expect(errors, [isA<FormatException>()]);
    expect(db.isOpen, isTrue);
    await db.close();
  });

  test('openSync tells it too', () async {
    await crashed(harmful);
    final db = _Database(dir.path)..openSync();
    expect(db.reports, hasLength(1));
    await db.close();
  });

  test('told after an open that failed later on', () async {
    await crashed(harmful);
    var fail = true;
    final db = _Database(
      dir.path,
      schemaVersion: 2,
      upgrade: (_, _, _) {
        if (fail) throw const FormatException('upgrade');
      },
    );
    await expectLater(db.open(), throwsFormatException);
    expect(db.reports, isEmpty, reason: 'not open yet');
    fail = false;
    await db.open();
    expect(db.reports.single.lostCommits, greaterThan(0));
    await db.close();
  });

  test('without an override a warning is printed', () async {
    await crashed(harmful);
    final lines = <String>[];
    await runZoned(() async {
      final db = TestDatabase(dir.path);
      await db.open();
      await db.close();
    }, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => lines.add(line)));
    expect(lines.single, allOf(contains('write-ahead log of test'), contains('.damaged-'), contains('onWalRecovery')));
  });

  test('a backup whose WAL lost commits is refused and nothing is left behind', () async {
    await crashed(harmful);
    final backup = '${dir.path}/backup.dx';
    file.renameSync(backup);
    wal.renameSync('$backup-wal');
    final db = _Database(dir.path);
    await db.open();
    await db.settings.put('n', 'mine');
    await expectLater(db.restoreFrom(backup), throwsA(isA<CorruptionException>()));
    expect(db.settings.getSync('n'), 'mine');
    await db.close();
    expect(
      {for (final f in dir.listSync()) f.uri.pathSegments.last},
      {'backup.dx', 'backup.dx-wal', 'test.dx', 'test.dx-wal'},
    );
  });
}
