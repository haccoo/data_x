// The debug-mode warning about stored records that no longer fit their class.
import 'dart:async';
import 'dart:io';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dx_fields'));
  tearDown(() => dir.deleteSync(recursive: true));

  final user = TestDatabase('').schemas.tables[User]! as EntitySchema<User>;

  /// Opens a table with [fields], returns what was printed.
  Future<String> open(List<FieldDef> fields, {int version = 1, bool put = false}) async {
    final out = StringBuffer();
    await runZoned(() async {
      final schema = EntitySchema<User>(
        name: 'Car',
        idKind: user.idKind,
        encode: user.encode,
        decode: user.decode,
        getId: user.getId,
        withId: user.withId,
        fields: fields,
      );
      final db = await $DataX.open('${dir.path}/t.dx', schemas: [schema], version: version);
      if (put) db.table(schema).putSync(const User(email: 'a', name: 'b'));
      await db.close();
    }, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => out.writeln(line)));
    return '$out';
  }

  const title = FieldDef(1, 'title', 'String');

  test('warns on every open until the class fits again', () async {
    expect(await open([title], put: true), isEmpty);
    const broken = [title, FieldDef(2, 'year', 'int')];
    for (var i = 0; i < 2; i++) {
      final out = await open(broken);
      expect(out, contains('stored Car records'));
      expect(out, contains('`year` is new, required and has no default'));
      expect(out, isNot(contains('rename')));
    }
    expect(await open(const [title, FieldDef(2, 'year', 'int', hasDefault: true)]), isEmpty);
  });

  test('raising the version accepts the change', () async {
    await open([title], put: true);
    const next = [title, FieldDef(2, 'year', 'int')];
    expect(await open(next), isNotEmpty);
    expect(await open(next, version: 2), isEmpty);
    expect(await open(next, version: 2), isEmpty);
  });

  test('a field that was probably renamed names the fix', () async {
    await open([title], put: true);
    for (final field in const [FieldDef(2, 'name', 'String'), FieldDef(2, 'name', 'String', nullable: true)]) {
      expect(await open([field]), contains("`ix.rename<Car>((x) => x.name, from: 'title')`"));
    }
    // ix.rename keeps the stored id.
    expect(await open(const [FieldDef(1, 'name', 'String')]), isEmpty);
  });

  test('type and nullability changes', () async {
    Future<String> change(FieldDef from, FieldDef to) async {
      dir.listSync().forEach((f) => f.deleteSync());
      expect(await open([from], put: true), isEmpty);
      return open([to]);
    }

    FieldDef f(String kind, {bool nullable = false}) => FieldDef(1, 'x', kind, nullable: nullable);
    for (final (from, to) in [
      ('String', 'int'),
      ('double', 'int'),
      ('String', 'enum'),
      ('int', 'List<int>'),
      ('List<String>', 'List<int>'),
      ('Map<String, int>', 'Map<String, String>'),
    ]) {
      expect(await change(f(from), f(to)), contains('changed from $from to $to'));
    }
    for (final (from, to) in [
      ('int', 'double'),
      ('enum', 'String'),
      ('List<int>', 'List<num>'),
      ('Map<String, int>', 'Map<String, double>'),
      ('int', 'dynamic'),
    ]) {
      expect(await change(f(from), f(to)), isEmpty, reason: '$from -> $to');
    }
    expect(await change(f('int', nullable: true), f('int')), contains('was nullable'));
    expect(await change(f('int'), f('int', nullable: true)), isEmpty);
  });

  test('empty tables and removed fields are fine', () async {
    await open([title]);
    expect(await open(const [FieldDef(2, 'year', 'int')], put: true), isEmpty);
    expect(await open(const [FieldDef(2, 'year', 'int'), FieldDef(3, 'note', 'String', nullable: true)]), isEmpty);
    expect(await open(const [FieldDef(2, 'year', 'int')]), isEmpty);
  });

  test('the generator describes every stored field', () {
    final fields = {for (final f in TestDatabase('').schemas.tables[Person]!.fields) f.name: f};
    expect(fields.keys, isNot(contains('id')));
    expect((fields['email']!.kind, fields['email']!.nullable, fields['email']!.hasDefault), ('String', false, false));
    expect((fields['age']!.kind, fields['age']!.nullable), ('int', true));
    expect((fields['role']!.kind, fields['role']!.hasDefault), ('enum', true));
    expect(fields['history']!.kind, 'List<object>');
    expect(fields['lucky']!.kind, 'List<int>');
    expect(fields['scores']!.kind, 'Map<String, int>');
    expect(fields['extra']!.kind, 'dynamic');
    final article = TestDatabase('').schemas.tables[Article]!.fields.map((f) => f.name);
    expect(article, isNot(contains('draft')), reason: 'ignored fields are not stored');
  });
}
