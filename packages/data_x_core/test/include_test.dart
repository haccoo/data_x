import 'dart:io';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';

void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dx_include');
    db = TestDatabase(dir.path)..openSync();
    db.countries.putAllSync(const [Country(id: 1, name: 'TR'), Country(id: 2, name: 'DE')]);
    db.cities.putAllSync(const [
      City(id: 1, name: 'Istanbul', countryId: 1),
      City(id: 2, name: 'Ankara', countryId: 1),
      City(id: 3, name: 'Berlin', countryId: 2),
    ]);
    db.licenses.putAllSync(const [License(id: 1, code: 'B'), License(id: 2, code: 'C')]);
    db.cars.putAllSync(const [Car(id: 1, name: 'Red'), Car(id: 2, name: 'Blue'), Car(id: 3, name: 'Empty')]);
    db.passengers.putAllSync(const [
      Passenger(id: 1, name: 'Hakan', carId: 1, countryId: 1, licenseId: 1),
      Passenger(id: 2, name: 'Ayse', carId: 1, countryId: 1),
      Passenger(id: 3, name: 'Jonas', carId: 2, countryId: 2, licenseId: 2),
    ]);
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('nested includes load every level', () {
    final cars = db.cars
        .query()
        .includePassengers((p) => p.includeCountry((c) => c.includeCities()).includeLicense())
        .getSync();
    expect(cars.map((c) => '${c.name}: ${c.passengers.map((p) => p.name).join(',')}'), [
      'Red: Hakan,Ayse',
      'Blue: Jonas',
      'Empty: ',
    ]);
    final hakan = cars[0].passengers[0];
    expect(hakan.country!.name, 'TR');
    expect(hakan.country!.cities.map((c) => c.name), ['Istanbul', 'Ankara']);
    expect(hakan.license!.code, 'B');
    expect(cars[0].passengers[1].license, isNull);
    expect(cars[1].passengers[0].country!.cities.map((c) => c.name), ['Berlin']);
  });

  test('children point back at the same parent instance', () {
    final cars = db.cars.query().includePassengers().getSync();
    final red = cars[0];
    for (final p in red.passengers) {
      expect(identical(p.car, red), isTrue);
    }
    // Navigation goes round and round through the same instances.
    expect(identical(red.passengers[0].car!.passengers[1].car, red), isTrue);
    expect(red, isA<Car>());
  });

  test('one instance per entity within a result', () {
    final cars = db.cars.query().includePassengers((p) => p.includeCountry((c) => c.includeCities())).getSync();
    final [hakan, ayse] = cars[0].passengers;
    expect(identical(hakan.country, ayse.country), isTrue);
    final tr = hakan.country!;
    // The cities' backlink fix-up reaches the same country instance.
    expect(tr.cities.every((c) => identical(c.country, tr)), isTrue);
  });

  test('an included forward link fills the inverse backlink with this result (like EF)', () {
    final passengers = db.passengers.query().filter((p) => p.name != 'Ayse').includeCar().getSync();
    final [hakan, jonas] = passengers;
    expect(hakan.car!.name, 'Red');
    // Only the passengers of this result: Ayse was filtered out.
    expect(hakan.car!.passengers, hasLength(1));
    expect(identical(hakan.car!.passengers.single, hakan), isTrue);
    expect(identical(jonas.car!.passengers.single, jonas), isTrue);
  });

  test('an explicitly included backlink is complete and shares instances', () {
    final hakan = db.passengers.query().includeCar((c) => c.includePassengers()).getByIdSync(1)!;
    final red = hakan.car!;
    expect(red.passengers.map((p) => p.name), ['Hakan', 'Ayse']);
    expect(identical(red.passengers[0], hakan), isTrue);
    expect(identical(red.passengers[1].car, red), isTrue);
  });

  test('cached entities are never changed by includes', () {
    db.cars.query().includePassengers().getSync();
    final plain = db.cars.query().getByIdSync(1)!;
    expect(plain.passengers, isEmpty);
    expect(plain.runtimeType, Car, reason: 'no includes: the entity itself');
    final loaded = db.cars.query().includePassengers().getByIdSync(1)!;
    expect(loaded.passengers, hasLength(2));
    expect(db.cars.query().getByIdSync(1)!.passengers, isEmpty);
  });

  test('copyWith of a loaded entity keeps its relations', () {
    final red = db.cars.query().includePassengers().getByIdSync(1)!;
    final renamed = red.copyWith(name: 'Dark red');
    expect(renamed.name, 'Dark red');
    expect(renamed.passengers.map((p) => p.name), ['Hakan', 'Ayse']);
    db.cars.putSync(renamed);
    expect(db.cars.query().getByIdSync(1)!.name, 'Dark red');
  });

  test('includes compose with conditions, sorting and paging', () {
    final cars = db.cars
        .query()
        .idBetween(1, 2)
        .sortBy((c) => c.name)
        .includePassengers((p) => p.includeLicense())
        .getSync(limit: 1);
    expect(cars.single.name, 'Blue');
    expect(cars.single.passengers.single.license!.code, 'C');
  });
}
