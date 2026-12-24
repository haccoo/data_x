<p align="center">
  <img src="https://raw.githubusercontent.com/haccoo/data_x/main/assets/brand/mark.svg" alt="data_x" width="120">
</p>

<p align="center"><strong>A fast, crash-safe NoSQL database for Flutter and Dart, with a storage engine written in Rust.</strong></p>

This is the code generator of data_x. You write plain, immutable Dart classes and one database class, with no annotations; it writes one `<file>.x.dart` part with binary codecs, table schemas, a typed `copyWith`, type-safe index conditions, relation includes and typed deletes. Mistakes such as a missing foreign key fail the build with a message that says how to fix them.

---

## Contents

- [Getting started](#getting-started)
- [Tables and queries](#tables-and-queries)
- [Relations and includes](#relations-and-includes)
- [License](#license)
- [A confession](#a-confession)

---

## Getting started

### Install

Flutter apps:

```bash
flutter pub add data_x_flutter dev:data_x_generator dev:build_runner
```

Pure Dart (CLI tools, servers, tests):

```bash
dart pub add data_x_core dev:data_x_generator dev:build_runner
```

Requirements: Dart `^3.14.0`.

### 1. Define your data

Write plain, immutable classes. Every constructor parameter becomes a stored field of the same name. A class that gets its own table extends `Entity<int>` or `Entity<String>`; other classes need nothing.

```dart
// database.dart
import 'package:data_x_flutter/data_x_flutter.dart';

part 'database.x.dart'; // generated in step 3

class const Car({
  super.id = 0,                   // 0 = data_x assigns an id
  required final String name,
  required final String model,
  final String color = 'unknown', // optional, with a default
  final int? year,                // optional, null when not given
}) extends Entity<int>;

class const Settings({
  final bool darkMode = false,
  final String language = 'en',
  final int fontSize = 14,
});
```

Defaults are plain Dart: the constructor is the only place to set them. data_x uses the same defaults for records that were saved before a field existed.

### 2. Define the database

In the same file, list what you want to store:

```dart
class Database([final String? path]) extends DataXContext {
  this : super(name: 'app', version: 1, directory: path);

  // a table: many cars, found by id or with queries
  EntityTable<Car> get cars => table<Car>();

  // a single box: one object, no key
  SingleBox<Settings> get settings => singleBox<Settings>('settings');

  // a box: many values, each under a key
  Box<String, dynamic> get cache => box<String, dynamic>('cache');

  @override
  void configure(Indexes ix) {
    ix.index<Car>((x) => x.year); // makes queries by year fast
  }

  @override
  DataXSchemas get schemas => _schemas;
}
```

### 3. Generate and open

```bash
dart run build_runner build
```

```dart
final db = Database();
await db.open(); // <app support dir>/app.dx

await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan'));
```

`open()` can be called from several places: calls at the same time share one opening, and on an open database it does nothing. If it fails, call it again.

---

## Tables and queries

```dart
final car = await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan', year: 2021)); // returns it with its id
await db.cars.put(car.copyWith(year: 2022));   // same id: replaces the stored one
await db.cars.update(car.id, (c) => c.copyWith(color: 'red')); // changes the stored one; null if there is none

final same = await db.cars.query().getById(car.id);
final all = await db.cars.query().get();
final recent = await db.cars.query().yearGreaterThan(2020).get(); // uses the index on `year`

await db.cars.delete(car.id);
```

A query can combine an index condition, filters and a sort, always in this order:

```dart
final cars = await db.cars
    .query()
    .yearBetween(2015, 2025)          // 1. one index condition, runs in the engine
    .filter((c) => c.color == 'red')  // 2. any number of filters, run in Dart
    .sortBy((c) => c.name)            // 3. sort, in Dart
    .get(limit: 20);                  // 4. get / getFirst / count / watch / deleteAll
```

- Index conditions are generated per index: `xEqualTo`, `xBetween`, `xGreaterThan`, `xLessThan`, `xAny`, `xStartsWith`, `xIsNull`, `xElement…` for list fields, and `idEqualTo`/`idBetween`/… on the primary key.
- `putAll([...])` and `deleteAll([ids])` write many records in one go.
- `put` writes the whole record. If your copy may be old, use `update`: it gets the record as it is now, so a change made elsewhere in the meantime is kept.
- `putIfAbsent(entity)` stores an entity only if its id is not taken yet and tells you which it was (`true` = stored), for example to count something once.
- `limit` and `skip` are pushed down into the engine whenever nothing has to run in Dart.
- Every async method has a `…Sync` twin (`getSync`, `putSync`, …).
- Reads, async ones too, run on the isolate that calls them: a few records take microseconds, but load a very large result page by page (`limit`, `skip`) or in another isolate, which can open the same database.

### What `configure` can declare

| Call | Effect |
|---|---|
| `ix.index<T>((x) => x.f)` | secondary index; conditions on `f` run in the engine (every element of a `List`) |
| `ix.unique<T>((x) => x.f)` | index whose non-null values must be unique |
| `ix.rename<T>((x) => x.f, from: 'old')` | keeps reading data stored under the old field name |
| `ix.ignore<T>((x) => x.f)` | never stores `f`; it reads back as its constructor default (or null), so it needs one of them |

The generator reads the body of `configure`; it never runs. `T` can also be a base class or an interface: `ix.index<Audited>((x) => x.createdAt)` indexes `createdAt` in every table whose entity extends `Audited`. `ix.ignore` also works on classes stored in boxes or inside entities.

## Relations and includes

Give cars passengers. A passenger stores the id of its car, and both sides can have a field for the other:

```dart
class const Car({
  super.id = 0,
  required final String name,
  required final String model,
  final String color = 'unknown',
  final int? year,
  final List<Passenger> passengers = const [], // not stored, loaded on demand
}) extends Entity<int>;

class const Passenger({
  super.id = 0,
  required final String name,
  required final int carId, // stored: the id of the car
  final Car? car,           // not stored, loaded on demand
}) extends Entity<int>;

// in Database:
EntityTable<Passenger> get passengers => table<Passenger>();
```

A query loads relations only when you ask for them:

```dart
final car = await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan'));
await db.passengers.put(Passenger(name: 'Ada', carId: car.id));

final cars = await db.cars.query().includePassengers().get();
print(cars.first.passengers.first.name); // Ada
```

The names make the relation, and the generator checks them, so nothing is guessed at runtime:

| Field | Needs | Kind |
|---|---|---|
| `final Car? car` | a field `carId` in the same class | forward link |
| `final List<Passenger> passengers` | a field `carId` in `Passenger` (indexed automatically) | backlink |

- **Nested includes.** If passengers had a `country`, `includePassengers((p) => p.includeCountry())` would load it too, to any depth.
- **One batch per level.** Loading 100 cars and their passengers takes two reads, not 101.
- **One object per record.** Two passengers of the same car share a single `Car` instance.
- **Back-references.** A passenger loaded through its car points back at that car: `identical(car.passengers[0].car, car)` is `true`.
- **Entity Framework style fix-up.** `db.passengers.query().includeCar()` also fills `car.passengers` with the passengers in that result. To load the complete list, ask for it: `includeCar((c) => c.includePassengers())`.

## License

MIT. See [LICENSE](https://github.com/haccoo/data_x/blob/main/LICENSE).

## A confession

data_x was started before AI coding assistants were a thing. The engine was sketched, the first benchmarks ran, and then the developer's world-class laziness kicked in and the project waited patiently in a drawer.

It was finished with an AI pair programmer (Claude). The split was fair: the developer decided what to build, designed the API and said "no, do it properly" a lot; the AI wrote the code, the tests and this README, and never once complained about fsync.

Humans set the direction, and the tests decide what is true. If you find a bug, blame the AI first. 😄
