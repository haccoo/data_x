import 'dart:io';

import 'package:data_x_core/data_x_core.dart' show $dxOf;
import 'package:test/test.dart';

import 'support/database.dart';

void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_single');
    db = TestDatabase(dir.path);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  test('get, put, delete, and again after reopening', () async {
    final box = db.preferences;
    expect(await box.get(), isNull);
    expect(await box.delete(), isFalse);

    await box.put(const Preferences(language: 'tr', pinned: ['a']));
    box.putSync(box.getSync()!.copyWith(darkMode: true));
    await db.close();
    await db.open();
    final p = (await db.preferences.get())!;
    expect((p.darkMode, p.language, p.fontSize), (true, 'tr', null));
    expect(p.pinned, ['a']);

    expect(db.preferences.deleteSync(), isTrue);
    expect(db.preferences.getSync(), isNull);
  });

  test('boxes do not share their value', () async {
    await db.preferences.put(const Preferences(language: 'tr'));
    expect(await db.home.get(), isNull);
    expect(
      () => $dxOf(db).singleBox<Address>('preferences'),
      throwsStateError,
      reason: 'the name is taken by a box of another type',
    );
  });

  test('update starts from null and keeps changes made at the same time', () async {
    Preferences grow(Preferences? p) => (p ?? const Preferences()).copyWith(fontSize: (p?.fontSize ?? 0) + 1);
    expect((await db.preferences.update(grow)).fontSize, 1);
    expect(db.preferences.updateSync(grow).fontSize, 2);
    await Future.wait([
      for (var i = 0; i < 20; i++) db.preferences.update(grow),
      db.preferences.update((p) => p!.copyWith(language: 'tr')),
    ]);
    final p = db.preferences.getSync()!;
    expect((p.fontSize, p.language), (22, 'tr'));
  });

  test('joins a write transaction and rolls back with it', () async {
    await db.preferences.put(const Preferences(language: 'tr'));
    await expectLater(
      db.write(() async {
        await db.preferences.update((p) => p!.copyWith(language: 'de'));
        expect((await db.preferences.get())!.language, 'de');
        throw const FormatException('stop');
      }),
      throwsFormatException,
    );
    expect(db.preferences.getSync()!.language, 'tr');

    await expectLater(db.preferences.update((_) => throw const FormatException('stop')), throwsFormatException);
    expect(db.preferences.getSync()!.language, 'tr');
  });

  test('watch emits every change', () async {
    final seen = <String?>[];
    final sub = db.preferences.watch(fireImmediately: true).listen((p) => seen.add(p?.language));
    await db.preferences.put(const Preferences(language: 'tr'));
    await settle();
    await db.home.put(const Address('Izmir'));
    await db.preferences.put(const Preferences(language: 'tr', darkMode: true));
    await settle();
    await db.preferences.delete();
    await settle();
    expect(seen, [null, 'tr', 'tr', null]);
    await sub.cancel();
  });

  test('watchField emits only when that field changed', () async {
    await db.preferences.put(const Preferences(pinned: ['a']));
    final dark = <bool?>[], darkNow = <bool?>[], pinned = <List<String>?>[];
    final subs = [
      db.preferences.watchField((p) => p.darkMode).listen(dark.add),
      db.preferences.watchField((p) => p.darkMode, fireImmediately: true).listen(darkNow.add),
      db.preferences.watchField((p) => p.pinned).listen(pinned.add),
    ];
    Future<void> change(Preferences Function(Preferences p) f) async {
      await db.preferences.update((p) => f(p!));
      await settle();
    }

    await change((p) => p.copyWith(language: 'tr')); // neither field
    await change((p) => p.copyWith(darkMode: true));
    await change((p) => p.copyWith(darkMode: true));
    await change((p) => p.copyWith(pinned: ['a', 'b']));
    await db.preferences.delete();
    await settle();
    expect(dark, [true, null]);
    expect(darkNow, [false, true, null]);
    expect(pinned, [
      ['a', 'b'],
      null,
    ]);
    for (final s in subs) {
      await s.cancel();
    }
  });

  test('works without a generated codec', () async {
    final box = $dxOf(db).singleBox<Map<String, Object?>>('raw');
    await box.put({'a': 1});
    expect(await box.get(), {'a': 1});
    final count = $dxOf(db).singleBox<int>('count');
    expect(await count.update((n) => (n ?? 0) + 1), 1);
    expect(await count.update((n) => (n ?? 0) + 1), 2);
  });
}
