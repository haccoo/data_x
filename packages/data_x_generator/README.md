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

Write plain, immutable classes; every constructor parameter becomes a stored field. A class that gets its own table extends `Entity<int>` or `Entity<String>`, the type of its id. Other classes extend nothing.

```dart
// database.dart
import 'package:data_x_flutter/data_x_flutter.dart';

part 'database.x.dart'; // written by step 3

// goes into a table, so it has an id
class const Car({
  super.id = 0,                   // 0 = data_x assigns the next id
  required final String name,
  required final String model,
  final String color = 'unknown', // optional, with a default
  final int? year,                // optional, null when not given
}) extends Entity<int>;

// one object, no id
class const Settings({
  final bool darkMode = false,
  final String language = 'en',
  final int fontSize = 14,
});
```

### 2. Define the database

In the same file, write one class with a getter for everything you want to store:

```dart
class Database([final String? path]) extends DataXContext {
  this : super(name: 'app', version: 1, directory: path);

  EntityTable<Car> get cars => table<Car>();                             // many cars, with queries
  SingleBox<Settings> get settings => singleBox<Settings>('settings');   // one object
  Box<String, dynamic> get cache => box<String, dynamic>('cache');       // many values, each under a key

  @override
  void configure(Indexes ix) {
    ix.index<Car>((x) => x.year); // makes queries by year fast
  }

  @override
  DataXSchemas get schemas => _schemas; // written by step 3
}
```

### 3. Generate the code

```bash
dart run build_runner build
```

This writes `database.x.dart`. Run it again whenever you change a stored class or the database class.

### 4. Open it and use it

```dart
final db = Database(); // keep this one object for the whole app
await db.open();       // creates or opens <app support dir>/app.dx

await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan', year: 2021));
final cars = await db.cars.query().get();
print(cars.first.name); // Red Falcon
```

`open()` can be called from several places: calls at the same time share one opening, and on an open database it does nothing. If it fails, call it again.

<details>
<summary><strong>Large project? Make code generation faster</strong></summary>

By default the generator looks at every file of your project. Name the one with your database class in `build.yaml`, next to `pubspec.yaml`:

```yaml
targets:
  $default:
    builders:
      data_x_generator:data_x:
        generate_for: [lib/database.dart]
```
</details>

---

## Tables and queries

### Add, read, change, delete

```dart
// add: put returns the car with its new id
final car = await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan', year: 2021));

// read one, or all
final same = await db.cars.query().getById(car.id); // null if there is none
final all = await db.cars.query().get();

// change
await db.cars.update(car.id, (c) => c.copyWith(color: 'red'));

// delete
await db.cars.delete(car.id);
```

There are three ways to write a record:

| Call | Use it to |
|---|---|
| `put(car)` | add a car, or replace the whole stored one with the same id |
| `update(id, (c) => ...)` | change some fields; it works on the record as it is now, so a change made elsewhere is kept |
| `putIfAbsent(car)` | add a car only if its id is not taken; returns whether it did |

`putAll([...])` and `deleteAll([ids])` write many records in one go. Every async method has a `…Sync` twin (`getSync`, `putSync`, …).

### Find records

A query is built in this order, and every step is optional:

```dart
final cars = await db.cars
    .query()
    .yearBetween(2015, 2025)          // 1. one index condition: fast, runs in the engine
    .filter((c) => c.color == 'red')  // 2. any other condition, written in Dart
    .sortBy((c) => c.name)            // 3. the order
    .get(limit: 20);                  // 4. what you want: get, getFirst, count, watch or deleteAll
```

Some more examples:

```dart
final newest = await db.cars.query().yearGreaterThan(2020).getFirst();
final sedans = await db.cars.query().filter((c) => c.model == 'Sedan').count();

// delete everything that matches
await db.cars.query().yearLessThan(2000).deleteAll();
await db.cars.query().filter((c) => c.color == 'unknown').deleteAll();
```

- **Index conditions** exist for every field you index in `configure`. For `year` they are `yearEqualTo`, `yearBetween`, `yearGreaterThan`, `yearLessThan`, `yearAny` and `yearIsNull`; text fields also have `…StartsWith` and list fields `…Element…`. The id always has them: `idEqualTo`, `idBetween`, ….
- **Filters** need no index, but look at every record the index condition left.
- **Reads run on the isolate that calls them**, async ones too. A few records take microseconds; load a very large result page by page (`limit`, `skip`) or in another isolate, which can open the same database.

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
