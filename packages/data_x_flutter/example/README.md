# data_x example: a todo list

A complete Flutter app in two files. It stores todos, shows them live, and updates and deletes them.

**1. Add the packages**

```bash
flutter pub add data_x_flutter material_ui dev:data_x_generator dev:build_runner
```

**2. Describe the data** in `lib/database.dart`

```dart
import 'package:data_x_flutter/data_x_flutter.dart';

part 'database.x.dart';

/// One stored table: every constructor parameter is a field in the database.
class const Todo({
  super.id = 0, // 0 = the database assigns an id on put
  required final String title,
  final bool done = false,
}) extends Entity<int>;

/// The database: one getter per table.
class AppDatabase() extends DataXContext {
  this : super(name: 'todos');

  EntityTable<Todo> get todos => table<Todo>();

  @override
  void configure(Indexes ix) {
    ix.index<Todo>((x) => x.done); // makes doneEqualTo(...) available
  }

  @override
  DataXSchemas get schemas => _schemas; // written by data_x_generator
}
```

**3. Generate the code** (writes `lib/database.x.dart`)

```bash
dart run build_runner build
```

**4. Use it** in `lib/main.dart`

```dart
import 'package:material_ui/material_ui.dart';

import 'database.dart';

final db = AppDatabase();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await db.open(); // creates todos.dx in the app's private storage
  runApp(const MaterialApp(home: TodoPage()));
}

class const TodoPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Todos')),
    // watch() emits the list again after every change to the table.
    body: StreamBuilder(
      stream: db.todos.query().watch(),
      builder: (context, snapshot) => ListView(
        children: [
          for (final todo in snapshot.data ?? const <Todo>[])
            CheckboxListTile(
              title: Text(todo.title),
              value: todo.done,
              onChanged: (_) => db.todos.put(todo.copyWith(done: !todo.done)),
              secondary: IconButton(icon: const Icon(Icons.delete), onPressed: () => db.todos.delete(todo.id)),
            ),
        ],
      ),
    ),
    floatingActionButton: FloatingActionButton(
      onPressed: () => db.todos.put(Todo(title: 'Todo ${DateTime.now().second}')),
      child: const Icon(Icons.add),
    ),
  );
}
```

Queries use the indexes you declare in `configure`:

```dart
final open = await db.todos.query().doneEqualTo(false).get();
final finished = await db.todos.query().doneEqualTo(true).count();
```

## The app in this folder

This folder holds a larger app with one screen per feature: relations and includes, queries, key-value boxes, transactions, maintenance, and a benchmark against Hive CE and ObjectBox. Run it with `flutter run`.
