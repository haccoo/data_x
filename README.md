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
- 📦 **Boxes**: plain key-value maps with `int` or `String` keys and typed or dynamic values, no schema.

When it has to choose, data_x picks **consistency first, then safety, then speed**. Every commit goes through a checksummed write-ahead log, so an app crash never loses committed data, and an OS crash never corrupts the file. The speed comes from making that safe path cheap: batching, group commit and zero-copy reads.

```dart
final cars = await db.cars
    .query()
    .includePassengers((p) => p.includeCountry().includeLicense())
    .get();

identical(cars.first.passengers.first.car, cars.first); // true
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
- [Relations and includes](#relations-and-includes)
- [Boxes](#boxes)
- [Transactions](#transactions)
- [Watching changes](#watching-changes)
- [Encryption](#encryption)
- [Durability](#durability)
- [Schema changes](#schema-changes)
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
- 📡 **Reactive.** You can watch queries, whole boxes or single keys as streams.
- ⚡ **Never blocks the UI thread.** Async writes run on an engine-owned writer thread with group commit. Compaction runs on a helper isolate.
- 🚀 **Modern packaging.** The engine is a Dart native asset built by a build hook.<!-- only: flutter --> There is no CocoaPods and no per-platform CMake or Gradle setup for the engine, and Apple platform code ships as a Swift package.<!-- /only -->

---

## Benchmarks

data_x is compared with **Hive CE** and **ObjectBox**, two popular local databases for Flutter, on the same workloads. Each engine runs in fresh files, after a warm-up pass that is discarded.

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
| Batch write (10,000 objects, one transaction) | 7.30 | $\color{green}{\text{𝟱.𝟳𝟭}}\Rule{0pt}{1em}{0.4em}$ | 12.9 | 17.7 |
| Open & read all 10,000 | 9.26 | 3.73 | 3.07 | $\color{green}{\text{𝟮.𝟰𝟬}}\Rule{0pt}{1em}{0.4em}$ |
| 1,000 random reads | $\color{green}{\text{𝟬.𝟰𝟮}}\Rule{0pt}{1em}{0.4em}$ | 0.59 | 0.59 | 1.51 |
| 200 individual writes (each its own transaction) | 5.69 | $\color{green}{\text{𝟯.𝟴𝟯}}\Rule{0pt}{1em}{0.4em}$ | 6.01 | 819.1 |
| Encrypted batch write | 16.6 | $\color{green}{\text{𝟱.𝟳𝟮}}\Rule{0pt}{1em}{0.4em}$ | 12.8 | — |
| Encrypted open & read | 15.3 | $\color{green}{\text{𝟯.𝟯𝟭}}\Rule{0pt}{1em}{0.4em}$ | 3.63 | — |
| Compaction time | $\color{green}{\text{𝟯.𝟱𝟳}}\Rule{0pt}{1em}{0.4em}$ | 14.3 | 18.3 | — |
| Compaction peak memory (MB) | 3.33 | $\color{green}{\text{𝟬.𝟯𝟲}}\Rule{0pt}{1em}{0.4em}$ | 0.83 | — |
| 32 × 1 MiB batch write | 51.3 | $\color{green}{\text{𝟮𝟰.𝟴}}\Rule{0pt}{1em}{0.4em}$ | 39.6 | 104.9 |
| 32 × 1 MiB reopen & read | 41.7 | $\color{green}{\text{𝟭𝟬.𝟳}}\Rule{0pt}{1em}{0.4em}$ | 12.6 | 22.3 |
| Batch write peak memory (MB) | $\color{green}{\text{𝟰.𝟳𝟴}}\Rule{0pt}{1em}{0.4em}$ | 7.36 | 11.0 | 11.1 |
| Open peak memory (MB) | 0.72 | $\color{green}{\text{𝟬.𝟬𝟬}}\Rule{0pt}{1em}{0.4em}$ | 0.05 | 0.13 |
| Open & read peak memory (MB) | 0.98 | $\color{green}{\text{𝟬.𝟬𝟬}}\Rule{0pt}{1em}{0.4em}$ | 6.58 | 8.98 |
| Database size (MB) | $\color{green}{\text{𝟬.𝟴𝟲}}\Rule{0pt}{1em}{0.4em}$ | 1.02 | 2.53 | 3.45 |

### More CRUD and queries

| Metric | Hive CE | data_x Box | data_x Table | ObjectBox |
| --- | ---: | ---: | ---: | ---: |
| Get every id in order (10,000) | $\color{green}{\text{𝟭.𝟬𝟴}}\Rule{0pt}{1em}{0.4em}$ | 4.88 | 4.14 | 9.54 |
| 1,000 lookups by unique email | — | — | $\color{green}{\text{𝟭.𝟰𝟱}}\Rule{0pt}{1em}{0.4em}$ | 1.96 |
| 100 counts over an age range (index) | — | — | $\color{green}{\text{𝟭.𝟰𝟳}}\Rule{0pt}{1em}{0.4em}$ | 20.7 |
| Update all 10,000 (one transaction) | 7.65 | $\color{green}{\text{𝟳.𝟭𝟯}}\Rule{0pt}{1em}{0.4em}$ | 14.2 | 20.1 |
| 200 individual writes, issued at once | 4.90 | $\color{green}{\text{𝟯.𝟲𝟱}}\Rule{0pt}{1em}{0.4em}$ | 6.43 | 835.9 |
| Delete half (one transaction) | 2.67 | $\color{green}{\text{𝟭.𝟲𝟮}}\Rule{0pt}{1em}{0.4em}$ | 7.43 | 25.6 |
| Size after deleting half + compaction (MB) | $\color{green}{\text{𝟬.𝟰𝟳}}\Rule{0pt}{1em}{0.4em}$ | 0.61 | 1.17 | — |

</details>

### Reading the numbers

- **Durability settings differ.** data_x runs with its default `durability: .normal`: the WAL is synced at checkpoints, and the file is never corrupted. Hive CE appends to its file without syncing on every write. ObjectBox syncs every transaction to disk, which explains most of its time for individual writes. With `durability: .full`, data_x also syncs every commit, and concurrent commits share one fsync (group commit).
- **Hive keeps every value decoded in memory.** That is why its random reads and full scans are hard to beat, and also why its memory grows with the data. data_x reads from disk through a page cache, plus an object cache for immutable entities.
- **Encryption is not the same either.** Hive's cipher encrypts values only, with AES-256-CBC per entry, and leaves keys in plain text. data_x encrypts whole pages with AES-256-GCM, so keys, indexes and metadata are encrypted as well.
- **Tables do more work than boxes.** A table write also maintains secondary indexes; the benchmark user has a unique email index and an age index.
- **Memory numbers are approximate.** They are the growth of the process's resident memory, sampled every millisecond while the work runs. Garbage collection can hide growth, which is how `0.00` values appear.

You can reproduce the run with:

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
Requirements: Dart `^3.14.3`.
-->

<!-- only: flutter -->
Requirements: Dart `^3.14.3`, Flutter `>=3.50.3`, iOS 15, macOS 12, Android API 24. Prebuilt engines ship for iOS, Android and macOS; Linux and Windows follow in a later version.
<!-- /only -->

<!-- add: core
Requirements: Dart `^3.14.3`. Prebuilt engines ship for macOS, iOS and Android; Linux and Windows follow in a later version. In a Flutter app, use [`data_x_flutter`](https://pub.dev/packages/data_x_flutter) instead: the same API, plus the app's directories, secure key storage and lifecycle handling.
-->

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

<!-- only: flutter, generator -->
```dart
final db = Database();
await db.open(); // <app support dir>/app.dx

await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan'));
```
<!-- /only -->

<!-- add: core
```dart
final db = Database('data');
await db.open(); // data/app.dx

await db.cars.put(const Car(name: 'Red Falcon', model: 'Sedan'));
```
-->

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

## Boxes

Boxes are sorted maps on disk. Values can be dynamic (`null`, `bool`, `int`, `double`, `String`, `Uint8List`, `DateTime`, `Duration`, `List`, `Map`) or any class; classes get a generated codec.

```dart
Box<String, dynamic> get settings => box<String, dynamic>('settings');
Box<int, Note> get notes => box<int, Note>('notes');
```

```dart
await db.settings.put('darkMode', true);
final dark = await db.settings.get('darkMode');

await db.notes.putAll({1: note1, 2: note2});
final newest = await db.notes.entries(reverse: true, limit: 10); // ordered by key
await db.notes.deleteAll([1, 2]);
```

## Transactions

Everything inside `write` is one transaction. If the callback throws, every write in it is rolled back.

```dart
await db.write(() async {
  final from = (await db.accounts.query().getById(a))!;
  if (from.balance < cents) throw InsufficientFunds();
  await db.accounts.put(from.copyWith(balance: from.balance - cents));
  final to = (await db.accounts.query().getById(b))!;
  await db.accounts.put(to.copyWith(balance: to.balance + cents));
  await db.transfers.put(Transfer(fromId: a, toId: b, amount: cents, at: DateTime.now()));
});
```

`write` calls are queued, tables and boxes can be mixed freely inside one, and `writeSync` is the blocking variant.

## Watching changes

```dart
db.cars.query().watch().listen((cars) => ...);          // re-runs after every commit to the table
db.settings.watchKey('darkMode').listen((v) => ...);    // one key
db.notes.watch().listen((_) => ...);                    // any change in the box
```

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

## Schema changes

Schemas are reconciled every time the database opens:

- New or changed indexes are created and backfilled, and removed ones are dropped.
- New fields read as `null` or their constructor default, and removed fields are skipped.
- A renamed field keeps its stored data with `ix.rename<Car>((x) => x.title, from: 'name')`.
- A field that becomes `ix.ignore`d stops being written; values already on disk are skipped when read.
- When `version` grows, `onUpgrade(from, to)` runs once, with every table usable inside it.

## Maintenance

```dart
final dx = db.dataX;
final report = await dx.compact(); // gives free pages back to the OS
print('${report.bytesFreed} bytes freed');

dx.checkpoint(wait: true);         // copy the WAL into the main file
dx.checkIntegrity();               // walks every page and tree
dx.stats();                        // pages, free pages, WAL frames, cache
dx.releaseMemory();                // empty the page and object caches
```

<!-- only: flutter -->
With `manageLifecycle: true` (the default in Flutter), data_x checkpoints when the app goes to the background and trims its caches under memory pressure.
<!-- /only -->

---

## Platforms

| Platform | Engine | Secure key storage | Status |
|---|---|---|---|
| iOS 15+ | native asset | Keychain | verified (simulator) |
| Android API 24+ | native asset, 16 KiB page aligned | Android Keystore | verified (emulator) |
| macOS 12+ | native asset | Keychain | verified |
| Linux | native asset | libsecret | engine compiles; app not yet verified |
| Windows | native asset | DPAPI | engine compiles; app not yet verified |
| Pure Dart (CLI, server, tests) | native asset | caller passes the key | verified |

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
| Queries | index conditions, filters, sorting, paging, `count()`, with timings |
| Key-value box | dynamic settings that drive the app's theme live, typed notes |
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
