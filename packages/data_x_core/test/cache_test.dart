import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:test/test.dart';

import 'support/database.dart';

/// The object cache must never return anything but the committed data: every
/// test reads through the cache and checks against what was written.
void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_cache');
    db = TestDatabase(dir.path);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  /// Reads in a later event-loop turn (a new read snapshot).
  Future<void> nextTurn() => Future<void>.delayed(Duration.zero);

  test('immutable entities are shared, mutable ones are not', () async {
    final m = db.members.putSync(const Member(teamId: 1, nick: 'ada'));
    final a = db.members.query().getByIdSync(m.id);
    await nextTurn();
    expect(identical(db.members.query().getByIdSync(m.id), a), isTrue, reason: 'served from the cache');

    final u = db.users.putSync(const User(name: 'Bob', email: 'b@x.io', tags: ['x']));
    final first = db.users.query().getByIdSync(u.id)!;
    expect(() => first.tags.add('changed'), returnsNormally, reason: 'a growable list of its own');
    await nextTurn();
    final second = db.users.query().getByIdSync(u.id)!;
    expect(identical(first, second), isFalse, reason: 'entities with lists are never shared');
    expect(second.tags, ['x']);
  });

  test('own writes are visible at once: put, update, delete, deleteAll', () async {
    final stored = db.members.putAllSync([for (var i = 0; i < 20; i++) Member(teamId: i % 3, nick: 'n$i')]);
    final ids = [for (final m in stored) m.id];
    expect(db.members.query().getByIdsSync(ids).map((m) => m!.nick), [for (var i = 0; i < 20; i++) 'n$i']);

    db.members.putSync(stored[3].copyWith(nick: 'changed'));
    expect(db.members.query().getByIdSync(ids[3])!.nick, 'changed');
    await db.members.put(stored[4].copyWith(nick: 'async'));
    expect(db.members.query().getByIdSync(ids[4])!.nick, 'async');

    expect(db.members.deleteSync(ids[5]), isTrue);
    expect(db.members.query().getByIdSync(ids[5]), isNull);
    expect(db.members.query().getByIdsSync([ids[5], ids[6]]).map((m) => m?.nick), [null, 'n6']);

    expect(db.members.deleteAllSync([ids[6], ids[7]]), 2);
    expect(db.members.query().getByIdSync(ids[6]), isNull);
    expect(db.members.query().getSync().length, 17);

    expect(db.members.query().teamIdEqualTo(1).deleteAllSync(), greaterThan(0));
    expect(db.members.query().teamIdEqualTo(1).getSync(), isEmpty);
    expect(db.members.query().getByIdSync(ids[1]), isNull);

    expect(db.members.deleteAllSync(), greaterThan(0));
    expect(db.members.query().getByIdSync(ids[0]), isNull);
    expect(db.members.query().getSync(), isEmpty);
  });

  test('inserts with assigned ids leave other cached entities alone, stale ones never', () async {
    final a = db.members.putSync(const Member(teamId: 1, nick: 'a'));
    final cached = db.members.query().getByIdSync(a.id);
    final b = db.members.putSync(const Member(teamId: 1, nick: 'b'));
    expect(identical(db.members.query().getByIdSync(a.id), cached), isTrue, reason: 'precise invalidation');
    expect(db.members.query().getByIdSync(b.id)!.nick, 'b');
    // An explicit id below the sequence: the record replaces whatever is cached.
    db.members.putSync(Member(id: a.id, teamId: 2, nick: 'replaced'));
    expect(db.members.query().getByIdSync(a.id)!.nick, 'replaced');
  });

  test('index queries follow changes of the indexed field', () async {
    final invoices = db.invoices.putAllSync([
      for (var i = 0; i < 10; i++) Invoice(customerId: 'c', total: i.toDouble()),
    ]);
    expect(db.invoices.query().totalGreaterThan(7).getSync().map((x) => x.total), [8, 9]);
    db.invoices.putSync(invoices[2].copyWith(total: 100));
    expect(db.invoices.query().totalGreaterThan(7).getSync().map((x) => x.total), [8, 9, 100]);
    expect(db.invoices.query().totalBetween(1, 3).getSync().map((x) => x.total), [1, 3]);
    final moved = db.members.putSync(const Member(teamId: 1, nick: 'm'));
    expect(db.members.query().teamIdEqualTo(1).getSync().single.nick, 'm');
    db.members.putSync(moved.copyWith(teamId: 2));
    expect(db.members.query().teamIdEqualTo(1).getSync(), isEmpty);
    expect(db.members.query().teamIdEqualTo(2).getSync().single.nick, 'm');
  });

  test('write transactions: uncommitted data stays out, rollback leaves the committed state', () async {
    final m = db.members.putSync(const Member(teamId: 1, nick: 'committed'));
    db.members.query().getByIdSync(m.id); // cached
    await expectLater(
      db.write(() async {
        await db.members.put(m.copyWith(nick: 'inside'));
        expect(db.members.query().getByIdSync(m.id)!.nick, 'inside', reason: 'the transaction sees its write');
        throw StateError('rollback');
      }),
      throwsStateError,
    );
    expect(db.members.query().getByIdSync(m.id)!.nick, 'committed');

    db.writeSync(() {
      db.members.putSync(m.copyWith(nick: 'sync'));
      expect(db.members.query().getByIdSync(m.id)!.nick, 'sync');
    });
    expect(db.members.query().getByIdSync(m.id)!.nick, 'sync');

    await db.write(() async {
      final created = await db.members.put(const Member(teamId: 9, nick: 'new'));
      await db.members.put(m.copyWith(nick: 'async txn'));
      expect(db.members.query().getByIdSync(created.id)!.nick, 'new');
    });
    expect(db.members.query().getByIdSync(m.id)!.nick, 'async txn');
    expect(db.members.query().teamIdEqualTo(9).getSync().single.nick, 'new');
  });

  test('commits of another handle are seen, even next to an empty commit of ours', () async {
    final other = TestDatabase(dir.path);
    await other.open();
    final m = db.members.putSync(const Member(teamId: 1, nick: 'mine'));
    db.members.query().getByIdSync(m.id); // cached at this state
    await nextTurn();

    other.members.putSync(m.copyWith(nick: 'theirs'));
    // Our commit changes nothing (deleting a missing id): it must not hide theirs.
    expect(db.members.deleteSync(999999), isFalse);
    expect(db.members.query().getByIdSync(m.id)!.nick, 'theirs');

    other.members.putSync(m.copyWith(nick: 'theirs again'));
    db.members.putSync(const Member(teamId: 5, nick: 'another of ours'));
    expect(db.members.query().getByIdSync(m.id)!.nick, 'theirs again', reason: 'our commit came after theirs');

    other.addresses.putSync('home', const Address('Oslo'));
    expect(db.addresses.getSync('home')!.city, 'Oslo');
    await nextTurn();
    other.addresses.putSync('home', const Address('Bergen'));
    await nextTurn();
    expect(db.addresses.getSync('home')!.city, 'Bergen');
    await other.close();
  });

  test('commits of another isolate are seen', () async {
    final m = db.members.putSync(const Member(teamId: 1, nick: 'before'));
    expect(db.members.query().getByIdSync(m.id)!.nick, 'before');
    await Isolate.run(_renameInIsolate(dir.path, m.id));
    expect(db.members.query().getByIdSync(m.id)!.nick, 'from isolate');
  });

  test('queued async writes: reads before completion see the committed state', () async {
    final m = db.members.putSync(const Member(teamId: 1, nick: 'v0'));
    final big = db.invoices.putAll([for (var i = 0; i < 5000; i++) Invoice(customerId: 'c', total: i.toDouble())]);
    final f = db.members.put(m.copyWith(nick: 'v1')); // queued behind the big batch
    final during = db.members.query().getByIdSync(m.id)!.nick;
    expect(during, anyOf('v0', 'v1'));
    await Future.wait([big, f]);
    expect(db.members.query().getByIdSync(m.id)!.nick, 'v1');
  });

  test('boxes: scalars and value classes are cached, lists and maps are not', () async {
    final box = db.settings;
    box.putSync('n', 1);
    box.putSync('none', null);
    box.putSync('list', [1, 2]);
    expect(box.getSync('n'), 1);
    expect(box.containsKeySync('none'), isTrue);
    expect(box.getSync('none'), isNull);
    expect(box.containsKeySync('missing'), isFalse);
    (box.getSync('list') as List).add(3);
    await nextTurn();
    expect(box.getSync('list'), [1, 2], reason: 'a mutable value is decoded per read');
    expect(box.getByKeysSync(['n', 'none', 'missing', 'list']), {
      'n': 1,
      'none': null,
      'list': [1, 2],
    });
    box.putSync('n', 2);
    box.deleteSync('none');
    expect(box.getByKeysSync(['n', 'none']), {'n': 2});
    expect(box.valuesSync(), [
      [1, 2],
      2,
    ]);

    db.addresses.putSync('a', const Address('Rome'));
    final first = db.addresses.getSync('a');
    await nextTurn();
    expect(identical(db.addresses.getSync('a'), first), isTrue);
    db.addresses.putSync('a', const Address('Milan'));
    expect(db.addresses.getSync('a')!.city, 'Milan');
    expect(db.addresses.entriesSync().single.value.city, 'Milan');
    db.addresses.deleteAllSync();
    expect(db.addresses.getSync('a'), isNull);
  });

  test('releaseMemory empties the cache', () async {
    final m = db.members.putSync(const Member(teamId: 1, nick: 'x'));
    final a = db.members.query().getByIdSync(m.id);
    db.maintenance.releaseMemory();
    await nextTurn();
    final b = db.members.query().getByIdSync(m.id);
    expect(identical(a, b), isFalse);
    expect(b!.nick, 'x');
  });

  test('randomized: two handles, every read matches a model', () async {
    final other = TestDatabase(dir.path);
    await other.open();
    final random = Random(42);
    final model = <int, String>{}; // member id → nick
    final boxModel = <String, int>{};
    final handles = [db, other];
    for (var step = 0; step < 3000; step++) {
      final h = handles[random.nextInt(2)];
      final id = 1 + random.nextInt(60);
      final key = 'k${random.nextInt(40)}';
      switch (random.nextInt(12)) {
        case 0 || 1 || 2:
          final nick = 's$step';
          h.members.putSync(Member(id: id, teamId: id % 4, nick: nick));
          model[id] = nick;
        case 3:
          final nick = 'a$step';
          await h.members.put(Member(id: id, teamId: id % 4, nick: nick));
          model[id] = nick;
        case 4:
          h.members.deleteSync(id);
          model.remove(id);
        case 5:
          // A transaction that rolls back half of the time.
          final nick = 't$step';
          final commit = random.nextBool();
          try {
            h.writeSync(() {
              h.members.putSync(Member(id: id, teamId: id % 4, nick: nick));
              h.settings.putSync(key, step);
              if (!commit) throw const FormatException('rollback');
            });
          } on FormatException {
            // rolled back
          }
          if (commit) {
            model[id] = nick;
            boxModel[key] = step;
          }
        case 6:
          h.settings.putSync(key, step);
          boxModel[key] = step;
        case 7:
          h.settings.deleteSync(key);
          boxModel.remove(key);
        case 8:
          await nextTurn();
        default:
          break;
      }
      // The writing handle sees its commit at once; the other one from its
      // next read snapshot (one per event-loop turn).
      void check(TestDatabase r, String when) {
        expect(r.members.query().getByIdSync(id)?.nick, model[id], reason: 'step $step get ($when)');
        expect(r.settings.getSync(key), boxModel[key], reason: 'step $step box get ($when)');
        if (step % 25 == 0) {
          final all = {for (final m in r.members.query().getSync()) m.id: m.nick};
          expect(all, model, reason: 'step $step scan ($when)');
          final team = r.members.query().teamIdEqualTo(id % 4).getSync().map((m) => m.id).toSet();
          expect(team, {
            for (final e in model.keys)
              if (e % 4 == id % 4) e,
          }, reason: 'step $step index ($when)');
          expect(r.settings.getByKeysSync(boxModel.keys), boxModel, reason: 'step $step box ($when)');
        }
      }

      check(h, 'writer, same turn');
      await nextTurn();
      for (final r in handles) {
        check(r, 'next turn');
      }
    }
    await other.close();
  });
}

Future<void> Function() _renameInIsolate(String path, int id) => () async {
  final db = TestDatabase(path);
  await db.open();
  final m = db.members.query().getByIdSync(id)!;
  db.members.putSync(m.copyWith(nick: 'from isolate'));
  await db.close();
};
