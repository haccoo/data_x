import 'dart:io';
import 'dart:isolate';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';
import 'support/database_v2.dart' show TestDatabaseV2;

void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_table');
    db = TestDatabase(dir.path);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  List<User> sample() => const [
    User(email: 'ada@x.io', name: 'Ada', age: 36, tags: ['math', 'code']),
    User(email: 'alan@x.io', name: 'Alan', age: 41, tags: ['code']),
    User(email: 'grace@x.io', name: 'Grace', age: 85, tags: ['navy', 'code']),
    User(email: 'linus@x.io', name: 'Linus', tags: ['kernel']),
  ];

  List<String> names(List<User?> users) => [for (final u in users) u?.name ?? '-'];

  test('auto ids come back on the stored copies; get, update, delete', () async {
    final stored = await db.users.putAll(sample());
    expect(stored.map((u) => u.id), [1, 2, 3, 4]);
    expect(sample().first.id, 0, reason: 'inputs are immutable');

    final ada = db.users.query().getByIdSync(1)!;
    expect((ada.email, ada.age), ('ada@x.io', 36));
    expect(ada.tags, ['math', 'code']);
    db.users.putSync(ada.copyWith(age: 37));
    expect(db.users.query().getByIdSync(1)!.age, 37);
    db.users.putSync(ada.copyWith(age: null));
    expect(db.users.query().getByIdSync(1)!.age, isNull, reason: 'copyWith can set null');
    expect(db.users.query().countSync(), 4);
    expect(names(db.users.query().getByIdsSync([4, 99, 2])), ['Linus', '-', 'Alan']);

    expect(await db.users.delete(2), isTrue);
    expect(await db.users.delete(2), isFalse);
    expect(await db.users.query().getById(2), isNull);
    expect(await db.users.query().count(), 3);

    // Explicit ids are kept and advance the sequence.
    expect(db.users.putSync(const User(id: 100, email: 'h@x.io', name: 'H')).id, 100);
    expect(db.users.putSync(const User(email: 'n@x.io', name: 'N')).id, 101);

    expect(await db.users.deleteAll([1, 3, 999]), 2);
    expect(await db.users.deleteAll(), 3, reason: 'no ids: everything');
    expect(db.users.query().countSync(), 0);
    expect(
      db.users.putSync(const User(email: 'z@x.io', name: 'Z')).id,
      102,
      reason: 'the sequence survives',
    );
  });

  test('unique index rejects duplicates atomically', () {
    db.users.putAllSync(sample());
    expect(
      () => db.users.putAllSync(const [User(email: 'new@x.io', name: 'New'), User(email: 'ada@x.io', name: 'Dup')]),
      throwsA(isA<UniqueViolationException>()),
    );
    expect(db.users.query().countSync(), 4, reason: 'the whole batch was rejected');
    expect(db.users.query().emailEqualTo('new@x.io').getFirstSync(), isNull);

    // Changing the unique key of an entity frees the old key.
    final ada = db.users.query().emailEqualTo('ada@x.io').getFirstSync()!;
    db.users.putSync(ada.copyWith(email: 'countess@x.io'));
    db.users.putSync(const User(email: 'ada@x.io', name: 'Another Ada'));
    expect(db.users.query().emailEqualTo('ada@x.io').getFirstSync()!.name, 'Another Ada');
  });

  test('index conditions, multi-entry, filters, sorting, paging', () {
    db.users.putAllSync(sample());
    final q = db.users.query;
    expect(names(q().emailEqualTo('grace@x.io').getSync()), ['Grace']);
    expect(names(q().emailStartsWith('al').getSync()), ['Alan']);
    expect(names(q().ageBetween(30, 50).getSync()), ['Ada', 'Alan']);
    expect(names(q().ageBetween(30, 50).reversed().getSync()), ['Alan', 'Ada']);
    expect(names(q().tagsElementEqualTo('code').getSync()), ['Ada', 'Alan', 'Grace']);
    expect(q().tagsElementEqualTo('code').countSync(), 3);
    expect(q().ageBetween(30, 50).filter((u) => u.name.startsWith('Al')).countSync(), 1);
    expect(names(q().filter((u) => u.name.length > 3).sortBy((u) => u.age, descending: true).getSync()), [
      'Grace',
      'Alan',
      'Linus',
    ]);
    expect(names(q().getSync(limit: 2, skip: 1)), ['Alan', 'Grace'], reason: 'paged in the engine');
    expect(names(q().filter((u) => u.age != null).getSync(limit: 1, skip: 1)), ['Alan'], reason: 'paged in Dart');
    expect(names(q().idBetween(2, 3).getSync()), ['Alan', 'Grace']);
    expect(names(q().idGreaterThan(3).getSync()), ['Linus']);
    expect(names(q().tagsElementEqualTo('code').getSync(limit: 1, skip: 1)), ['Alan']);
    expect(q().getSync(limit: 0), isEmpty);
    expect(() => q().getSync(skip: -1), throwsRangeError);

    expect(q().tagsElementEqualTo('code').deleteAllSync(), 3);
    expect(names(q().getSync()), ['Linus']);
  });

  test('links and backlinks load copies', () async {
    final teams = await db.teams.putAll(const [Team(title: 'Engine'), Team(title: 'Docs')]);
    await db.members.putAll([
      Member(teamId: teams[0].id, nick: 'rust'),
      Member(teamId: teams[1].id, nick: 'ink'),
      Member(teamId: teams[0].id, nick: 'wal'),
    ]);
    final loaded = await db.teams.query().includeMembers().get();
    expect(loaded.map((t) => '${t.title}: ${t.members.map((m) => m.nick).join(',')}'), [
      'Engine: rust,wal',
      'Docs: ink',
    ]);
    final members = await db.members.query().includeTeam().get();
    expect(members.map((m) => m.team!.title), ['Engine', 'Docs', 'Engine']);
    expect((await db.members.query().getById(1))!.team, isNull, reason: 'links load only when included');
    expect(db.teams.query().includeMembers().getByIdSync(2)!.members.single.nick, 'ink');
    expect(db.members.query().includeTeam().getByIdsSync([3, 9]).map((m) => m?.team?.title), ['Engine', null]);
  });

  test('query watch re-runs after commits', () async {
    db.users.putAllSync(sample());
    final seen = <int>[];
    final sub = db.users.query().tagsElementEqualTo('code').watch().listen((r) => seen.add(r.length));
    await Future<void>.delayed(Duration.zero);
    await db.users.put(const User(email: 'new@x.io', name: 'New', tags: ['code']));
    await Future<void>.delayed(Duration.zero);
    await db.users.delete(1);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();
    expect(seen, [3, 4, 3]);
  });

  test('transactions across tables', () async {
    await db.write(() async {
      final team = await db.teams.put(const Team(title: 'Le Guin'));
      await db.members.put(Member(teamId: team.id, nick: 'Earthsea'));
    });
    expect(db.members.query().includeTeam().getFirstSync()!.team!.title, 'Le Guin');

    await expectLater(
      db.write(() async {
        await db.members.put(const Member(teamId: 1, nick: 'Ghost'));
        throw StateError('rollback');
      }),
      throwsStateError,
    );
    expect(db.members.query().countSync(), 1);
  });

  test('index changes are reconciled and rebuilt on open', () async {
    db.users.putAllSync(sample());
    await db.close();

    final v2 = TestDatabaseV2(dir.path);
    await v2.open();
    final k = indexKey((w) => w.indexString('Grace'));
    expect(
      $dxWhereIndex(v2.users.query(), 'name', Bound(k), Bound(k)).getFirstSync()!.email,
      'grace@x.io',
      reason: 'new index was backfilled',
    );
    expect(() => v2.users.query().ageBetween(1, 100), throwsArgumentError, reason: 'age index was dropped');
    expect(v2.users.query().emailEqualTo('ada@x.io').getFirstSync()!.name, 'Ada', reason: 'kept index still works');
    expect(v2.maintenance.checkIntegrity().records, greaterThan(0));
    await v2.close();

    // Re-adding a dropped index rebuilds it from the data.
    await db.open();
    expect(names(db.users.query().ageBetween(80, 90).getSync()), ['Grace']);
  });

  test('versioned migrations', () async {
    db.users.putAllSync(sample());
    await db.close();
    final calls = <(int, int)>[];
    db = TestDatabase(
      dir.path,
      schemaVersion: 3,
      upgrade: (db, from, to) async {
        calls.add((from, to));
        final all = await db.users.query().get();
        await db.users.putAll([for (final u in all) u.copyWith(name: u.name.toUpperCase())]);
      },
    );
    await db.open();
    expect(calls, [(1, 3)]);
    expect($dxOf(db).version, 3);
    expect(db.users.query().getByIdSync(1)!.name, 'ADA');
    await db.close();
    final older = TestDatabase(dir.path, schemaVersion: 2);
    await expectLater(older.open(), throwsA(isA<UnsupportedVersionException>()));
    expect(older.openSync, throwsA(isA<UnsupportedVersionException>()));
    db = TestDatabase(dir.path, schemaVersion: 3);
    await db.open();
  });

  test('a failed migration keeps nothing and runs again on the next open', () async {
    db.settings.putSync('n', 0);
    db.users.putAllSync(sample());
    await db.close();

    var fail = true;
    final seen = <int>[];
    void step(TestDatabase db) {
      final n = db.settings.getSync('n') as int;
      seen.add(n);
      db.settings.putSync('n', n + 1);
      db.writeSync(() => db.users.deleteAllSync()); // a nested write joins
      if (fail) throw StateError('half way');
    }

    final async = TestDatabase(
      dir.path,
      schemaVersion: 2,
      upgrade: (db, _, _) async {
        await db.settings.put('async', true);
        step(db);
      },
    );
    final sync = TestDatabase(dir.path, schemaVersion: 2, upgrade: (db, _, _) => step(db));
    await expectLater(async.open(), throwsStateError);
    expect(sync.openSync, throwsStateError);
    expect(async.isOpen || sync.isOpen, isFalse);

    // The old version still opens it, with the old data.
    await db.open();
    expect($dxOf(db).version, 1);
    expect(db.settings.getSync('n'), 0);
    expect(db.settings.containsKeySync('async'), isFalse);
    expect(db.users.query().countSync(), 4);
    await db.close();

    fail = false;
    await async.open();
    expect(seen, [0, 0, 0], reason: 'every run starts from the old data');
    expect(async.settings.getSync('n'), 1);
    expect(async.users.query().countSync(), 0);
    expect($dxOf(async).version, 2);
    await async.close();
    sync.openSync();
    expect(seen, hasLength(3), reason: 'done: it does not run again');
    await sync.close();
    db = TestDatabase(dir.path, schemaVersion: 2);
    await db.open();
  });

  test('two isolates opening at the same time migrate once', () async {
    db.settings.putSync('n', 0);
    await db.close();
    await Future.wait([for (var i = 0; i < 4; i++) Isolate.run(_upgradeTask(dir.path))]);
    db = TestDatabase(dir.path, schemaVersion: 2);
    await db.open();
    expect(db.settings.getSync('n'), 1);
  });

  test('both durability modes keep committed data across reopen', () async {
    for (final mode in Durability.values) {
      final d = Directory.systemTemp.createTempSync('dx_dur');
      final a = TestDatabase(d.path, durability: mode);
      await a.open();
      await a.users.putAll([for (var i = 1; i <= 50; i++) User(email: 'u$i@x.io', name: 'U$i', age: i % 10)]);
      a.writeSync(() => a.users.deleteAllSync([1, 2]));
      expect(a.users.query().ageEqualTo(3).countSync(), 5, reason: '$mode');
      await a.close();
      final b = TestDatabase(d.path, durability: mode);
      await b.open();
      expect(b.users.query().countSync(), 48, reason: '$mode');
      expect(b.users.query().tagsElementAny().countSync(), 0);
      await b.close();
      d.deleteSync(recursive: true);
    }
  });

  test('open errors are clear', () async {
    expect(() => db.users, returnsNormally);
    await expectLater(db.open(directory: '${dir.path}/other'), throwsStateError, reason: 'already open elsewhere');
    final closed = TestDatabase(dir.path);
    expect(() => closed.users, throwsStateError, reason: 'not open');
  });

  test('another isolate opens the same file and sees committed data', () async {
    db.users.putAllSync(sample());
    final names = await Isolate.run(_isolateTask(dir.path));
    expect(names, ['Ada', 'Alan', 'Grace', 'Linus', 'FromIsolate']);
    expect(db.users.query().emailEqualTo('iso@x.io').getFirstSync()!.name, 'FromIsolate');
  });
}

/// Opens [path] with version 2, whose migration adds 1 to `n`.
Future<void> Function() _upgradeTask(String path) => () async {
  final db = TestDatabase(
    path,
    schemaVersion: 2,
    upgrade: (db, _, _) async {
      final n = db.settings.getSync('n') as int;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await db.settings.put('n', n + 1);
    },
  );
  await db.open();
  await db.close();
};

/// Built at top level so the closure captures nothing but [path].
Future<List<String>> Function() _isolateTask(String path) =>
    () => _writeFromIsolate(path);

Future<List<String>> _writeFromIsolate(String path) async {
  final other = TestDatabase(path);
  await other.open();
  other.users.putSync(const User(email: 'iso@x.io', name: 'FromIsolate'));
  final r = [for (final u in other.users.query().getSync()) u.name];
  await other.close();
  return r;
}
