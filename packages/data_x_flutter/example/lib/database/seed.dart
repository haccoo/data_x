import 'dart:math';

import '../example_classes/account.dart';
import '../example_classes/car.dart';
import '../example_classes/city.dart';
import '../example_classes/country.dart';
import '../example_classes/license.dart';
import '../example_classes/note.dart';
import '../example_classes/passenger.dart';
import '../example_classes/product.dart';
import '../example_classes/settings.dart';
import 'database.dart';

/// Bump when the demo data changes: opening the app then writes it afresh.
const _seedVersion = 1;

extension DemoData on Database {
  /// Writes the demo data once (or again after [_seedVersion] changes).
  Future<void> seedIfNeeded() async {
    if (await seed.get() == _seedVersion) return;
    await resetDemoData();
  }

  /// Replaces every scenario's data with the demo data, in one transaction.
  Future<void> resetDemoData() => write(() async {
    await passengers.deleteAll();
    await cars.deleteAll();
    await cities.deleteAll();
    await countries.deleteAll();
    await licenses.deleteAll();
    await products.deleteAll();
    await transfers.deleteAll();
    await accounts.deleteAll();
    await notes.deleteAll();
    await scratch.deleteAll();
    await cache.deleteAll();

    await countries.putAll(const [
      Country(id: 1, name: 'Türkiye', flag: '🇹🇷'),
      Country(id: 2, name: 'Germany', flag: '🇩🇪'),
      Country(id: 3, name: 'Japan', flag: '🇯🇵'),
    ]);
    await cities.putAll(const [
      City(countryId: 1, name: 'İstanbul'),
      City(countryId: 1, name: 'Ankara'),
      City(countryId: 1, name: 'İzmir'),
      City(countryId: 2, name: 'Berlin'),
      City(countryId: 2, name: 'Munich'),
      City(countryId: 3, name: 'Tokyo'),
      City(countryId: 3, name: 'Osaka'),
    ]);
    await licenses.putAll(const [
      License(id: 1, code: 'B', vehicles: 'Cars'),
      License(id: 2, code: 'A', vehicles: 'Motorcycles'),
      License(id: 3, code: 'D', vehicles: 'Buses'),
    ]);
    await cars.putAll(const [
      Car(id: 1, name: 'Red Falcon', model: 'Sedan'),
      Car(id: 2, name: 'Blue Whale', model: 'Minivan'),
      Car(id: 3, name: 'Green Bean', model: 'Hatchback'),
      Car(id: 4, name: 'Night Owl', model: 'Coupé'),
    ]);
    await passengers.putAll(const [
      Passenger(carId: 1, name: 'Hakan', age: 26, countryId: 1, licenseId: 1),
      Passenger(carId: 1, name: 'Elif', age: 31, countryId: 1, licenseId: 2),
      Passenger(carId: 2, name: 'Jonas', age: 42, countryId: 2, licenseId: 3),
      Passenger(carId: 2, name: 'Mia', age: 8, countryId: 2),
      Passenger(carId: 2, name: 'Yuki', age: 35, countryId: 3, licenseId: 1),
      Passenger(carId: 3, name: 'Kenji', age: 29, countryId: 3),
    ]);

    await products.putAll(demoProducts());

    await accounts.putAll(const [
      Account(id: 1, owner: 'Alice', balance: 100000),
      Account(id: 2, owner: 'Bob', balance: 50000),
      Account(id: 3, owner: 'Carol', balance: 25000),
    ]);

    final now = DateTime.now();
    await notes.putAll({
      1: Note(text: 'Boxes are ordered by key', createdAt: now.subtract(const Duration(days: 2)), pinned: true),
      2: Note(
        text: 'int keys sort numerically, String keys by bytes',
        createdAt: now.subtract(const Duration(days: 1)),
      ),
      3: Note(text: 'Typed values get a generated codec', createdAt: now),
    });
    await settings.put(const Settings(userName: 'Hakan'));
    await cache.putAll({
      'cars/1': {'name': 'Red Falcon', 'price': 24000},
      'cars/2': {'name': 'Blue Whale', 'price': 31000},
      'updatedAt': now,
    });
    await seed.put(_seedVersion);
  });
}

/// 240 products, the same on every run.
List<Product> demoProducts() {
  final random = Random(42);
  const brands = ['Nova', 'Aero', 'Pulse', 'Orbit', 'Zen', 'Volt'];
  const lines = {
    Category.laptop: ['Book', 'Air', 'Pro', 'Studio'],
    Category.phone: ['One', 'Mini', 'Max', 'Fold'],
    Category.audio: ['Buds', 'Beat', 'Sound', 'Studio'],
    Category.camera: ['Shot', 'Lens', 'Snap', 'Vision'],
    Category.accessory: ['Charger', 'Case', 'Cable', 'Stand'],
  };
  const basePrice = {
    Category.laptop: 900.0,
    Category.phone: 500.0,
    Category.audio: 80.0,
    Category.camera: 400.0,
    Category.accessory: 15.0,
  };
  const tags = ['new', 'sale', 'wireless', 'eco', 'bestseller', 'pro'];
  return [
    for (final category in Category.values)
      for (final brand in brands)
        for (final line in lines[category]!)
          for (var gen = 1; gen <= 2; gen++)
            Product(
              name: '$brand $line ${gen + 1}',
              category: category,
              price: ((basePrice[category]! * (0.6 + random.nextDouble() * 1.4)) * 100).roundToDouble() / 100,
              stock: random.nextInt(4) == 0 ? 0 : random.nextInt(60),
              tags: [
                for (final t in tags)
                  if (random.nextInt(4) == 0) t,
              ],
            ),
  ];
}
