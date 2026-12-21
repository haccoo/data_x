import 'dart:io';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';

void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_gen');
    db = TestDatabase(dir.path);
    await db.open();
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('every supported field type round-trips', () async {
    final born = DateTime.utc(1990, 5, 17, 8, 30);
    final stored = await db.people.put(
      Person(
        'Ada',
        email: 'ada@x.io',
        age: 36,
        role: .admin,
        tags: const ['math', 'code'],
        address: const Address('London', zip: 'NW1'),
        history: const [
          Address('Paris'),
          Address('Rome', zip: '00100'),
        ],
        scores: const {'chess': 3, 'go': 7},
        born: born,
        avatar: Uint8List.fromList([1, 2, 3]),
        nickname: 'Countess',
        lucky: const {7, 13},
        extra: const {
          'any': [1, 'two', null],
        },
      ),
    );
    expect(stored.id, 1);

    final r = db.people.query().getByIdSync(1)!;
    expect(r.name, 'Ada');
    expect(r.email, 'ada@x.io');
    expect(r.age, 36);
    expect(r.role, Role.admin);
    expect(r.tags, ['math', 'code']);
    expect((r.address!.city, r.address!.zip), ('London', 'NW1'));
    expect(r.history.map((a) => (a.city, a.zip)), [('Paris', null), ('Rome', '00100')]);
    expect(r.scores, {'chess': 3, 'go': 7});
    expect(r.born, born);
    expect(r.avatar, [1, 2, 3]);
    expect(r.nickname, 'Countess');
    expect(r.lucky, {7, 13});
    expect(r.extra, {
      'any': [1, 'two', null],
    });
    expect(r.display, 'Ada <ada@x.io>');

    // Constructor defaults fill in what was never stored.
    await db.people.put(const Person('Bob', email: 'bob@x.io'));
    final bob = db.people.query().getByIdSync(2)!;
    expect((bob.age, bob.role, bob.address), (null, Role.member, null));
    expect(bob.tags, isEmpty);
    expect(bob.lucky, isEmpty);
  });

  test('renamed fields keep the stored name', () async {
    // `nickname` is stored under the field id of 'nick_name' (ix.rename).
    final w = BytesWriter();
    final rw = RecordWriter(w);
    $Person.encode(const Person('Ada', email: 'ada@x.io', nickname: 'Countess'), rw);
    rw.end();
    final r = RecordReader.of(w.toBytes());
    final ids = <int>[];
    while (r.nextField()) {
      ids.add(r.fieldId);
      r.skip();
    }
    expect(ids, contains(fieldIdOfName('nick_name')));
    expect(ids, isNot(contains(fieldIdOfName('nickname'))));
    await db.people.put(const Person('Ada', email: 'ada@x.io', nickname: 'Countess'));
    expect(db.people.query().getFirstSync()!.nickname, 'Countess');
  });

  test('copyWith keeps unnamed fields and can set nullable ones to null', () {
    const p = Person('Ada', email: 'ada@x.io', age: 36, nickname: 'C');
    final q = p.copyWith(age: 37, nickname: null);
    expect((q.name, q.email, q.age, q.nickname), ('Ada', 'ada@x.io', 37, null));
    expect(const Address('Oslo').copyWith(zip: '0150').zip, '0150');
  });

  test('typed boxes use the generated codecs', () async {
    await db.personCache.put('a', const Person('Ada', id: 5, email: 'a@x.io', tags: ['x']));
    final r = db.personCache.getSync('a')!;
    expect((r.id, r.name), (5, 'Ada'));
    expect(r.tags, ['x']);
    db.addresses.putSync('home', const Address('Oslo'));
    expect(db.addresses.getSync('home')!.city, 'Oslo');
    await db.settings.put('theme', 'dark');
    expect(db.settings.getByKeysSync(['theme', 'none']), {'theme': 'dark'});
  });

  test('generated query conditions', () async {
    await db.people.putAll(const [
      Person('Ada', email: 'ada@x.io', age: 36, role: .admin, tags: ['code']),
      Person('Alan', email: 'alan@x.io', age: 41, tags: ['code', 'crypto']),
      Person('Grace', email: 'grace@x.io', age: 85, role: .guest),
      Person('Linus', email: 'linus@x.io'),
    ]);
    List<String> names(Query<Person, Object?> q) => [for (final p in q.getSync()) p.name];
    final q = db.people.query;
    expect(names(q().emailEqualTo('grace@x.io')), ['Grace']);
    expect(names(q().emailStartsWith('a')), ['Ada', 'Alan']);
    expect(names(q().emailGreaterThan('alan@x.io')), ['Grace', 'Linus']);
    expect(names(q().emailLessThan('alan@x.io', include: true)), ['Ada', 'Alan']);
    expect(names(q().ageBetween(36, 41)), ['Ada', 'Alan']);
    expect(names(q().ageBetween(36, 41, includeLower: false)), ['Alan']);
    expect(names(q().ageGreaterThan(40)), ['Alan', 'Grace']);
    expect(names(q().ageLessThan(41)), ['Ada']);
    expect(names(q().ageAny()), ['Ada', 'Alan', 'Grace']);
    expect(names(q().ageIsNull()), ['Linus']);
    expect(names(q().roleEqualTo(.member)), ['Alan', 'Linus']);
    expect(names(q().tagsElementEqualTo('code')), ['Ada', 'Alan']);
    expect(names(q().tagsElementAny()), ['Ada', 'Alan'], reason: 'multi-entry results are deduplicated');
    expect(q().ageAny().reversed().getFirstSync()!.name, 'Grace');
    expect(q().ageBetween(30, 50).countSync(), 2);
    expect(() => db.people.put(const Person('Dup', email: 'ada@x.io')), throwsA(isA<UniqueViolationException>()));
  });

  test('String ids: given by the caller, ordered by bytes, linked by String keys', () async {
    await db.customers.putAll(const [
      Customer(id: 'cus_b', name: 'Bea'),
      Customer(id: '3f2a9c1e-7b44-4f0e-9a51-2c8d6e1f0b7a', name: 'Guid'),
      Customer(id: 'cus_a', name: 'Ann'),
    ]);
    expect(
      [for (final c in db.customers.query().getSync()) c.id],
      ['3f2a9c1e-7b44-4f0e-9a51-2c8d6e1f0b7a', 'cus_a', 'cus_b'],
    );
    expect(db.customers.query().getByIdSync('cus_a')!.name, 'Ann');
    expect([for (final c in db.customers.query().idStartsWith('cus_').getSync()) c.name], ['Ann', 'Bea']);
    expect([for (final c in db.customers.query().idGreaterThan('cus_a').getSync()) c.name], ['Bea']);

    // Upsert: the same id replaces.
    await db.customers.put(const Customer(id: 'cus_a', name: 'Anna'));
    expect(db.customers.query().countSync(), 3);
    expect(db.customers.query().getByIdSync('cus_a')!.name, 'Anna');

    await db.invoices.putAll(const [
      Invoice(customerId: 'cus_a', total: 10),
      Invoice(customerId: 'cus_b', total: 20),
      Invoice(customerId: 'cus_a', total: 30),
    ]);
    final withInvoices = db.customers.query().idStartsWith('cus_').includeInvoices().getSync();
    expect(withInvoices.map((c) => c.invoices.map((i) => i.total).toList()), [
      [10.0, 30.0],
      [20.0],
    ]);
    expect(db.invoices.query().includeCustomer().getSync().map((i) => i.customer!.name), ['Anna', 'Bea', 'Anna']);
    expect(db.invoices.query().totalGreaterThan(15).countSync(), 2);

    expect(await db.customers.delete('cus_b'), isTrue);
    expect(await db.customers.deleteAll(['cus_a', 'missing']), 1);
    expect(() => db.customers.putSync(const Customer(id: '', name: 'Empty')), throwsArgumentError);
    expect(() => db.customers.putSync(Customer(id: 'x' * 256, name: 'Long')), throwsArgumentError);
  });
}

/// Field id of a stored name, as the generator computes it (FNV-1a, folded).
int fieldIdOfName(String storedName) {
  var h = 0x811c9dc5;
  for (final c in storedName.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  final id = ((h >> 16) ^ h) & 0xffff;
  return id == 0 ? 1 : id;
}
