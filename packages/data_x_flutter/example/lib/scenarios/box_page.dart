import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../database/database.dart';
import '../example_classes/note.dart';
import 'widgets.dart';

/// Key-value boxes: dynamic settings with live keys, typed notes under int keys.
class const BoxPage({super.key, required final Database db}) extends StatefulWidget {
  @override
  State<BoxPage> createState() => _BoxPageState();
}

class _BoxPageState extends State<BoxPage> {
  Database get db => widget.db;

  List<MapEntry<String, dynamic>> settings = [];
  List<MapEntry<int, Note>> notes = [];
  bool newestFirst = true;
  final _noteText = TextEditingController();
  final _subscriptions = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    // watch() fires after every commit that touches the box.
    _subscriptions
      ..add(db.settings.watch().listen((_) => _loadSettings()))
      ..add(db.notes.watch().listen((_) => _loadNotes()));
    _loadSettings();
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

  Future<void> _loadSettings() async {
    final entries = await db.settings.entries();
    if (mounted) setState(() => settings = entries.where((e) => !e.key.startsWith('_')).toList());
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
            'A box is a sorted map stored on disk: no schema, no ids. Values can be dynamic '
            '(null, bool, int, double, String, bytes, DateTime, lists, maps) or a class with a generated codec.',
          ),
          const SectionTitle('Settings · Box<String, dynamic>'),
          _LiveKey<String>(
            db: db,
            settingKey: 'userName',
            builder: (value) => TextFormField(
              key: ValueKey(('userName', value)),
              initialValue: value,
              decoration: const InputDecoration(labelText: 'userName', border: OutlineInputBorder()),
              onFieldSubmitted: (v) => db.settings.put('userName', v),
            ),
          ),
          const SizedBox(height: 4),
          _LiveKey<bool>(
            db: db,
            settingKey: 'darkMode',
            builder: (value) => SwitchListTile(
              contentPadding: .zero,
              title: const Text('darkMode'),
              subtitle: const Text('The app theme watches this key'),
              value: value ?? false,
              onChanged: (v) => db.settings.put('darkMode', v),
            ),
          ),
          _LiveKey<double>(
            db: db,
            settingKey: 'fontScale',
            builder: (value) => Row(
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
                    value: (value ?? 1).clamp(0.8, 1.6),
                    min: 0.8,
                    max: 1.6,
                    divisions: 8,
                    label: (value ?? 1).toStringAsFixed(1),
                    onChanged: (v) => db.settings.put('fontScale', v),
                  ),
                ),
                Text((value ?? 1).toStringAsFixed(1)),
              ],
            ),
          ),
          _LiveKey<int>(
            db: db,
            settingKey: 'launches',
            builder: (value) => ListTile(
              contentPadding: .zero,
              title: const Text('launches'),
              subtitle: Text('${value ?? 0}'),
              trailing: FilledButton.tonal(
                onPressed: () => db.settings.put('launches', (value ?? 0) + 1),
                child: const Text('+1'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          const CodeBlock(
            "await db.settings.put('darkMode', true);\n"
            "db.settings.watchKey('darkMode')  // Stream<dynamic>\n"
            '    .listen((v) => ...);',
            caption: 'CODE',
          ),
          const SizedBox(height: 8),
          CodeBlock(
            [for (final e in settings) "'${e.key}': ${_show(e.value)}  (${e.value.runtimeType})"].join('\n'),
            caption: 'STORED ENTRIES (live)',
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

  static String _show(Object? v) => v is String ? "'$v'" : '$v';

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Rebuilds with the current value of one settings key (watchKey).
class const _LiveKey<T>({
  required final Database db,
  required final String settingKey,
  required final Widget Function(T? value) builder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Live<dynamic>(
    () => db.settings.watchKey(settingKey, fireImmediately: true),
    (context, value) => builder(value is T ? value : null),
  );
}
