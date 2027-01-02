// A new unique index over records that already hold duplicates: `onUpgrade`
// gets to remove them before the index becomes unique.
import 'dart:io';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart' show TestDatabase, User;
import 'support/database_v2.dart' show TestDatabaseV2;
import 'support/database_v3.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dx_unique'));
  tearDown(() => dir.deleteSync(recursive: true));

  const users = [
    User(email: 'a@x.io', name: 'Same', age: 1),
    User(email: 'b@x.io', name: 'Same', age: 2),
    User(email: 'c@x.io', name: 'Other', age: 3),
  ];

  /// Version 1: `name` has no index, or (with [indexed]) a normal one.
  Future<void> version1({bool indexed = false}) async {
    final db = TestDatabase(dir.path)..openSync();
    db.users.putAllSync(users);
    await db.close();
    if (!indexed) return;
    final v2 = TestDatabaseV2(dir.path)..openSync();
    expect(v2.users.query().nameEqualTo('Same').countSync(), 2);
    await v2.close();
  }

  /// Keeps the first of the users called 'Same', found through the new index.
  void removeDuplicates(TestDatabaseV3 db) {
    final same = db.users.query().nameEqualTo('Same').getSync();
    expect(same.map((u) => u.id), [1, 2]);
    db.users.deleteAllSync([2]);
    expect(db.users.query().nameEqualTo('Same').countSync(), 1);
  }

  void expectUnique(TestDatabaseV3 db) {
    expect(db.users.query().nameEqualTo('Same').getSync().single.email, 'a@x.io');
    expect(db.users.query().nameEqualTo('Other').getSync().single.id, 3);
    expect(() => db.users.putSync(const User(email: 'd@x.io', name: 'Same')), throwsA(isA<UniqueViolationException>()));
    expect(
      () => db.users.putSync(const User(email: 'c@x.io', name: 'New')),
      throwsA(isA<UniqueViolationException>()),
      reason: 'the index that was unique before still is',
    );
    db.users.putSync(db.users.query().getByIdSync(3)!.copyWith(name: 'Renamed'));
    expect(db.users.query().nameEqualTo('Other').countSync(), 0);
    expect(db.users.query().nameEqualTo('Renamed').countSync(), 1);
    expect(db.maintenance.checkIntegrity().records, greaterThan(0));
  }

  for (final indexed in [false, true]) {
    test('onUpgrade removes the duplicates first (${indexed ? 'index becomes unique' : 'new index'})', () async {
      await version1(indexed: indexed);
      var runs = 0;
      final db = TestDatabaseV3(
        dir.path,
        upgrade: (db) async {
          runs++;
          await Future<void>.delayed(Duration.zero);
          removeDuplicates(db);
        },
      );
      await db.open();
      expect($dxOf(db).version, 2);
      expectUnique(db);
      await db.close();
      await db.open();
      expect(runs, 1);
      expect(db.users.query().nameEqualTo('Renamed').countSync(), 1);
      await db.close();
    });
  }

  test('openSync does the same', () async {
    await version1();
    final db = TestDatabaseV3(dir.path, upgrade: removeDuplicates)..openSync();
    expectUnique(db);
    await db.close();
  });

  test('duplicates left behind fail the upgrade and change nothing', () async {
    await version1(indexed: true);
    var runs = 0;
    final db = TestDatabaseV3(
      dir.path,
      upgrade: (db) {
        runs++;
        db.users.deleteAllSync([3]); // the wrong one
      },
    );
    await expectLater(db.open(), throwsA(isA<UniqueViolationException>()));
    expect(db.openSync, throwsA(isA<UniqueViolationException>()));
    expect(runs, 2);

    final old = TestDatabaseV2(dir.path)..openSync();
    expect($dxOf(old).version, 1);
    expect(old.users.query().countSync(), 3);
    expect(old.users.query().nameEqualTo('Same').countSync(), 2, reason: 'the old index is untouched');
    await old.close();

    final fixed = TestDatabaseV3(dir.path, upgrade: removeDuplicates)..openSync();
    expectUnique(fixed);
    await fixed.close();
  });

  test('without a higher version there is nothing to clean up in', () async {
    await version1();
    final db = TestDatabaseV3(dir.path, schemaVersion: 1);
    await expectLater(db.open(), throwsA(isA<UniqueViolationException>()));
    final old = TestDatabase(dir.path)..openSync();
    expect(old.users.query().countSync(), 3);
    await old.close();
  });
}
