<p align="center">
  <img src="https://raw.githubusercontent.com/hakanberkbalcilar/data_x/main/assets/brand/mark.svg" alt="data_x" width="96">
</p>

# data_x_generator

The code generator of [data_x](https://github.com/hakanberkbalcilar/data_x), a fast, crash-safe document database for Flutter and Dart.

You write plain, immutable Dart classes and one database class, with no annotations. The generator reads them and writes one `<file>.x.dart` part with:

- binary codecs for entities, box values and every class stored inside them
- table schemas and index keys
- a typed `copyWith` for each entity, in which nullable fields can be set to null
- type-safe index conditions such as `ageBetween(18, 65)` or `nameStartsWith('A')`
- relation includes such as `includePassengers((p) => p.includeCountry())`
- typed `delete(id)` / `deleteAll([ids])`

## Install

Add it as a dev dependency, next to [`data_x_flutter`](https://pub.dev/packages/data_x_flutter) (Flutter apps) or [`data_x_core`](https://pub.dev/packages/data_x_core) (pure Dart):

```bash
flutter pub add data_x_flutter dev:data_x_generator dev:build_runner
```

## Usage

Put `part '<file>.x.dart';` in the library that declares your `DataXContext`, then run:

```bash
dart run build_runner build   # or: dart run build_runner watch
```

The generator reads the context's getters (`EntityTable<T>` and `Box<K, V>`) and the body of its `configure` method. `configure` itself never runs:

```dart
@override
void configure(Indexes ix) {
  ix.unique<User>((x) => x.email);                 // unique index
  ix.index<Passenger>((x) => x.age);               // secondary index
  ix.rename<Car>((x) => x.title, from: 'name');    // keep reading data under an old name
  ix.ignore<Car>((x) => x.draft);                  // never stored
  ix.index<BaseEntity>((x) => x.createdAt);        // every table extending BaseEntity
}
```

## Rules it checks

Mistakes fail the build with a message that says how to fix them, so they never reach runtime:

- **Ids:** entities extend `Entity<int>` or `Entity<String>`.
- **Fields:** every constructor parameter must initialize a field of the same name, because objects are rebuilt through the constructor.
- **Forward link:** `final Car? car` needs a `carId` field in the same class.
- **Backlink:** `final List<Passenger> passengers` needs a `carId` field in `Passenger`. That field is indexed automatically.
- **Ignored fields:** a field passed to `ix.ignore` needs a default value or a nullable type.
- **Declarations:** each `configure` declaration must apply to something the context stores.

## Learn more

See the [data_x README](https://github.com/hakanberkbalcilar/data_x#readme) for the whole API.
