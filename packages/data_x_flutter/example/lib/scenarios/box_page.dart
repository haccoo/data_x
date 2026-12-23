import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../database/database.dart';
import '../example_classes/note.dart';
import '../example_classes/settings.dart';
import 'widgets.dart';

/// Boxes: settings as one object without a key, cached dynamic values under
/// String keys, typed notes under int keys.
class const BoxPage({super.key, required final Database db}) extends StatefulWidget {
  @override
  State<BoxPage> createState() => _BoxPageState();
}

class _BoxPageState extends State<BoxPage> {
  Database get db => widget.db;

  List<MapEntry<String, dynamic>> cached = [];
  List<MapEntry<int, Note>> notes = [];
  int darkModeChanges = 0;
  bool newestFirst = true;
  final _noteText = TextEditingController();
  final _subscriptions = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    // watch() fires after every commit that touches the box.
    _subscriptions
      ..add(db.cache.watch().listen((_) => _loadCache()))
      ..add(db.notes.watch().listen((_) => _loadNotes()))
      // Fires only when darkMode changes, not on every write of the settings.
      ..add(db.settings.watchField((s) => s.darkMode).listen((_) => setState(() => darkModeChanges++)));
    _loadCache();
    _loadNotes();
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _noteText.dispose();
    super.dispose();
  }

  Future<void> _loadCache() async {
    final entries = await db.cache.entries();
    if (mounted) setState(() => cached = entries);
  }

  Future<void> _cacheCar() async {
    final cars = cached.where((e) => e.key.startsWith('cars/')).length;
    await db.cache.putAll({
      'cars/${cars + 1}': {'name': 'Car ${cars + 1}', 'price': 20000 + cars * 1000},
      'updatedAt': DateTime.now(),
    });
  }

  Future<void> _loadNotes() async {
    final entries = await db.notes.entries(reverse: newestFirst);
    if (mounted) setState(() => notes = entries);
  }

  Future<void> _addNote() async {
    final text = _noteText.text.trim();
    if (text.isEmpty) return;
    final keys = await db.notes.keys(reverse: true, limit: 1);
    await db.notes.put((keys.firstOrNull ?? 0) + 1, Note(text: text, createdAt: DateTime.now()));
    _noteText.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Key-value box')),
      body: ListView(
        padding: const .fromLTRB(16, 8, 16, 32),
        children: [
          const Explainer(
            'A SingleBox stores one object without a key, such as the settings. A Box is a sorted map on disk: '
            'many values under String or int keys, dynamic or of one class.',
          ),
          const SectionTitle('Settings · SingleBox<Settings>'),
          Live<Settings?>(() => db.settings.watch(fireImmediately: true), (context, stored) => _settings(stored)),
          SectionTitle(
            'Cache · Box<String, dynamic>',
            trailing: Row(
              mainAxisSize: .min,
              children: [
                TextButton(onPressed: cached.isEmpty ? null : db.cache.deleteAll, child: const Text('Clear')),
                TextButton(onPressed: _cacheCar, child: const Text('Cache a car')),
              ],
            ),
          ),
          CodeBlock(
            cached.isEmpty ? '(empty)' : [for (final e in cached) "'${e.key}': ${e.value}"].join('\n'),
            caption: 'STORED ENTRIES (live, ordered by key)',
          ),
          const SizedBox(height: 8),
          const CodeBlock(
            "await db.cache.put('cars/1', {'name': 'Red Falcon', 'price': 24000});\n"
            "db.cache.watchKey('cars/1')  // one key\n"
            '    .listen((car) => ...);',
            caption: 'CODE',
          ),
          SectionTitle(
            'Notes · Box<int, Note>',
            trailing: TextButton.icon(
              onPressed: () {
                setState(() => newestFirst = !newestFirst);
                _loadNotes();
              },
              icon: Icon(newestFirst ? Icons.arrow_downward : Icons.arrow_upward, size: 18),
              label: Text(newestFirst ? 'newest first' : 'oldest first'),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _noteText,
                  decoration: const InputDecoration(hintText: 'Write a note', border: OutlineInputBorder()),
                  onSubmitted: (_) => _addNote(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(onPressed: _addNote, icon: const Icon(Icons.add)),
            ],
          ),
          const SizedBox(height: 8),
          for (final MapEntry(key: key, value: note) in notes)
            Dismissible(
              key: ValueKey(('note', key)),
              onDismissed: (_) => db.notes.delete(key),
              child: Card(
                margin: const .symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(child: Text('$key')),
                  title: Text(note.text),
                  subtitle: Text(_date(note.createdAt)),
                  trailing: IconButton(
                    icon: Icon(note.pinned ? Icons.push_pin : Icons.push_pin_outlined),
                    onPressed: () => db.notes.put(key, note.copyWith(pinned: !note.pinned)),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          CodeBlock(
            'await db.notes.put(4, Note(text: ..., createdAt: DateTime.now()));\n'
            'await db.notes.entries(reverse: $newestFirst);  // ordered by key',
            caption: 'CODE',
          ),
        ],
      ),
    );
  }

  /// Reads and writes in one step, so quick changes never overwrite each other.
  Future<void> _change(Settings Function(Settings s) change) =>
      db.settings.update((s) => change(s ?? const Settings()));

  Widget _settings(Settings? stored) {
    final s = stored ?? const Settings();
    return Column(
      crossAxisAlignment: .start,
      children: [
        TextFormField(
          key: ValueKey(('userName', s.userName)),
          initialValue: s.userName,
          decoration: const InputDecoration(labelText: 'userName', border: OutlineInputBorder()),
          onFieldSubmitted: (v) => _change((s) => s.copyWith(userName: v)),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: .zero,
          title: const Text('darkMode'),
          subtitle: const Text('The app theme watches this field'),
          value: s.darkMode,
          onChanged: (v) => _change((s) => s.copyWith(darkMode: v)),
        ),
        Row(
          children: [
            const Column(
              crossAxisAlignment: .start,
              children: [
                Text('fontScale'),
                Text('App text size', style: TextStyle(fontSize: 12)),
              ],
            ),
            Expanded(
              child: Slider(
                value: s.fontScale.clamp(0.8, 1.6),
                min: 0.8,
                max: 1.6,
                divisions: 8,
                label: s.fontScale.toStringAsFixed(1),
                onChanged: (v) => _change((s) => s.copyWith(fontScale: v)),
              ),
            ),
            Text(s.fontScale.toStringAsFixed(1)),
          ],
        ),
        Align(
          alignment: .centerRight,
          child: TextButton(
            onPressed: stored == null ? null : db.settings.delete,
            child: const Text('Back to defaults'),
          ),
        ),
        CodeBlock(
          stored == null
              ? 'null  // nothing stored: const Settings() is used'
              : "Settings(userName: '${s.userName}', darkMode: ${s.darkMode}, fontScale: ${s.fontScale})",
          caption: 'STORED OBJECT (live)',
        ),
        const SizedBox(height: 8),
        CodeBlock(
          'await db.settings.update((s) => (s ?? const Settings()).copyWith(darkMode: true));\n'
          'db.settings.watchField((s) => s.darkMode)\n'
          '    .listen((dark) => ...);  // fired $darkModeChanges times',
          caption: 'CODE',
        ),
      ],
    );
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}
