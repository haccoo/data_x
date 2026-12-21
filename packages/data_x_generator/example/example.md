# data_x_generator example

**1. Add the packages**

```bash
flutter pub add data_x_flutter dev:data_x_generator dev:build_runner
```

**2. Write plain classes** in `lib/database.dart`, with a `part` line for the generated file:

```dart
import 'package:data_x_flutter/data_x_flutter.dart';

part 'database.x.dart';

class const Todo({
  super.id = 0, // 0 = the database assigns an id on put
  required final String title,
  final bool done = false,
}) extends Entity<int>;

class AppDatabase() extends DataXContext {
  this : super(name: 'todos');

  EntityTable<Todo> get todos => table<Todo>();

  @override
  void configure(Indexes ix) {
    ix.index<Todo>((x) => x.done);
  }

  @override
  DataXSchemas get schemas => _schemas;
}
```

**3. Run the generator**

```bash
dart run build_runner build   # or: dart run build_runner watch
```

It writes `lib/database.x.dart`, which gives you:

```dart
final db = AppDatabase();
await db.open();

// `_schemas`: how Todo is stored, read and indexed.
final todo = await db.todos.put(const Todo(title: 'Buy milk'));

// copyWith, typed per field.
await db.todos.put(todo.copyWith(done: true));

// A query condition for each index in configure.
final open = await db.todos.query().doneEqualTo(false).get();

// A typed delete.
await db.todos.delete(todo.id);
```

If something cannot work, for example a constructor parameter without a matching field, the build fails with a message that says how to fix it.
