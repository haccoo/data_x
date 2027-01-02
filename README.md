<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/logo-dark.svg">
    <img src="assets/brand/logo-light.svg" alt="data_x" width="420">
  </picture>
</p>

<p align="center"><strong>A fast, crash-safe NoSQL database for Flutter and Dart, with a storage engine written in Rust.</strong></p>

<!-- only: core, flutter -->
data_x gives you two ways to store data on one engine:

- 🗂️ **Tables**: typed entities with ids, indexes, relations, type-safe queries and migrations, like a small ORM.
- 📦 **Boxes**: plain key-value storage without a schema. A `Box` keeps many values under `int` or `String` keys, a `SingleBox` keeps one object, such as your settings.

When it has to choose, data_x picks **consistency first, then safety, then speed**. Every commit goes through a checksummed write-ahead log, so an app crash never loses committed data, and an OS crash never corrupts the file. The speed comes from making that safe path cheap: batching, group commit and zero-copy reads.

```dart
// a table: typed objects and queries
await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan', year: 2021));
final recent = await db.cars.query().yearGreaterThan(2020).get();

// a single box: one object, such as the app's settings
await db.settings.put(const Settings(darkMode: true));

// a box: many values, each under its key
await db.cache.put('cars/1', {'name': 'Red Falcon', 'price': 24000});
```
<!-- /only -->

<!-- add: generator
This is the code generator of data_x. You write plain, immutable Dart classes and one database class, with no annotations; it writes one `<file>.x.dart` part with binary codecs, table schemas, a typed `copyWith`, type-safe index conditions, relation includes and typed deletes. Mistakes such as a missing foreign key fail the build with a message that says how to fix them.
-->

---

## Contents

- [Highlights](#highlights)
- [Benchmarks](#benchmarks)
- [Getting started](#getting-started)
- [Tables and queries](#tables-and-queries)
- [Boxes](#boxes)
- [Watching changes](#watching-changes)
- [Relations and includes](#relations-and-includes)
- [Transactions](#transactions)
- [Schema changes](#schema-changes)
- [Encryption](#encryption)
- [Durability](#durability)
- [Testing](#testing)
- [Backups and damaged files](#backups-and-damaged-files)
- [Maintenance](#maintenance)
- [Platforms](#platforms)
- [How it works](#how-it-works)
- [Example app](#example-app)
- [License](#license)
- [A confession](#a-confession)

---

## Highlights

- 🧩 **Two models, one engine.** Tables and boxes share one file, one transaction log and one transaction scope.
- 🛡️ **Crash-safe by design.** All writes go through a write-ahead log (WAL) whose frames carry checksums that chain from one frame to the next. Recovery replays the log up to the last valid commit. Pages carry CRC32 checksums.
- ✨ **No annotations.** Entities are plain immutable Dart classes. A generator reads your database class and writes codecs, schemas, `copyWith`, typed queries and relation loaders.
- 🎯 **Type-safe queries.** The query's type tracks its stage: index condition → filter → sort → terminal. Index conditions run inside the engine.
- 🔗 **Relations like Entity Framework.** Includes can be nested, each level loads in one batch, and relations point back at the same objects.
- 🔐 **Encryption that covers everything.** Optional AES-256-GCM per page, including keys, indexes and metadata.<!-- only: flutter --> On Flutter the key is created and stored for you in the Keychain, the Android Keystore, libsecret or DPAPI.<!-- /only -->
- 🧰 **Backups and repair.** Copy the database while it is in use, restore a copy in one step, and save every readable record of a damaged file.
- 📡 **Reactive.** You can watch queries, whole boxes, single keys or single fields as streams.
- ⚡ **Disk syncs stay off the UI thread.** Small async writes commit in place without a disk sync; large ones, and every sync, run on an engine-owned writer thread with group commit. Compaction runs on a helper isolate.
- 🚀 **Modern packaging.** The engine is a Dart native asset built by a build hook.<!-- only: flutter --> There is no CocoaPods and no per-platform CMake or Gradle setup for the engine, and Apple platform code ships as a Swift package.<!-- /only -->

---

## Benchmarks

data_x is compared with **Hive CE** and **ObjectBox**, two popular local databases for Flutter, on the same workloads. Each engine runs in fresh files, after a warm-up pass that is discarded. Every number is the **median of 21 runs**.

> Apple M4, 16 GB, macOS 27.3, Flutter 3.50.3, **profile mode**. Lower is better everywhere.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/benchmark/speed-dark.svg">
  <img src="assets/benchmark/speed-light.svg" alt="Speed: batch write, open and read, random reads and individual writes for Hive CE, data_x Box, data_x Table and ObjectBox" width="860">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/benchmark/operations-dark.svg">
  <img src="assets/benchmark/operations-light.svg" alt="Queries and updates: ids in order, unique lookups, range counts, update all, delete half and concurrent writes" width="860">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/benchmark/encryption-dark.svg">
  <img src="assets/benchmark/encryption-light.svg" alt="Encryption, large values and compaction times" width="860">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/benchmark/memory-dark.svg">
  <img src="assets/benchmark/memory-light.svg" alt="Peak memory growth and file size" width="860">
</picture>

<details>
<summary><strong>Exact numbers as tables</strong></summary>

Times are in **ms** and sizes in **MB**; the best value in each row is in bold green. `—` means the engine cannot do it.

### Main metrics

| Metric | Hive CE | data_x Box | data_x Table | ObjectBox |
| --- | ---: | ---: | ---: | ---: |
| Batch write (10,000 objects, one transaction) | 7.26 | $\color{green}{\text{𝟲.𝟭𝟱}}\Rule{0pt}{1em}{0.4em}$ | 12.7 | 17.6 |
| Open & read all 10,000 | 7.33 | 3.17 | 3.13 | $\color{green}{\text{𝟮.𝟰𝟮}}\Rule{0pt}{1em}{0.4em}$ |
| 1,000 random reads | $\color{green}{\text{𝟬.𝟮𝟱}}\Rule{0pt}{1em}{0.4em}$ | 0.64 | 0.59 | 1.37 |
| 200 individual writes (each its own transaction) | 5.52 | $\color{green}{\text{𝟰.𝟮𝟰}}\Rule{0pt}{1em}{0.4em}$ | 5.53 | 802.0 |
| Encrypted batch write | 16.5 | $\color{green}{\text{𝟲.𝟮𝟬}}\Rule{0pt}{1em}{0.4em}$ | 13.1 | — |
| Encrypted open & read | 14.1 | 3.80 | $\color{green}{\text{𝟯.𝟮𝟭}}\Rule{0pt}{1em}{0.4em}$ | — |
| Compaction time | $\color{green}{\text{𝟯.𝟭𝟮}}\Rule{0pt}{1em}{0.4em}$ | 13.1 | 16.5 | — |
| Compaction peak memory (MB) | 3.23 | 0.95 | $\color{green}{\text{𝟬.𝟳𝟬}}\Rule{0pt}{1em}{0.4em}$ | — |
| 32 × 1 MiB batch write | 36.3 | 21.9 | $\color{green}{\text{𝟭𝟵.𝟳}}\Rule{0pt}{1em}{0.4em}$ | 93.7 |
| 32 × 1 MiB reopen & read | 32.8 | $\color{green}{\text{𝟭𝟬.𝟰}}\Rule{0pt}{1em}{0.4em}$ | 10.7 | 22.7 |
| Batch write peak memory (MB) | $\color{green}{\text{𝟰.𝟵𝟭}}\Rule{0pt}{1em}{0.4em}$ | 6.94 | 11.0 | 10.2 |
| Open peak memory (MB) | 4.16 | $\color{green}{\text{𝟬.𝟬𝟱}}\Rule{0pt}{1em}{0.4em}$ | $\color{green}{\text{𝟬.𝟬𝟱}}\Rule{0pt}{1em}{0.4em}$ | 0.11 |
| Open & read peak memory (MB) | $\color{green}{\text{𝟰.𝟯𝟰}}\Rule{0pt}{1em}{0.4em}$ | 6.23 | 6.58 | 8.97 |
| Database size (MB) | $\color{green}{\text{𝟬.𝟴𝟲}}\Rule{0pt}{1em}{0.4em}$ | 1.02 | 2.53 | 3.45 |

### More CRUD and queries

| Metric | Hive CE | data_x Box | data_x Table | ObjectBox |
| --- | ---: | ---: | ---: | ---: |
| Get every id in order (10,000) | $\color{green}{\text{𝟭.𝟬𝟰}}\Rule{0pt}{1em}{0.4em}$ | 4.97 | 4.21 | 9.96 |
| 1,000 lookups by unique email | — | — | $\color{green}{\text{𝟭.𝟱𝟱}}\Rule{0pt}{1em}{0.4em}$ | 2.06 |
| 100 counts over an age range (index) | — | — | $\color{green}{\text{𝟭.𝟯𝟴}}\Rule{0pt}{1em}{0.4em}$ | 21.6 |
| Update all 10,000 (one transaction) | 6.39 | $\color{green}{\text{𝟱.𝟳𝟴}}\Rule{0pt}{1em}{0.4em}$ | 13.6 | 22.1 |
| 200 individual writes, issued at once | 4.67 | $\color{green}{\text{𝟰.𝟮𝟵}}\Rule{0pt}{1em}{0.4em}$ | 6.50 | 819.0 |
| Delete half (one transaction) | 2.10 | $\color{green}{\text{𝟭.𝟲𝟭}}\Rule{0pt}{1em}{0.4em}$ | 5.71 | 13.0 |
| Size after deleting half + compaction (MB) | $\color{green}{\text{𝟬.𝟰𝟳}}\Rule{0pt}{1em}{0.4em}$ | 0.61 | 1.17 | — |

</details>

### Reading the numbers

- **Durability settings differ.** data_x runs with its default `durability: .normal`: the WAL is synced at checkpoints, and the file is never corrupted. Hive CE appends to its file without syncing on every write. ObjectBox syncs every transaction to disk, which explains most of its time for individual writes. With `durability: .full`, data_x also syncs every commit, and concurrent commits share one fsync (group commit).
- **Hive keeps every value decoded in memory.** That is why its random reads and full scans are hard to beat, and also why its memory grows with the data. data_x reads from disk through a page cache, plus an object cache for immutable entities.
- **Encryption is not the same either.** Hive's cipher encrypts values only, with AES-256-CBC per entry, and leaves keys in plain text. data_x encrypts whole pages with AES-256-GCM, so keys, indexes and metadata are encrypted as well.
- **Tables do more work than boxes.** A table write also maintains secondary indexes; the benchmark user has a unique email index and an age index.
- **Memory numbers are approximate.** They are the growth of the process's resident memory, sampled every millisecond while the work runs. Garbage collection can hide growth, so single runs differ a lot.

You can reproduce one run with:

```bash
cd packages/data_x_flutter/example
flutter drive --profile \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/benchmark_test.dart -d macos
# → build/benchmark/results.md and results.json
```

The example app also runs the benchmark on a device: open **Benchmark** on its home screen.

---

## Getting started

### Install

<!-- only: flutter, generator -->
Flutter apps:

```bash
flutter pub add data_x_flutter dev:data_x_generator dev:build_runner
```
<!-- /only -->

<!-- only: core, generator -->
Pure Dart (CLI tools, servers, tests):

```bash
dart pub add data_x_core dev:data_x_generator dev:build_runner
```
<!-- /only -->

<!-- add: generator
Requirements: Dart `^3.14.0`.
-->

<!-- only: flutter -->
Requirements: Dart `^3.14.0`, Flutter `>=3.50.3`, iOS 15, macOS 12, Android API 24. Prebuilt engines ship for iOS, Android, macOS, Linux and Windows.
<!-- /only -->

<!-- add: core
Requirements: Dart `^3.14.0`. Prebuilt engines ship for macOS, Linux, Windows, iOS and Android. In a Flutter app, use [`data_x_flutter`](https://pub.dev/packages/data_x_flutter) instead: the same API, plus the app's directories, secure key storage and lifecycle handling.
-->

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

<!-- only: flutter, generator -->
```dart
final db = Database(); // keep this one object for the whole app
await db.open();       // creates or opens <app support dir>/app.dx

await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan', year: 2021));
final cars = await db.cars.query().get();
print(cars.first.name); // Red Falcon
```
<!-- /only -->

<!-- add: core
```dart
final db = Database('data'); // keep this one object for the whole program
await db.open();             // creates or opens data/app.dx

await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan', year: 2021));
final cars = await db.cars.query().get();
print(cars.first.name); // Red Falcon
```
-->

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

## Boxes

A box needs no id, index or query. Pick by what you store:

| You want to store | Declare |
|---|---|
| one value | `SingleBox<String>` |
| one object | `SingleBox<Settings>` |
| many objects of one class, each under a key | `Box<String, Garage>` |
| anything under a key | `Box<String, dynamic>` |

The value can be a simple type or a class of yours, in both kinds of box. A class needs no base class; the generator handles it:

```dart
class const Garage({required final String address, final int spaces = 0, final List<String> tags = const []});

// in Database:
SingleBox<String> get token => singleBox<String>('token');
SingleBox<Settings> get settings => singleBox<Settings>('settings');
Box<String, Garage> get garages => box<String, Garage>('garages');
Box<String, dynamic> get cache => box<String, dynamic>('cache');
```

### `SingleBox`: one value

```dart
await db.token.put('abc123');
final token = await db.token.get(); // null until something is stored
await db.token.delete();
```

With an object, such as your app's settings:

```dart
final settings = await db.settings.get() ?? const Settings();

// change one field, the others stay as they are
await db.settings.update((s) => (s ?? const Settings()).copyWith(darkMode: true));
```

`update` reads and writes in one step, so two changes at the same time cannot overwrite each other. `s` is null when nothing is stored yet.

### `Box`: many values under keys

Every value is an object of your class:

```dart
await db.garages.put('berlin', const Garage(address: 'Hauptstr. 1', spaces: 40));
await db.garages.putAll({
  'paris': const Garage(address: 'Rue de Lyon 7', spaces: 25),
  'rome': const Garage(address: 'Via Appia 3', tags: ['covered']),
});

final berlin = await db.garages.get('berlin'); // a Garage, or null
print(berlin?.spaces); // 40

final firstTen = await db.garages.entries(limit: 10); // in key order; also from, to, skip and reverse
await db.garages.delete('rome');
```

Or anything, for example cached server responses:

```dart
await db.cache.put('cars/1', {'name': 'Red Falcon', 'price': 24000});
await db.cache.put('updatedAt', DateTime.now());

final cached = await db.cache.get('cars/1');
```

Keys are `String` or `int`. A `dynamic` box holds `null`, `bool`, `int`, `double`, `String`, `Uint8List`, `DateTime`, `Duration`, `List` and `Map`.

## Watching changes

```dart
db.cars.query().watch().listen((cars) => print(cars.length));  // runs again after every change to the table
db.cars.query().watchById(1).listen((car) => print(car?.name)); // one record; null when it is deleted

db.settings.watch().listen((s) => print(s?.language));                   // every change of the object
db.settings.watchField((s) => s.darkMode).listen((dark) => print(dark)); // only when darkMode changes

db.cache.watchKey('cars/1').listen((car) => print(car));    // one key
db.cache.watch().listen((_) => print('the cache changed')); // any change in the box
```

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

## Transactions

Everything inside `write` is one transaction: either all of it is saved or, if the callback throws, nothing.

```dart
await db.write(() async {
  final car = await db.cars.put(const Car(name: 'Blue Whale', model: 'Minivan'));
  await db.passengers.put(Passenger(name: 'Grace', carId: car.id));
  await db.cache.delete('cars'); // the cached list is out of date now
});
```

`write` calls are queued, tables and boxes can be mixed freely inside one, and `writeSync` is the blocking variant.

## Schema changes

Schemas are reconciled every time the database opens:

- New or changed indexes are created and backfilled, and removed ones are dropped.
- A new field reads as its constructor default or `null` in records saved before it existed (see below), and removed fields are skipped.
- A renamed field keeps its stored data with `ix.rename<Car>((x) => x.title, from: 'name')`.
- A field that becomes `ix.ignore`d stops being written; values already on disk are skipped when read.
- When `version` grows, `onUpgrade(from, to)` runs on the next open, with every table usable inside it. It is one transaction: if it throws, nothing it wrote is kept, `open` fails, and the next open runs it again. `compact()` and `checkpoint()` cannot run inside it.
- Opening a database whose stored `version` is newer throws `UnsupportedVersionException` and changes nothing.

### Adding a field

Records that were saved before a field existed have no value for it. Only for those, data_x uses the default from your constructor. Values that were saved are never replaced.

Say a later version of your app adds three fields to `Car`:

```dart
final String fuel = 'petrol', // has a default
final int? seats,             // nullable
required final int doors,     // neither
```

| Field | A car saved before the field was added | A car saved since |
|---|---|---|
| `fuel` | `'petrol'` | its own fuel |
| `seats` | `null` | its own number of seats |
| `doors` | `0` | its own number of doors |

`doors` has no default to fall back to, so it reads as an empty value: `''`, `0`, `false`, an empty list, the first enum value or `DateTime` 1970, depending on the type. Give new fields a default or make them nullable. One incomplete record never makes a whole query fail.

### data_x warns you before data gets lost

In debug mode, data_x remembers the fields your records were stored with and compares them with the class on every open. If a table with data no longer fits, it prints what is wrong and how to fix it:

```
data_x: the stored Car records do not fit the class any more:
  - `title` is new, required and has no default: records saved before it read as an empty value. If you renamed `name`, add `ix.rename<Car>((x) => x.title, from: 'name')`, or its values are lost.
```

It notices new required fields without a default, fields that look renamed without `ix.rename`, changed types, and nullable fields that became required. The warning returns on every open until the class fits or you raise `version` and convert the records in `onUpgrade`. Release builds skip the check. Classes nested inside an entity and box values are not checked.

### Making a field unique

Say car names must be unique from now on, but some databases already hold two cars with the same name. Add `ix.unique<Car>((x) => x.name)`, raise `version` to 2 and remove the duplicates in `onUpgrade`; uniqueness is enforced when it is done.

```dart
@override
Future<void> onUpgrade(int from, int to) async {
  if (from < 2) {
    final seen = <String>{};
    final all = await cars.query().get();
    await cars.deleteAll([for (final c in all) if (!seen.add(c.name)) c.id]); // keeps the first of each name
  }
}
```

If duplicates are left, `open` throws `UniqueViolationException` and the database stays as it was.

## Encryption

One parameter, `encryption:`, says where the key comes from:

<!-- only: flutter -->
```dart
// data_x creates the key and keeps it for you (Flutter)
this : super(name: 'vault', encryption: .managed);
```
<!-- /only -->

```dart
// your own key, asked for on every open
this : super(name: 'vault', encryption: .key(() => .raw(myKeyBytes)));
this : super(name: 'vault', encryption: .key(() async => .passphrase(await askUser())));

// leave it out for a plain database
this : super(name: 'app');
```

<!-- only: flutter -->
| | Key | Where it lives | Device backups |
|---|---|---|---|
| `.managed` | random 256-bit, created on first open | Keychain, Android Keystore, libsecret or DPAPI, never leaves the device | always excluded |
| `.key(...)` | 32 raw bytes, or a passphrase derived with Argon2id | wherever you keep it; the callback runs on every open | included |
| none | — | — | included |

`.managed` needs `data_x_flutter`, because pure Dart has nowhere to keep the key. Its files never go into iCloud or Google backups: a file restored on a new phone without its key could not be opened. To keep any other database out of backups, such as a cache you can download again, pass `excludeFromBackup: true`.

If the stored key is gone, the data cannot be read by anyone. data_x then throws `KeyLostException` and leaves the file alone; whether to start over is your app's decision:

```dart
try {
  await db.open();
} on KeyLostException {
  await db.deleteDatabase(); // deletes the unreadable data for good
  await db.open();
} on KeyUnavailableException {
  // The key is still there, but cannot be read right now (say, the device was not
  // unlocked since it restarted). Try again later and do not delete anything.
}
```
<!-- /only -->

<!-- add: core
The key is 32 raw bytes, or a passphrase that data_x derives with Argon2id. Keep it wherever you like; the callback runs on every open.
-->

Pages are encrypted with AES-256-GCM, using a fresh nonce for each write and the page id as associated data. The WAL is encrypted too. A wrong key is rejected on open, without touching any data.

## Durability

| Mode | fsync | After an app crash | After an OS crash or power loss |
|---|---|---|---|
| `.normal` (default) | at checkpoints | no committed data lost | the newest commits may be lost; never corrupt |
| `.full` | every commit (group-committed) | no committed data lost | no committed data lost |

```dart
this : super(name: 'app', durability: .full);
```

You can also keep the fast default and ask for `.full` only where it matters. When the `await` returns, this write and all earlier ones are on disk:

```dart
await db.write(() async {
  await db.cars.put(const Car(name: 'Silver Arrow', model: 'Coupe'));
}, durability: .full);
```

## Testing

With a directory no platform code is needed, so plain unit tests can use the real database:

```dart
test('stores a car', () async {
  final dir = Directory.systemTemp.createTempSync();
  final db = Database();
  await db.open(directory: dir.path);
  await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan'));
  expect(await db.cars.query().count(), 1);
  await db.close();
  dir.deleteSync(recursive: true);
});
```

<!-- only: flutter -->
Without a directory, or with `encryption: .managed`, the database asks the platform for its folder and its key. `useTestStorage` replaces the platform in unit tests:

```dart
late TestStorage storage;
setUp(() => storage = DataXFlutter.useTestStorage(Directory.systemTemp.createTempSync().path));

test('starts over when the key is lost', () async {
  final db = Database();
  await db.open();
  await db.close();
  storage.keys.clear(); // the next open() throws a KeyLostException
  // storage.available = false; would make it a KeyUnavailableException
  await expectLater(db.open(), throwsA(isA<KeyLostException>()));
});
```
<!-- /only -->

## Backups and damaged files

### Back up and restore

```dart
await db.backupTo('/path/to/backup.dx');    // the app can go on reading and writing
await db.restoreFrom('/path/to/backup.dx'); // replaces everything with the backup
```

- **A backup is one file**, an ordinary data_x database with the same encryption key. Every page is checked while it is copied.
- **A restore checks the backup first.** If it is damaged, has another key or comes from a newer version of your app, `restoreFrom` throws and your current data stays as it is.
- After a restore the database is open again. Streams from `watch` end, so listen again.<!-- only: flutter -->
- With `encryption: .managed` the key never leaves the device, so such a backup can only be restored there.<!-- /only -->

### When the file is damaged

A failing disk can damage any file. data_x notices it by the checksums and throws a `CorruptionException`; it never deletes or changes the file by itself. To do more than that when `open()` fails, override `onCorruption` in your database class:

```dart
@override
Future<CorruptionAction> onCorruption(DamagedDatabase damaged) async {
  print('${damaged.path}: ${damaged.error}'); // the file is there for you to copy or inspect

  final report = await damaged.repair();      // saves every record that can still be read
  print('saved ${report.recovered}, lost ${report.lost}');
  return .retry;                              // open the repaired database
}
```

| Return | What happens |
|---|---|
| `.fail` (default) | `open()` throws, nothing is changed |
| `.retry` | opens the file again, after you repaired it or called `restoreFrom` with your last backup |
| `.startEmpty` | starts with an empty database |

Only the records on damaged pages are lost. The list of tables has a copy; when neither can be read, `repair()` throws and changes nothing.

Damage in a single table may only show up later, in a query. The query throws a `CorruptionException`, and `repair()` of the open database deals with it:

```dart
try {
  cars = await db.cars.query().get();
} on CorruptionException {
  final report = await db.repair(); // closes, repairs and opens again
  print('lost ${report.lost}');
  cars = await db.cars.query().get();
}
```

### When the newest changes are damaged

The newest commits are in the write-ahead log (WAL) until a checkpoint copies them into the file. data_x deals with damage there by itself while opening, so `onCorruption` is not called. Usually a later copy of the same page is there and nothing is lost. Otherwise it opens the last state before the damage and keeps a copy of the files. Override `onWalRecovery` to hear about it:

```dart
@override
void onWalRecovery(WalRecoveryReport report) {
  if (report.lostCommits > 0) {
    print('at least ${report.lostCommits} of the newest commits are lost'); // load them again, tell the user
    print('copy: ${report.original}');
  }
}
```

The database is open by then, and you can use it inside. With `durability: .normal`, a power loss can lead here too; a crash of your app never does.

### Files that were kept

The damaged file is always kept next to the database, as `app.dx.damaged-<date>`. It takes up space, also in the device's backup, so delete it when you no longer need it:

```dart
for (final file in await db.damagedFiles()) {
  print(file.path); // for example, send it to your server first
}
await db.deleteDamagedFiles();
```

## Maintenance

```dart
final report = await db.maintenance.compact(); // gives free pages back to the OS
print('${report.bytesFreed} bytes freed');

db.maintenance.checkpoint();     // copy the WAL into the main file and empty it
db.maintenance.checkIntegrity(); // walks every page and tree
db.maintenance.stats();          // pages, free pages, WAL frames, cache
db.maintenance.releaseMemory();  // empty the page and object caches
db.maintenance.path;             // where the file is
```

<!-- only: flutter -->
With `manageLifecycle: true` (the default in Flutter), data_x checkpoints when the app goes to the background and trims its caches under memory pressure. The checkpoint also empties the WAL file, which can reach about 32 MB (more during heavy writing) while the app is in use: Android backs up no more than 25 MB per app.
<!-- /only -->

---

## Platforms

| Platform | Engine | Secure key storage |
|---|---|---|
| iOS 15+ | native asset | Keychain |
| Android API 24+ | native asset (supports 16 KB page devices) | Android Keystore |
| macOS 12+ | native asset | Keychain |
| Linux | native asset | libsecret |
| Windows | native asset | DPAPI |
| Pure Dart (CLI, server, tests) | native asset | caller passes the key |

Platform code uses Swift Package Manager on iOS and macOS and the current Flutter template defaults on Android.

## How it works

```
Dart (Table / Box API) ──FFI──► data_x_ffi (C ABI) ──► Database
                                                       ├─ Catalog (B+Tree: collection → meta)
                                                       ├─ Collections + index B+Trees (byte keys)
                                                       ├─ 1 writer (group commit) + N snapshot readers
                                                       ├─ Page cache
                                                       ├─ WAL (page images, chained checksums)
                                                       └─ Pager + page cipher (none | AES-256-GCM)
```

- **16 KiB pages.** B+Trees with order-preserving byte keys; large values go to overflow chains.
- **Snapshot readers never block the writer.** A background checkpoint thread copies committed pages into the main file without stopping either side.
- **Batched FFI.** Writes cross the boundary as one packed batch per call, reads in batches too, and records decode straight from native memory.
- **No async runtime in the engine.** Blocking I/O runs only on threads the engine owns.

## Example app

[`packages/data_x_flutter/example`](packages/data_x_flutter/example) is a scenario app. Each screen shows the code it runs:

| Scenario | What it shows |
|---|---|
| Relations & includes | nested includes, back-references, Entity Framework style fix-up |
| Queries | index conditions, filters, sorting, paging, `count()`, with timings; one product watched and changed by id |
| Key-value box | settings in a `SingleBox` that drive the app's theme live, dynamic values and typed notes in a `Box` |
| Transactions & watch | transfers that commit all or nothing, 50 concurrent transfers |
| Maintenance | size on disk, stats, checkpoint, integrity check, compaction |
| Benchmark | the comparison above, on your device |

```bash
cd packages/data_x_flutter/example
flutter run
```

## License

MIT. See [LICENSE](LICENSE).

## A confession

data_x was started before AI coding assistants were a thing. The engine was sketched, the first benchmarks ran, and then the developer's world-class laziness kicked in and the project waited patiently in a drawer.

It was finished with an AI pair programmer (Claude). The split was fair: the developer decided what to build, designed the API and said "no, do it properly" a lot; the AI wrote the code, the tests and this README, and never once complained about fsync.

Humans set the direction, and the tests decide what is true. If you find a bug, blame the AI first. 😄
