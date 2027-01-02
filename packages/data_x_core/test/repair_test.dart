// Damaged databases: onCorruption, repair() and what is kept.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';

const _page = 16384;

class _Database(
  super.dir, {
  super.schemaVersion,
  super.upgrade,
  super.encryption,
  final FutureOr<CorruptionAction> Function(_Database db, DamagedDatabase damaged)? decide,
}) extends TestDatabase {
  int asked = 0;

  @override
  FutureOr<CorruptionAction> onCorruption(DamagedDatabase damaged) {
    asked++;
    return decide?.call(this, damaged) ?? super.onCorruption(damaged);
  }
}

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dx_repair');
    file = File('${dir.path}${Platform.pathSeparator}test.dx');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> fill({Encryption? encryption, int version = 1}) async {
    final db = TestDatabase(dir.path, encryption: encryption, schemaVersion: version);
    await db.open();
    await db.users.putAll([
      for (var i = 1; i <= 2000; i++) User(email: 'u$i@x.io', name: 'user $i', age: i % 50, tags: ['t${i % 3}']),
    ]);
    await db.customers.putAll([for (var i = 0; i < 20; i++) Customer(id: 'c$i', name: 'customer $i')]);
    await db.settings.put('theme', 'dark');
    await db.close();
  }

  void damage(List<int> pages) {
    final bytes = file.readAsBytesSync();
    for (final p in pages) {
      bytes[p * _page + 90] ^= 0xff;
    }
    file.writeAsBytesSync(bytes);
  }

  List<File> kept() => [
    for (final f in dir.listSync().whereType<File>())
      if (f.path.contains('.damaged-') && !f.path.endsWith('-wal')) f,
  ];

  /// Only the database, its WAL and kept files are left.
  void expectNothingElse() => expect(
    [for (final f in dir.listSync()) f.uri.pathSegments.last]
        .where((n) => n != 'test.dx' && n != 'test.dx-wal' && !n.startsWith('test.dx.damaged-')),
    isEmpty,
  );

  /// Every table answers, and the indexes agree with the records.
  void expectConsistent(TestDatabase db) {
    db.maintenance.checkIntegrity();
    final users = db.users.query().getSync();
    for (final u in users) {
      expect(u.name, 'user ${u.id}');
      expect(db.users.query().emailEqualTo(u.email).getFirstSync()!.id, u.id);
    }
    for (final age in [0, 7, 49]) {
      expect(db.users.query().ageEqualTo(age).countSync(), users.where((u) => u.age == age).length);
    }
    expect(db.users.query().tagsElementEqualTo('t1').countSync(), users.where((u) => u.tags.first == 't1').length);
  }

  test('by default open() throws and nothing changes', () async {
    await fill();
    damage([0]);
    final bytes = file.readAsBytesSync();
    final db = TestDatabase(dir.path);
    for (var i = 0; i < 2; i++) {
      await expectLater(db.open(), throwsA(isA<CorruptionException>()));
      expect(db.isOpen, isFalse);
    }
    expect(() => db.openSync(), throwsA(isA<CorruptionException>()));
    expect(file.readAsBytesSync(), bytes);
    expect(kept(), isEmpty);
  });

  test('repair in onCorruption saves everything when only the header is damaged', () async {
    await fill(version: 3);
    damage([0, 1]);
    final bytes = file.readAsBytesSync();
    late RepairReport report;
    final db = _Database(
      dir.path,
      schemaVersion: 4,
      upgrade: (db, from, to) => db.settings.put('upgraded', '$from to $to'),
      decide: (db, damaged) async {
        expect(damaged.path, file.path);
        expect(File(damaged.path).readAsBytesSync(), bytes, reason: 'the app can read the damaged file');
        report = await damaged.repair();
        return .retry;
      },
    );
    await db.open();
    expect(db.asked, 1);
    expect(report.isComplete, isTrue, reason: '$report');
    expect(report.versionLost, isFalse);
    expect(report.collections['User'], (recovered: 2000, lost: 0));
    expect(report.collections.keys, isNot(contains(startsWith('__'))));
    expect(db.users.query().countSync(), 2000);
    expectConsistent(db);
    expect(db.settings.getSync('theme'), 'dark');
    expect(db.settings.getSync('upgraded'), '3 to 4', reason: 'the stored version was saved too');
    expect(File(report.original).readAsBytesSync(), bytes, reason: 'kept as it was');
    await db.close();
    expectNothingElse();
  });

  test('any damaged page: what is left is consistent, what is lost is counted', () async {
    await fill();
    final good = file.readAsBytesSync();
    final pages = good.length ~/ _page;
    var withLoss = 0, versionLost = 0;
    // The header is damaged as well, so that every open asks.
    for (var p = 1; p < pages; p += p < 12 ? 1 : 5) {
      for (final f in dir.listSync()) {
        f.deleteSync();
      }
      file.writeAsBytesSync(good);
      damage([0, p]);
      late RepairReport report;
      final db = _Database(
        dir.path,
        decide: (db, damaged) async {
          report = await damaged.repair();
          return .retry;
        },
      );
      await db.open();
      expect(db.users.query().countSync(), 2000 - report.collections['User']!.lost, reason: 'page $p: $report');
      expectConsistent(db);
      if (report.lost > 0) withLoss++;
      if (report.versionLost) versionLost++;
      final next = await db.users.put(const User(email: 'new@x.io', name: 'user 2001'));
      expect(next.id, 2001, reason: 'the id of a lost record is not used again');
      await db.close();
    }
    expect(withLoss, greaterThan(3));
    expect(versionLost, 1);
  });

  test('damage that a query meets: repair() of the database', () async {
    await fill();
    final pages = file.lengthSync() ~/ _page;
    // A page with records of User that is not needed to open the database.
    late TestDatabase db;
    final good = file.readAsBytesSync();
    for (var p = pages - 1; ; p--) {
      file.writeAsBytesSync(good);
      damage([p]);
      db = TestDatabase(dir.path);
      await db.open();
      try {
        db.users.query().getSync();
        await db.close();
      } on CorruptionException {
        break;
      }
    }
    final watched = db.settings.watchKey('theme', fireImmediately: true).toList();
    final report = await db.repair();
    expect(await watched, ['dark'], reason: 'watch streams end');
    expect(report.lost, greaterThan(0));
    expect(report.collections['User']!.lost, report.lost, reason: '$report');
    expect(db.isOpen, isTrue);
    expect(db.users.query().countSync(), 2000 - report.lost);
    expectConsistent(db);
    expect(kept(), hasLength(1));

    // A healthy database loses nothing.
    final again = await db.repair();
    expect(again.isComplete, isTrue);
    expect(again.recovered, report.recovered);
    expectConsistent(db);
    await db.close();
    expect(kept(), hasLength(2));
    expectNothingElse();
  });

  test('.startEmpty keeps the damaged file, an empty file included', () async {
    await fill();
    damage([1, 2]); // the list of tables and its copy: repair is impossible
    final bytes = file.readAsBytesSync();
    final db = _Database(
      dir.path,
      decide: (db, damaged) async {
        final before = file.readAsBytesSync();
        await expectLater(damaged.repair(), throwsA(isA<CorruptionException>()));
        expect(file.readAsBytesSync(), before);
        return .startEmpty;
      },
    );
    await db.open();
    expect(db.users.query().countSync(), 0);
    await db.users.put(const User(email: 'a@x.io', name: 'user 1'));
    expect(kept().single.readAsBytesSync(), bytes);
    await db.close();
    await db.open();
    expect(db.asked, 1);
    await db.close();
    expectNothingElse();

    file.writeAsBytesSync([]);
    await db.open();
    expect(db.asked, 2);
    expect(db.users.query().countSync(), 0);
    await db.close();
    expect(kept(), hasLength(2), reason: 'also within the same second');
  });

  test('the list of tables is repaired from its copy', () async {
    await fill();
    damage([2]);
    late RepairReport report;
    final db = _Database(
      dir.path,
      decide: (db, damaged) async {
        report = await damaged.repair();
        return .retry;
      },
    );
    await db.open();
    expect(report.isComplete, isTrue, reason: '$report');
    expect(db.users.query().countSync(), 2000);
    expectConsistent(db);
    await db.close();
  });

  test('damagedFiles() lists what was kept, deleteDamagedFiles() removes it', () async {
    final db = _Database(dir.path, decide: (db, damaged) => .startEmpty);
    expect(await db.damagedFiles(), isEmpty);
    expect(await TestDatabase('${dir.path}/missing').damagedFiles(), isEmpty);
    for (var i = 0; i < 2; i++) {
      await fill();
      damage([0]);
      await db.open();
      await db.settings.put('k', 'v');
      await db.close();
    }
    final files = await db.damagedFiles();
    expect(files.map((f) => f.path), unorderedEquals(kept().map((f) => f.path)));
    expect(files, hasLength(2));
    // Files of another database, and the WAL of a kept one.
    final others = [File('${file.path}.damaged'), File('${dir.path}/test2.dx.damaged-20260101T000000')];
    for (final f in others) {
      f.writeAsStringSync('x');
    }
    File('${files.first.path}-wal').writeAsStringSync('x');
    expect(await db.damagedFiles(), hasLength(2));

    await db.open();
    await db.deleteDamagedFiles(); // also while it is open
    expect(await db.damagedFiles(), isEmpty);
    expect(db.settings.getSync('k'), 'v');
    await db.close();
    for (final f in others) {
      f.deleteSync();
    }
    expectNothingElse();
    expect(dir.listSync().where((f) => f.path.contains('damaged')), isEmpty);
  });

  test('damagedFiles() are ordered by age', () async {
    await fill();
    const ages = ['20260101T000000', '20260101T000000-2', '20260101T000000-10', '20260101T000001'];
    for (final age in ages.reversed) {
      File('${file.path}.damaged-$age').writeAsStringSync('');
    }
    final files = await TestDatabase(dir.path).damagedFiles();
    expect(files.map((f) => f.path.split('.damaged-').last), ages);
  });

  test('a file that lost its end is reported by open()', () async {
    await fill();
    final bytes = file.readAsBytesSync();
    file.writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
    await expectLater(TestDatabase(dir.path).open(), throwsA(isA<CorruptionException>()));
    late RepairReport report;
    final db = _Database(
      dir.path,
      decide: (db, damaged) async {
        report = await damaged.repair();
        return .retry;
      },
    );
    await db.open();
    expect(report.lost, greaterThan(0));
    expect(db.users.query().countSync(), report.collections['User']!.recovered);
    expectConsistent(db);
    await db.close();
  });

  test('.startEmpty after a repair that saved too little', () async {
    await fill();
    damage([0]);
    final db = _Database(
      dir.path,
      decide: (db, damaged) async {
        await damaged.repair();
        return .startEmpty;
      },
    );
    await db.open();
    expect(db.users.query().countSync(), 0);
    await db.close();
    expect(kept(), hasLength(2), reason: 'the damaged and the repaired one');
  });

  test('.retry without a repair fails, and does not ask for ever', () async {
    await fill();
    damage([0]);
    final db = _Database(dir.path, decide: (db, damaged) => .retry);
    await expectLater(db.open(), throwsA(isA<CorruptionException>()));
    expect(db.asked, 1);
    // The app may put a good file there itself.
    final other = _Database(
      dir.path,
      decide: (db, damaged) {
        damage([0]); // flips the byte back
        return .retry;
      },
    );
    await other.open();
    expect(other.users.query().countSync(), 2000);
    await other.close();
  });

  test('inside onCorruption the database cannot be opened, closed or used', () async {
    await fill();
    damage([0]);
    late DamagedDatabase late_;
    final db = _Database(
      dir.path,
      decide: (db, damaged) async {
        late_ = damaged;
        await expectLater(db.open(), throwsStateError);
        await expectLater(db.close(), throwsStateError);
        expect(() => db.users.query().getSync(), throwsStateError);
        return .startEmpty;
      },
    );
    await db.open();
    await db.settings.put('k', 'v');
    await expectLater(late_.repair(), throwsStateError, reason: 'the database is open by now');
    expect(db.settings.getSync('k'), 'v');
    await db.close();
  });

  test('an error in onCorruption fails the open', () async {
    await fill();
    damage([0]);
    final db = _Database(dir.path, decide: (db, damaged) => throw const FormatException('app'));
    await expectLater(db.open(), throwsFormatException);
    expect(db.isOpen, isFalse);
    expect(kept(), isEmpty);
  });

  test('openSync asks too, but cannot wait', () async {
    await fill();
    damage([0]);
    final waits = _Database(dir.path, decide: (db, damaged) async => .startEmpty);
    expect(waits.openSync, throwsStateError);
    final db = _Database(dir.path, decide: (db, damaged) => .startEmpty);
    db.openSync();
    expect(db.users.query().countSync(), 0);
    expect(kept(), hasLength(1));
    await db.close();
  });

  test('a wrong key and a newer version are not damage', () async {
    final key = EncryptionKey.raw(Uint8List.fromList(List.filled(32, 1)));
    await fill(encryption: .key(() => key), version: 5);
    FutureOr<CorruptionAction> never(_, _) => fail('asked');
    final wrong = _Database(dir.path, decide: never, encryption: .key(() => EncryptionKey.raw(Uint8List(32))));
    await expectLater(wrong.open(), throwsA(isA<WrongKeyException>()));
    final none = _Database(dir.path, decide: never);
    await expectLater(none.open(), throwsA(isA<KeyRequiredException>()));
    final old = _Database(dir.path, decide: never, encryption: .key(() => key));
    await expectLater(old.open(), throwsA(isA<UnsupportedVersionException>()));
  });

  test('an encrypted database is repaired with its key', () async {
    for (final key in [
      EncryptionKey.raw(Uint8List.fromList(List.filled(32, 1))),
      const EncryptionKey.passphrase('correct horse'),
    ]) {
      if (file.existsSync()) file.deleteSync();
      await fill(encryption: .key(() => key));
      damage([1]);
      final db = _Database(
        dir.path,
        encryption: .key(() => key),
        decide: (db, damaged) async => (await damaged.repair()).isComplete ? .retry : .fail,
      );
      await db.open();
      expectConsistent(db);
      await db.close();
      expect(String.fromCharCodes(file.readAsBytesSync()), isNot(contains('user 1')));
    }
  });

  test('two objects open a damaged database at the same time', () async {
    await fill();
    damage([0]);
    final gate = Completer<void>();
    final slow = _Database(
      dir.path,
      decide: (db, damaged) async {
        await gate.future;
        return .startEmpty;
      },
    );
    final opening = slow.open();
    final fast = _Database(dir.path, decide: (db, damaged) => .startEmpty);
    await fast.open();
    await fast.settings.put('from', 'fast');
    gate.complete();
    await opening;
    expect(slow.settings.getSync('from'), 'fast', reason: 'the new database is not set aside');
    expect(kept(), hasLength(1));
    await fast.close();
    await slow.close();
  });
}
