import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:data_x_core/data_x_core.dart';
import 'package:data_x_core/src/native/native.dart' show NativeDatabase;
import 'package:test/test.dart';

import 'support/database.dart';

Future<void> pump() => Future<void>.delayed(const Duration(milliseconds: 5));

/// `update`, `putIfAbsent`, `watchById` and the durability of single writes.
void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_by_id');
    db = TestDatabase(dir.path);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  const ada = User(id: 1, email: 'ada@x.io', name: 'Ada', age: 0, tags: ['math']);

  group('update', () {
    test('changes the stored entity, not an older copy', () async {
      await db.users.put(ada);
      final old = db.users.query().getByIdSync(1)!;
      await db.users.put(old.copyWith(name: 'Ada L.'));
      final stored = await db.users.update(1, (u) => u.copyWith(age: 36));
      expect((stored!.name, stored.age), ('Ada L.', 36));
      final read = db.users.query().getByIdSync(1)!;
      expect((read.name, read.age, read.email), ('Ada L.', 36, 'ada@x.io'));
      expect(db.users.updateSync(1, (u) => u.copyWith(age: u.age! + 1))!.age, 37);
    });

    test('changes made at the same time are all kept, also from another isolate', () async {
      await db.users.put(ada);
      await Future.wait([for (var i = 0; i < 50; i++) db.users.update(1, (u) => u.copyWith(age: u.age! + 1))]);
      expect(db.users.query().getByIdSync(1)!.age, 50);
      // Enough work each that the isolates overlap however late one starts.
      await Future.wait([for (var i = 0; i < 4; i++) Isolate.run(_incrementTask(dir.path, 500))]);
      expect(db.users.query().getByIdSync(1)!.age, 2050);
    });

    test('a missing entity gives null and calls nothing', () async {
      var called = false;
      User change(User u) {
        called = true;
        return u;
      }

      expect(await db.users.update(7, change), isNull);
      expect(db.users.updateSync(7, change), isNull);
      expect(called, isFalse);
      expect(db.users.query().countSync(), 0);
    });

    test('indexes follow, and an error keeps the old entity', () async {
      await db.users.putAll([ada, const User(id: 2, email: 'alan@x.io', name: 'Alan')]);
      await db.users.update(1, (u) => u.copyWith(email: 'new@x.io'));
      expect(db.users.query().emailEqualTo('ada@x.io').countSync(), 0);
      expect(db.users.query().emailEqualTo('new@x.io').getFirstSync()!.id, 1);

      await expectLater(
        db.users.update(1, (u) => u.copyWith(email: 'alan@x.io')),
        throwsA(isA<UniqueViolationException>()),
      );
      await expectLater(db.users.update(1, (u) => throw StateError('no')), throwsStateError);
      await expectLater(db.users.update(1, (u) => u.copyWith(id: 3)), throwsArgumentError);
      expect(() => db.users.updateSync(1, (u) => u.copyWith(id: 0)), throwsArgumentError);
      expect(db.users.query().getByIdSync(1)!.email, 'new@x.io');
      expect(db.users.query().countSync(), 2);
    });

    test('joins a running transaction; String ids', () async {
      await db.customers.put(const Customer(id: 'c1', name: 'One'));
      await expectLater(
        db.write(() async {
          await db.customers.update('c1', (c) => c.copyWith(name: 'Two'));
          expect(db.customers.query().getByIdSync('c1')!.name, 'Two');
          throw StateError('roll back');
        }),
        throwsStateError,
      );
      expect(db.customers.query().getByIdSync('c1')!.name, 'One');
    });
  });

  group('putIfAbsent', () {
    test('stores once and keeps the first', () async {
      final results = await Future.wait([
        for (var i = 0; i < 10; i++) db.customers.putIfAbsent(Customer(id: 'm1', name: 'try $i')),
      ]);
      expect(results, [true, for (var i = 0; i < 9; i++) false]);
      expect(db.customers.query().getByIdSync('m1')!.name, 'try 0');
      expect(db.customers.putIfAbsentSync(const Customer(id: 'm1', name: 'late')), isFalse);
      expect(db.customers.putIfAbsentSync(const Customer(id: 'm2', name: 'second')), isTrue);
    });

    test('exactly one isolate wins', () async {
      final won = await Future.wait([for (var i = 0; i < 4; i++) Isolate.run(_claimTask(dir.path, 100))]);
      expect(won.reduce((a, b) => a + b), 100);
      expect(db.customers.query().countSync(), 100);
    });

    test('sees a delete issued just before', () async {
      await db.customers.put(const Customer(id: 'm1', name: 'old'));
      final deleting = db.customers.delete('m1');
      expect(await db.customers.putIfAbsent(const Customer(id: 'm1', name: 'new')), isTrue);
      expect(await deleting, isTrue);
      expect(db.customers.query().getByIdSync('m1')!.name, 'new');
    });

    test('int ids: explicit ones work, 0 is refused, other ids stay unique', () async {
      expect(await db.users.putIfAbsent(ada), isTrue);
      expect(await db.users.putIfAbsent(ada.copyWith(email: 'x@x.io')), isFalse);
      await expectLater(db.users.putIfAbsent(ada.copyWith(id: 0)), throwsArgumentError);
      expect(() => db.users.putIfAbsentSync(ada.copyWith(id: 0)), throwsArgumentError);
      await expectLater(db.users.putIfAbsent(ada.copyWith(id: 2)), throwsA(isA<UniqueViolationException>()));
      expect(db.users.query().countSync(), 1);
    });

    test('an entity and what depends on it, counted once', () async {
      var counted = 0;
      Future<void> play() => db.write(() async {
        if (await db.customers.putIfAbsent(const Customer(id: 'match', name: 'final'))) counted++;
      });
      await Future.wait([play(), play(), play()]);
      expect(counted, 1);
    });
  });

  group('watchById', () {
    test('emits only when that entity was written or deleted', () async {
      await db.users.put(ada);
      final seen = <String?>[], later = <String?>[];
      final subs = [
        db.users.query().watchById(1).listen((u) => seen.add(u?.name)),
        db.users.query().watchById(1, fireImmediately: false).listen((u) => later.add(u?.name)),
      ];
      await pump();
      await db.users.put(const User(email: 'auto@x.io', name: 'Auto')); // an id the engine assigns
      await db.users.putAll(const [User(id: 50, email: 'b@x.io', name: 'B')]);
      await db.write(() => db.users.put(const User(email: 'auto2@x.io', name: 'Auto 2')));
      await db.users.delete(50);
      await db.teams.put(const Team(id: 1, title: 'same id, other table'));
      await pump();
      expect(seen, ['Ada'], reason: 'other entities do not count');

      await db.users.update(1, (u) => u.copyWith(name: 'Ada L.'));
      await pump();
      await db.users.delete(1);
      await pump();
      await db.users.put(ada);
      await pump();
      await db.users.deleteAll();
      await pump();
      for (final s in subs) {
        await s.cancel();
      }
      expect(later, ['Ada L.', null, 'Ada', null]);
      expect(seen, ['Ada', ...later]);
    });

    test('sees an entity appear under the id the engine assigns', () async {
      final seen = <String?>[];
      final sub = db.users.query().watchById(1).listen((u) => seen.add(u?.name));
      await pump();
      final stored = await db.users.put(ada.copyWith(id: 0));
      await pump();
      await sub.cancel();
      expect(stored.id, 1);
      expect(seen, [null, 'Ada']);
    });

    test('with includes; String ids', () async {
      await db.customers.put(const Customer(id: 'c1', name: 'One'));
      await db.invoices.put(const Invoice(customerId: 'c1', total: 5));
      final c = await db.customers.query().includeInvoices().watchById('c1').first;
      expect(c!.invoices.single.total, 5);
    });
  });

  test('queries still hear about entities with assigned ids', () async {
    final changes = <Set<Object>?>[];
    final sub = $dxOf(db).changes.where((c) => c.collection == 'User').listen((c) => changes.add(c.keys));
    await db.users.put(const User(email: 'a@x.io', name: 'A'));
    await db.users.putAll(const [User(email: 'b@x.io', name: 'B'), User(id: 9, email: 'c@x.io', name: 'C')]);
    await db.users.deleteAll();
    await pump();
    await sub.cancel();
    expect(changes, [
      {1},
      {2, 9},
      null,
    ]);
  });

  group('durability of one write', () {
    // A second handle to the same engine reads its fsync counter.
    Future<int> syncs(TestDatabase db, FutureOr<void> Function() action) async {
      final native = NativeDatabase.open(db.pathIn(db.dir), create: false, durability: db.durability);
      try {
        final before = native.walSyncs;
        await action();
        return native.walSyncs - before;
      } finally {
        native.closeSync();
      }
    }

    void put() => db.users.putSync(const User(email: 'a@x.io', name: 'A'));
    void clear() => db.users.deleteAllSync();

    test('.full syncs in a .normal database, and only then', () async {
      expect(await syncs(db, () => db.write(put)), 0);
      clear();
      expect(await syncs(db, () => db.write(put, durability: .normal)), 0);
      clear();
      expect(await syncs(db, () => db.write(put, durability: .full)), 1);
      clear();
      expect(await syncs(db, () => db.writeSync(put)), 0);
      clear();
      expect(await syncs(db, () => db.writeSync(put, durability: .full)), 1);
      clear();
      expect(await syncs(db, () => db.write(put)), 0, reason: 'the next write is a normal one again');
    });

    test('.full inside a transaction applies to its commit', () async {
      expect(
        await syncs(
          db,
          () => db.write(() async {
            await db.write(put, durability: .full);
            await db.settings.put('k', 1);
          }),
        ),
        1,
      );
      clear();
      expect(await syncs(db, () => db.writeSync(() => db.writeSync(put, durability: .full))), 1);
    });

    test('a failed transaction does not sync', () async {
      expect(
        await syncs(
          db,
          () => expectLater(
            db.write(() {
              put();
              throw StateError('no');
            }, durability: .full),
            throwsStateError,
          ),
        ),
        0,
      );
      expect(db.users.query().countSync(), 0);
    });

    test('.normal does not weaken a .full database', () async {
      await db.close();
      db = TestDatabase(dir.path, durability: .full);
      await db.open();
      expect(await syncs(db, () => db.write(put, durability: .normal)), 1);
      clear();
      expect(await syncs(db, () => db.writeSync(put, durability: .normal)), 1);
    });

    test('.full inside onUpgrade applies to the upgrade', () async {
      await db.close();
      int? done;
      db = TestDatabase(
        dir.path,
        schemaVersion: 2,
        upgrade: (db, _, _) => db.write(() => db.settings.put('upgraded', true), durability: .full),
      );
      final other = NativeDatabase.open(db.pathIn(dir.path), create: false, durability: .normal);
      final before = other.walSyncs;
      await db.open();
      done = other.walSyncs - before;
      other.closeSync();
      expect(done, 1);
      expect(db.settings.getSync('upgraded'), isTrue);
    });
  });
}

// Top-level: a closure made in a test would capture objects that cannot be sent.
Future<void> Function() _incrementTask(String dir, int times) => () async {
  final db = TestDatabase(dir);
  await db.open();
  for (var i = 0; i < times; i++) {
    await db.users.update(1, (u) => u.copyWith(age: u.age! + 1));
  }
  await db.close();
};

Future<int> Function() _claimTask(String dir, int count) => () async {
  final db = TestDatabase(dir);
  await db.open();
  var won = 0;
  for (var i = 0; i < count; i++) {
    if (await db.customers.putIfAbsent(Customer(id: 'm$i', name: 'x'))) won++;
  }
  await db.close();
  return won;
};
