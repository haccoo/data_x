<p align="center">
  <img src="https://raw.githubusercontent.com/hakanberkbalcilar/data_x/main/assets/brand/mark.svg" alt="data_x" width="96">
</p>

# data_x_flutter

**A fast, crash-safe document database for Flutter, with a storage engine written in Rust.**

[data_x](https://github.com/hakanberkbalcilar/data_x) gives you two ways to store data on one engine:

- **Tables**: typed entities with ids, indexes, relations, type-safe queries and migrations, like a small ORM.
- **Boxes**: key-value maps with `int` or `String` keys and typed or dynamic values.

It is safe first, then fast:
- **Crash-safe.** Every commit goes through a checksummed write-ahead log; an app crash never loses committed data.
- **Never blocks the UI.** Async writes run on an engine thread with group commit.
- **Encryption.** Optional AES-256-GCM per page, with the key kept in the Keychain or the Android Keystore for you.

This package re-exports [`data_x_core`](https://pub.dev/packages/data_x_core) and adds what an app needs: the app's private directories, secure key storage, iOS file protection, backup exclusion, and lifecycle handling.

## Install

```bash
flutter pub add data_x_flutter dev:data_x_generator dev:build_runner
```

| Platform | Minimum | Status in 0.1.0 |
|---|---|---|
| iOS | 15 | supported |
| Android | API 24 | supported |
| macOS | 12 | supported |
| Linux, Windows | — | coming in a later version |

There is no CocoaPods or Gradle setup to do. The engine is a native asset, and the plugin uses Swift Package Manager on iOS and macOS.

## Quick start

```dart
import 'package:data_x_flutter/data_x_flutter.dart';

part 'database.x.dart';

class const Car({
  super.id = 0,
  required final String name,
  final List<Passenger> passengers = const [], // loaded on demand
}) extends Entity<int>;

class const Passenger({
  super.id = 0,
  required final int carId,
  required final String name,
  required final int age,
  final Car? car, // loaded on demand
}) extends Entity<int>;

class Database() extends DataXContext {
  this : super(name: 'app', encryption: .managed); // leave encryption out for a plain database

  EntityTable<Car> get cars => table<Car>();
  EntityTable<Passenger> get passengers => table<Passenger>();
  Box<String, dynamic> get settings => box<String, dynamic>('settings');

  @override
  void configure(Indexes ix) {
    ix.index<Passenger>((x) => x.age);
  }

  @override
  DataXSchemas get schemas => _schemas;
}
```

```bash
dart run build_runner build
```

```dart
final db = Database();
await db.open(); // the app's support directory, key from the Keychain / Keystore

final car = await db.cars.put(const Car(name: 'Red Falcon'));
await db.passengers.put(Passenger(carId: car.id, name: 'Ada', age: 36));

final adults = await db.passengers.query().ageGreaterThan(17).get();

final cars = await db.cars.query().includePassengers().get();
identical(cars.first.passengers.first.car, cars.first); // true

db.settings.watchKey('darkMode').listen((dark) => print(dark));
```

## Options

```dart
this : super(
  name: 'app',
  encryption: .managed,         // or .key(() => yourKey), or leave out for none
  durability: .full,            // sync every commit (default .normal: synced at checkpoints)
  backup: false,                // override where the file goes (iCloud / Google backup)
  protection: .complete,        // iOS data protection class of the files
  manageLifecycle: true,        // checkpoint when backgrounded, trim caches under memory pressure
);
```

With `.managed`, a random 256-bit key is created on first open and kept in the Keychain, the Android Keystore, libsecret or DPAPI. The key never leaves the device, so such databases go to the no-backup directory by default.

## Learn more

The [data_x README](https://github.com/hakanberkbalcilar/data_x#readme) covers queries, nested includes, boxes, transactions, watching changes, schema changes, maintenance and **benchmarks against Hive CE and ObjectBox**. The [example app](https://github.com/hakanberkbalcilar/data_x/tree/main/packages/data_x_flutter/example) shows each feature on its own screen.
