// A todo list in pure Dart: define, open, write, query, update, delete.
//
// `example.x.dart` is written by data_x_generator: `dart run build_runner build`.
import 'dart:io';

import 'package:data_x_core/data_x_core.dart';

part 'example.x.dart';

/// One stored table: every constructor parameter is a field in the database.
class const Todo({
  super.id = 0, // 0 = the database assigns an id on put
  required final String title,
  final bool done = false,
}) extends Entity<int>;

/// One object without a key: a plain class, no id.
class const Settings({final bool darkMode = false, final String language = 'en'});

/// The database: one getter per table or box.
class AppDatabase(String directory) extends DataXContext {
  this : super(name: 'todos', directory: directory);

  EntityTable<Todo> get todos => table<Todo>();
  SingleBox<Settings> get settings => singleBox<Settings>('settings');

  @override
  void configure(Indexes ix) {
    ix.index<Todo>((x) => x.done); // makes doneEqualTo(...) available
  }

  @override
  DataXSchemas get schemas => _schemas; // written by data_x_generator
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('todos');
  final db = AppDatabase(dir.path);
  await db.open(); // creates <dir>/todos.dx

  // put returns the stored entity, with its new id.
  final milk = await db.todos.put(const Todo(title: 'Buy milk'));
  await db.todos.put(const Todo(title: 'Write code'));

  await db.todos.put(milk.copyWith(done: true)); // update
  final open = await db.todos.query().doneEqualTo(false).get();
  print('open: ${open.map((t) => t.title)}'); // open: (Write code)

  await db.todos.delete(milk.id);
  print('left: ${await db.todos.query().count()}'); // left: 1

  // A single box holds one object.
  await db.settings.put(const Settings(darkMode: true));
  print('dark mode: ${(await db.settings.get())?.darkMode}'); // dark mode: true

  await db.close();
  dir.deleteSync(recursive: true);
}
