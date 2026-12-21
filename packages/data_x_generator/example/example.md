# data_x_generator example

Add the packages:

```bash
flutter pub add data_x_flutter dev:data_x_generator dev:build_runner
```

Write plain classes and a database in `lib/database.dart`. Note the `part` line:

```dart
import 'package:data_x_flutter/data_x_flutter.dart';

part 'database.x.dart';

class const Folder({
  super.id = 0,
  required final String name,
  final List<Note> notes = const [], // backlink through Note.folderId
}) extends Entity<int>;

class const Note({
  super.id = 0,
  required final int folderId,
  required final String text,
  required final DateTime createdAt,
  final String draft = '',
  final Folder? folder, // forward link through folderId
}) extends Entity<int>;

class NotesDatabase() extends DataXContext {
  this : super(name: 'notes');

  EntityTable<Folder> get folders => table<Folder>();
  EntityTable<Note> get notes => table<Note>();

  @override
  void configure(Indexes ix) {
    ix.unique<Folder>((x) => x.name);
    ix.index<Note>((x) => x.createdAt);
    ix.ignore<Note>((x) => x.draft);
  }

  @override
  DataXSchemas get schemas => _schemas;
}
```

Generate `lib/database.x.dart`:

```bash
dart run build_runner build
```

Everything below comes from the generated part:

```dart
final db = NotesDatabase();
await db.open();

final work = await db.folders.put(const Folder(name: 'Work'));
final note = await db.notes.put(Note(folderId: work.id, text: 'Ship it', createdAt: DateTime.now()));

// Index conditions, generated per index.
final today = await db.notes.query().createdAtGreaterThan(DateTime.now().subtract(const Duration(days: 1))).get();
final byName = await db.folders.query().nameEqualTo('Work').getFirst();

// Includes, generated per relation.
final folders = await db.folders.query().includeNotes().get();

// Typed copyWith and deletes.
await db.notes.put(note.copyWith(text: 'Shipped'));
await db.notes.delete(note.id);
```
