// `configure` declarations: ix.ignore, and declarations on a base entity that
// apply to every table extending it.
import 'dart:io';

import 'package:test/test.dart';

import 'support/database.dart';

void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_config');
    db = TestDatabase(dir.path);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> reopen() async {
    await db.close();
    await db.open();
  }

  final t0 = DateTime.utc(2026, 1, 1);

  group('ix.ignore', () {
    test('ignored entity fields are not stored and read back as their defaults', () async {
      final stored = await db.articles.put(Article(createdAt: t0, editedBy: 'bob', title: 'Hello', draft: 'secret'));
      expect(stored.draft, 'secret', reason: 'put returns the entity as given');
      await reopen();
      final read = (await db.articles.query().getById(stored.id))!;
      expect(read.title, 'Hello');
      expect(read.createdAt, t0);
      expect(read.draft, '', reason: 'ignored on Article: the constructor default');
      expect(read.editedBy, isNull, reason: 'ignored on the base entity Audited');
    });

    test('ignored fields never reach the file', () async {
      await db.articles.put(Article(createdAt: t0, editedBy: 'bob', title: 'Hello', draft: 'top-secret-draft'));
      await db.close();
      final bytes = [for (final f in dir.listSync().whereType<File>()) ...f.readAsBytesSync()];
      final text = String.fromCharCodes(bytes);
      expect(text, contains('Hello'));
      expect(text, isNot(contains('top-secret-draft')));
      expect(text, isNot(contains('bob')));
      await db.open();
    });

    test('copyWith keeps ignored fields in memory', () async {
      final a = Article(createdAt: t0, title: 'A', draft: 'x');
      expect(a.copyWith(title: 'B').draft, 'x');
      expect(a.copyWith(draft: 'y').draft, 'y');
    });

    test('box values: an ignored positional field reads as its default, later ones still read', () async {
      await db.sketches.put(1, const Sketch('circle', 42, 'ada'));
      await reopen();
      final s = (await db.sketches.get(1))!;
      expect(s.text, 'circle');
      expect(s.cursor, -1);
      expect(s.author, 'ada');
    });
  });

  group('declarations on a base entity', () {
    test('an index on Audited exists in every table extending it', () async {
      await db.articles.putAll([
        for (var i = 0; i < 10; i++)
          Article(
            createdAt: t0.add(Duration(days: i)),
            title: 'a$i',
          ),
      ]);
      await db.remarks.putAll([
        for (var i = 0; i < 10; i++)
          Remark(
            createdAt: t0.add(Duration(days: i)),
            text: 'r$i',
          ),
      ]);
      final from = t0.add(const Duration(days: 3)), to = t0.add(const Duration(days: 5));
      expect((await db.articles.query().createdAtBetween(from, to).get()).map((a) => a.title), ['a3', 'a4', 'a5']);
      expect((await db.remarks.query().createdAtBetween(from, to).get()).map((r) => r.text), ['r3', 'r4', 'r5']);
      expect(await db.remarks.query().createdAtGreaterThan(t0.add(const Duration(days: 7))).count(), 2);
    });

    test('the inherited index runs in the engine (limit pushed down, sorted by key)', () async {
      await db.remarks.putAll([
        for (final d in [5, 1, 9, 3])
          Remark(
            createdAt: t0.add(Duration(days: d)),
            text: 'd$d',
          ),
      ]);
      final first = await db.remarks.query().createdAtGreaterThan(t0).get(limit: 2);
      expect(first.map((r) => r.text), ['d1', 'd3']);
    });
  });
}
