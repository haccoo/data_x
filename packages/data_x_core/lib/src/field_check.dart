part of 'data_x.dart';

/// Debug-mode check: do the stored records still fit the entity class?
extension _FieldCheck on DataX {
  /// Compares the fields of [schema] with those of the last debug open and
  /// prints a warning when stored values would silently read as an empty value
  /// or be lost. The new fields are remembered once nothing is wrong or the
  /// version was raised (then `onUpgrade` is the place to deal with it), so a
  /// warning comes back on every open until then.
  ///
  /// Runs inside an `assert`: release builds neither check nor store anything.
  bool _checkFields<T>(EntitySchema<T> schema) {
    if (schema.fields.isEmpty) return true;
    // Another zone's write transaction is open: a write here would throw.
    if (_active != null && _scope == null) return true;
    final meta = box<String, Object?>(_metaBox);
    final key = 'fields:${schema.name}';
    final now = jsonEncode([
      for (final f in schema.fields) [f.id, f.name, f.kind, f.nullable],
    ]);
    final before = meta.getSync(key) as String?;
    if (before == now) return true;
    if (before != null && !_upgrading && (_readTxn((t) => t.info(schema.name))?.count ?? 0) > 0) {
      final stored = [
        for (final f in (jsonDecode(before) as List<Object?>).cast<List<Object?>>())
          FieldDef(f[0] as int, f[1] as String, f[2] as String, nullable: f[3] as bool),
      ];
      final problems = _fieldProblems(schema.name, stored, schema.fields);
      if (problems.isNotEmpty) {
        // ignore: avoid_print
        print(
          'data_x: the stored ${schema.name} records do not fit the class any more:\n'
          '${problems.map((p) => '  - $p\n').join()}'
          '  Make the field nullable, give it a constructor default, or raise `version` and convert the '
          'records in `onUpgrade`; raising `version` also ends this warning (shown in debug mode only).',
        );
        return true;
      }
    }
    meta.putSync(key, now);
    return true;
  }
}

List<String> _fieldProblems(String entity, List<FieldDef> stored, List<FieldDef> fields) {
  final before = {for (final f in stored) f.id: f};
  final gone = [
    for (final s in stored)
      if (!fields.any((f) => f.id == s.id)) s,
  ];
  final problems = <String>[];
  for (final f in fields) {
    final required = !f.nullable && !f.hasDefault;
    final old = before[f.id];
    if (old == null) {
      final from = gone.where((g) => _kindReads(g.kind, f.kind)).firstOrNull;
      if (!required && from == null) continue;
      problems.add(
        [
          required
              ? '`${f.name}` is new, required and has no default: records saved before it read as an empty value.'
              : '`${f.name}` is new and `${from!.name}` is gone.',
          if (from != null)
            'If you renamed `${from.name}`, add '
                "`ix.rename<$entity>((x) => x.${f.name}, from: '${from.name}')`, or its values are lost.",
        ].join(' '),
      );
    } else if (!_kindReads(old.kind, f.kind)) {
      problems.add('`${f.name}` changed from ${old.kind} to ${f.kind}: old values may be lost.');
    } else if (old.nullable && required) {
      problems.add('`${f.name}` was nullable and is now required without a default: null reads as an empty value.');
    }
  }
  return problems;
}

/// Whether values stored as kind [from] read back unchanged as kind [to].
bool _kindReads(String from, String to) {
  if (from == to || from == 'dynamic' || to == 'dynamic') return true;
  if (from.startsWith('List<') && to.startsWith('List<')) {
    return _kindReads(from.substring(5, from.length - 1), to.substring(5, to.length - 1));
  }
  if (from.startsWith('Map<') && to.startsWith('Map<')) {
    final a = from.indexOf(', '), b = to.indexOf(', '); // keys are String or int
    return from.substring(0, a) == to.substring(0, b) &&
        _kindReads(from.substring(a + 2, from.length - 1), to.substring(b + 2, to.length - 1));
  }
  return switch (to) {
    'double' || 'num' => from == 'int' || from == 'double' || from == 'num',
    'String' => from == 'enum',
    _ => false,
  };
}
