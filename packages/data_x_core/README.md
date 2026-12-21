<p align="center">
  <img src="https://raw.githubusercontent.com/hakanberkbalcilar/data_x/main/assets/brand/mark.svg" alt="data_x" width="96">
</p>

# data_x_core

The pure Dart core of [data_x](https://github.com/hakanberkbalcilar/data_x): a fast, crash-safe document database with a storage engine written in Rust.

- **Tables**: typed entities with ids, indexes, relations and type-safe queries.
- **Boxes**: key-value maps with `int` or `String` keys and typed or dynamic values.
- **Crash-safe**: every commit goes through a checksummed write-ahead log.
- **Encryption**: optional AES-256-GCM per page, which covers keys, indexes and metadata.

This package has no Flutter dependency, so it works in CLI tools, servers and tests. **In a Flutter app, use [`data_x_flutter`](https://pub.dev/packages/data_x_flutter) instead.** It re-exports this package and adds app directories, key storage and lifecycle handling.

## Install

```bash
dart pub add data_x_core dev:data_x_generator dev:build_runner
```

The engine is a native asset, built by a Dart build hook. This version ships prebuilt engines for **macOS, iOS and Android**. Linux and Windows engines will come in a later version.

## Usage

Define entities and a database class, then let the generator write the rest:

```dart
import 'package:data_x_core/data_x_core.dart';

part 'database.x.dart';

class const Note({
  super.id = 0, // 0 = assign an id on put
  required final String text,
  required final DateTime createdAt,
}) extends Entity<int>;

class AppDatabase([final String? path]) extends DataXContext {
  this : super(name: 'app', directory: path);

  EntityTable<Note> get notes => table<Note>();
  Box<String, dynamic> get settings => box<String, dynamic>('settings');

  @override
  void configure(Indexes ix) {
    ix.index<Note>((x) => x.createdAt);
  }

  @override
  DataXSchemas get schemas => _schemas;
}
```

```bash
dart run build_runner build
```

```dart
final db = AppDatabase('data');
await db.open(); // data/app.dx

await db.notes.put(Note(text: 'Hello', createdAt: DateTime.now()));

final lastWeek = DateTime.now().subtract(const Duration(days: 7));
final recent = await db.notes.query().createdAtGreaterThan(lastWeek).get();

await db.settings.put('theme', 'dark');

await db.write(() async {
  // everything in here commits together, or not at all
});

await db.close();
```

To encrypt, pass your key; it is asked for on every open:

```dart
this : super(name: 'app', directory: path, encryption: .key(() => .passphrase(secret)));
```

## Learn more

The [data_x README](https://github.com/hakanberkbalcilar/data_x#readme) covers queries, relations and includes, boxes, transactions, watching changes, durability, schema changes, maintenance and benchmarks.
