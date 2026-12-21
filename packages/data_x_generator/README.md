<p align="center">
  <img src="https://raw.githubusercontent.com/hakanberkbalcilar/data_x/main/assets/brand/mark.svg" alt="data_x" width="120">
</p>

<p align="center"><strong>A fast, crash-safe document database for Flutter and Dart, with a storage engine written in Rust.</strong></p>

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

Requirements: Dart `^3.14.3`.

### 1. Define entities

Entities are immutable classes that extend `Entity<int>` or `Entity<String>`. Every constructor parameter becomes a stored field of the same name.

```dart
import 'package:data_x_flutter/data_x_flutter.dart';

class const Car({
  super.id = 0,                         // 0 = assign an id on put
  required final String name,
  required final String model,
  final List<Passenger> passengers = const [], // backlink, loaded on demand
}) extends Entity<int>;

class const Passenger({
  super.id = 0,
  required final int carId,             // foreign key of `car`
  required final String name,
  required final int age,
  final Car? car,                       // forward link, loaded on demand
}) extends Entity<int>;
```

### 2. Define the database

```dart
import 'package:data_x_flutter/data_x_flutter.dart';

part 'database.x.dart';

class Database([final String? path]) extends DataXContext {
  this : super(name: 'app', version: 1, directory: path);

  EntityTable<Car> get cars => table<Car>();
  EntityTable<Passenger> get passengers => table<Passenger>();
  Box<String, dynamic> get settings => box<String, dynamic>('settings');

  @override
  void configure(Indexes ix) {
    ix.unique<Car>((x) => x.name);
    ix.index<Passenger>((x) => x.age);
  }

  @override
  DataXSchemas get schemas => _schemas;
}
```

The generator reads the getters and the body of `configure`; `configure` itself never runs.

#### What `configure` can declare

| Call | Effect |
|---|---|
| `ix.index<T>((x) => x.f)` | secondary index; conditions on `f` run in the engine (every element of a `List`) |
| `ix.unique<T>((x) => x.f)` | index whose non-null values must be unique |
| `ix.rename<T>((x) => x.f, from: 'old')` | keeps reading data stored under the old field name |
| `ix.ignore<T>((x) => x.f)` | never stores `f`; it reads back as its constructor default (or null) |

`T` can also be a base class. A declaration on it applies to every stored class that extends or implements it:

```dart
abstract class const Audited({super.id = 0, required final DateTime createdAt, final String? editedBy})
    extends Entity<int>;

class const Article({super.id = 0, required super.createdAt, super.editedBy, required final String title})
    extends Audited;

@override
void configure(Indexes ix) {
  ix.index<Audited>((x) => x.createdAt);  // in every table whose entity extends Audited
  ix.ignore<Audited>((x) => x.editedBy);  // kept in memory, never written
}
```

`ix.ignore` also works on classes stored in boxes or inside entities. An ignored field needs a default value or a nullable type, because data_x rebuilds objects through their constructor.

### 3. Generate and open

```bash
dart run build_runner build
```

```dart
final db = Database();
await db.open(); // <app support dir>/app.dx

await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan'));
```

---

## Tables and queries

```dart
// put / putAll return the stored entities, with their assigned ids.
final [red, blue] = await db.cars.putAll(const [
  Car(name: 'Red Falcon', model: 'Sedan'),
  Car(name: 'Blue Whale', model: 'Minivan'),
]);

await db.cars.put(red.copyWith(model: 'Coupé')); // update
await db.cars.delete(blue.id);                   // generated typed delete

final byId = await db.cars.query().getById(red.id);
```

The query's type tracks its stage, so the steps can only be chained in this order:

```dart
final adults = await db.passengers
    .query()
    .ageBetween(18, 65)                 // 1. one index condition, runs in the engine
    .filter((p) => p.name.startsWith('A')) // 2. any number of filters, run in Dart
    .sortBy((p) => p.name)              // 3. sort, in Dart
    .get(limit: 20, skip: 0);           // 4. get / getFirst / count / watch / deleteAll

final total = await db.passengers.query().ageGreaterThan(30).count(); // reads index keys only
```

- Index conditions are generated per index: `xEqualTo`, `xBetween`, `xGreaterThan`, `xLessThan`, `xAny`, `xStartsWith`, `xIsNull`, `xElement…` for list fields, and `idEqualTo`/`idBetween`/… on the primary key.
- `limit` and `skip` are pushed down into the engine whenever nothing has to run in Dart.
- Every async method has a `…Sync` twin (`getSync`, `putSync`, …).

## Relations and includes

Relations follow one build-time rule, so nothing is guessed at runtime:

| Field | Needs | Kind |
|---|---|---|
| `final Car? car` | a field `carId` in the same class | forward link |
| `final List<Passenger> passengers` | a field `carId` in `Passenger` (indexed automatically) | backlink |

Relation fields are not stored. A query loads them when you ask for them, and includes can be nested:

```dart
final cars = await db.cars
    .query()
    .includePassengers((p) => p
        .includeCountry((c) => c.includeCities())
        .includeLicense())
    .get();
```

- **One batch per level.** Loading 100 cars and their passengers takes two reads, not 101.
- **One object per record.** Two passengers from the same country share a single `Country` instance.
- **Back-references.** A passenger loaded through its car points back at that car: `identical(car.passengers[0].car, car)` is `true`.
- **Entity Framework style fix-up.** `db.passengers.query().includeCar()` also fills `car.passengers` with the passengers in that result. To load the complete list, ask for it: `includeCar((c) => c.includePassengers())`.

## License

MIT. See [LICENSE](https://github.com/hakanberkbalcilar/data_x/blob/main/LICENSE).

## A confession

data_x was started before AI coding assistants were a thing. The engine was sketched, the first benchmarks ran, and then the developer's world-class laziness kicked in and the project waited patiently in a drawer.

It was finished with an AI pair programmer (Claude). The split was fair: the developer decided what to build, designed the API and said "no, do it properly" a lot; the AI wrote the code, the tests and this README, and never once complained about fsync.

Humans set the direction, and the tests decide what is true. If you find a bug, blame the AI first. 😄
