// A small data_x database in pure Dart: a table with an index and a relation,
// a key-value box, a transaction and a query.
//
// `example.x.dart` is written by data_x_generator: `dart run build_runner build`.
// In a Flutter app, depend on data_x_flutter instead (same API, plus app
// directories, key storage and lifecycle handling).
import 'dart:io';

import 'package:data_x_core/data_x_core.dart';

part 'example.x.dart';

/// A note in a folder. `id: 0` lets the database assign the id on put.
class const Note({
  super.id = 0,
  required final int folderId,
  required final String text,
  required final DateTime createdAt,
  final Folder? folder, // forward link through folderId, loaded on demand
}) extends Entity<int>;

/// A folder; its notes are a backlink through `Note.folderId`.
class const Folder({super.id = 0, required final String name, final List<Note> notes = const []}) extends Entity<int>;

class NotesDatabase([final String? path]) extends DataXContext {
  this : super(name: 'notes', directory: path);

  EntityTable<Folder> get folders => table<Folder>();
  EntityTable<Note> get notes => table<Note>();
  Box<String, dynamic> get settings => box<String, dynamic>('settings');

  @override
  void configure(Indexes ix) {
    ix.index<Note>((x) => x.createdAt);
  }

  @override
  DataXSchemas get schemas => _schemas;
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('data_x_example');
  final db = NotesDatabase(dir.path);
  await db.open(); // <dir>/notes.dx

  // Everything in a write() commits together, or not at all.
  await db.write(() async {
    final work = await db.folders.put(const Folder(name: 'Work'));
    await db.notes.putAll([
      Note(folderId: work.id, text: 'Ship 0.1.0', createdAt: DateTime.now()),
      Note(folderId: work.id, text: 'Write the docs', createdAt: DateTime.now()),
    ]);
  });

  // An index condition runs in the engine.
  final lastHour = DateTime.now().subtract(const Duration(hours: 1));
  final recent = await db.notes.query().createdAtGreaterThan(lastHour).get();
  print('${recent.length} notes in the last hour');

  // Includes load relations in one batch per level.
  final folders = await db.folders.query().includeNotes().get();
  for (final folder in folders) {
    print('${folder.name}: ${folder.notes.map((n) => n.text).join(', ')}');
  }

  // A box is a typed or dynamic key-value map.
  await db.settings.put('theme', 'dark');
  print('theme: ${await db.settings.get('theme')}');

  await db.close();
  dir.deleteSync(recursive: true);
}
