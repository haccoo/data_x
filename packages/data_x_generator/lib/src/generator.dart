import 'dart:async';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';

import 'model.dart';
import 'types.dart';

/// Generates, for every `DataXContext` subclass of a library, one part with:
/// record codecs, table schemas, `copyWith`, query conditions, includes, typed
/// deletes, box value codecs and the `_schemas` the context returns.
/// Generated code avoids newer syntax so it compiles in any library.
final class DataXGenerator extends Generator {
  @override
  Future<String?> generate(LibraryReader library, BuildStep buildStep) async {
    final contexts = [
      for (final c in library.classes)
        if (!c.isAbstract && isSubclassOfCore(c, 'DataXContext')) c,
    ];
    if (contexts.isEmpty) return null;
    if (contexts.length > 1) {
      throw InvalidGenerationSourceError(
        'data_x: one DataXContext per library (found ${contexts.map((c) => c.name).join(', ')})',
        element: contexts[1],
      );
    }
    return _ContextGenerator(contexts.single, await _configuration(contexts.single, buildStep)).emit();
  }

  Future<IndexConfig> _configuration(ClassElement context, BuildStep step) async {
    final visitor = ConfigureVisitor();
    final method = context.getMethod('configure');
    if (method == null || method.enclosingElement != context) return visitor.config;
    final node = await step.resolver.astNodeFor(method.firstFragment, resolve: true);
    if (node is MethodDeclaration) node.body.accept(visitor);
    return visitor.config;
  }
}

final class _ContextGenerator(final ClassElement context, final IndexConfig config) {
  final List<ClassModel> entities = [];
  final Map<String, ClassModel> values = {};
  final List<ClassModel> boxValues = [];
  final StringBuffer b = StringBuffer();

  String emit() {
    final tableTypes = <ClassElement>[];
    final boxTypes = <ClassElement>{};
    var hasBoxes = false; // also of values that need no codec
    for (final g in context.getters) {
      final t = g.returnType;
      if (t is! InterfaceType) continue;
      if (isCore(t.element, 'EntityTable')) {
        final e = t.typeArguments.single;
        if (e is! InterfaceType || e.element is! ClassElement || entityIdType(e.element) == null) {
          throw InvalidGenerationSourceError('${g.name}: EntityTable needs a class extending Entity', element: g);
        }
        tableTypes.add(e.element as ClassElement);
      } else if (isCore(t.element, 'Box') || isCore(t.element, 'SingleBox')) {
        hasBoxes = true;
        final v = t.typeArguments.last;
        if (v is InterfaceType && v.element is ClassElement && !v.element.library.isInSdk) {
          boxTypes.add(v.element as ClassElement);
        }
      }
    }
    if (tableTypes.isEmpty && !hasBoxes) {
      throw InvalidGenerationSourceError(
        '${context.name} declares no tables or boxes: add getters like `EntityTable<Car> get cars => table<Car>();`',
        element: context,
      );
    }

    final idTypes = {for (final t in tableTypes) t.name!: entityIdType(t)!};
    final pending = <ClassElement>[];
    void needsValue(ClassElement c) {
      if (!values.containsKey(c.name) && !pending.contains(c)) pending.add(c);
    }

    for (final t in tableTypes) {
      entities.add(analyzeEntity(t, idTypes[t.name]!, config, idTypes, needsValue));
    }
    for (final c in boxTypes) {
      if (entityIdType(c) != null) {
        if (!idTypes.containsKey(c.name)) {
          entities.add(analyzeEntity(c, entityIdType(c)!, config, idTypes, needsValue));
        }
      } else {
        needsValue(c);
      }
    }
    while (pending.isNotEmpty) {
      final c = pending.removeAt(0);
      values[c.name!] = analyzeValueClass(c, config, needsValue);
    }
    attachIndexes(entities.where((e) => idTypes.containsKey(e.className)).toList(), config);
    config.checkAllUsed(context.name!);
    final allModels = {
      for (final m in [...entities, ...values.values]) m.className: m,
    };
    _models = allModels;
    for (final c in boxTypes) {
      boxValues.add(allModels[c.name]!);
    }

    b.writeln('const Object _dxUnset = Object();\n');
    b.writeln('/// Schemas of [${context.name}] (generated).');
    b.writeln('final DataXSchemas _schemas = DataXSchemas(');
    b.writeln('  tables: <Type, EntitySchema<Object?>>{');
    for (final e in entities.where((e) => idTypes.containsKey(e.className))) {
      b.writeln('    ${e.className}: ${e.schemaVar},');
    }
    b.writeln('  },');
    b.writeln('  codecs: <Type, Object>{');
    for (final m in boxValues) {
      b.writeln('    ${m.className}: const _\$${m.className}Codec(),');
    }
    b.writeln('  },');
    b.writeln(');\n');

    for (final m in entities) {
      b.writeln('// ---- ${m.className} ----\n');
      _record(m);
      _copyWith(m);
      if (idTypes.containsKey(m.className)) {
        _schema(m, allModels);
        _queries(m, allModels);
      }
    }
    for (final m in values.values) {
      b.writeln('// ---- ${m.className} ----\n');
      _record(m);
      _copyWith(m);
    }
    for (final m in boxValues) {
      _codec(m);
    }
    return b.toString();
  }

  Map<String, ClassModel> _models = const {};

  static String _var(String field) => '_\$$field';

  // ---- record encoding --------------------------------------------------------------

  void _record(ClassModel m) {
    final c = m.className;
    b.writeln('/// Record encoding of [$c] (generated).');
    b.writeln('abstract final class \$$c {');
    b.writeln('  static void encode($c e, RecordWriter w) {');
    for (final f in m.fields) {
      final writer = 'w.field(${f.fieldId})';
      if (f.type.nullable) {
        b.writeln('    final ${_var(f.name)} = e.${f.name};');
        b.writeln('    if (${_var(f.name)} != null) ${f.type.write(_var(f.name), writer)};');
      } else {
        b.writeln('    ${f.type.write('e.${f.name}', writer)};');
      }
    }
    b.writeln('  }\n');

    final idType = m.idType;
    b.writeln('  static $c decode(${idType == null ? '' : '$idType id, '}RecordReader r) {');
    for (final f in m.fields) {
      final t = f.type is DynamicStoredType ? 'Object?' : '${f.type.name}?';
      b.writeln('    $t ${_var(f.name)};');
    }
    b.writeln('    while (r.nextField()) {');
    b.writeln('      switch (r.fieldId) {');
    if (idType != null) {
      final read = idType == 'int' ? 'readInt' : 'readString';
      b.writeln('        case 0:\n          id = r.input.$read() ?? id;');
    }
    for (final f in m.fields) {
      b.writeln('        case ${f.fieldId}:\n          ${_var(f.name)} = ${f.type.read('r.input')};');
    }
    b.writeln('        default:\n          r.skip();');
    b.writeln('      }');
    b.writeln('    }');
    final args = <String>[];
    for (final p in m.params) {
      final String? expr;
      if (p.name == 'id' && idType != null) {
        expr = 'id';
      } else if (p.ignored) {
        expr = p.defaultValueCode ?? 'null'; // ix.ignore: not stored
      } else if (m.field(p.name) case final f?) {
        expr = f.type.nullable ? _var(f.name) : '${_var(f.name)} ?? ${p.defaultValueCode ?? f.type.defaultValue}';
      } else if (p.optional) {
        expr = null; // relation with a default (or nullable): left to the constructor
      } else {
        expr = _emptyRelation(p.type);
      }
      if (expr == null) continue;
      args.add(p.named ? '${p.name}: $expr' : expr);
    }
    b.writeln('    return $c(${args.join(', ')});');
    b.writeln('  }');
    b.writeln('}\n');
  }

  static String _emptyRelation(DartType t) =>
      t is InterfaceType && t.isDartCoreList ? 'const <${t.typeArguments.single.getDisplayString()}>[]' : 'null';

  // ---- copyWith ---------------------------------------------------------------------

  void _copyWith(ClassModel m) {
    final c = m.className;
    b.writeln('/// `copyWith` of [$c]: unnamed fields keep their value; nullable fields can be set to null.');
    b.writeln('abstract interface class ${c}CopyWith {');
    b.writeln('  $c call({${[for (final p in m.params) '${p.typeCode} ${p.name}'].join(', ')}});');
    b.writeln('}\n');
    b.writeln('final class _${c}CopyWith implements ${c}CopyWith {');
    b.writeln('  const _${c}CopyWith(this._v);\n');
    b.writeln('  final $c _v;\n');
    b.writeln('  @override');
    b.writeln('  $c call({${[for (final p in m.params) 'Object? ${p.name} = _dxUnset'].join(', ')}}) => $c(');
    for (final p in m.params) {
      final v = 'identical(${p.name}, _dxUnset) ? _v.${p.name} : ${p.name} as ${p.typeCode}';
      b.writeln(p.named ? '    ${p.name}: $v,' : '    $v,');
    }
    b.writeln('  );');
    b.writeln('}\n');
    b.writeln('extension ${c}CopyWithExtension on $c {');
    b.writeln('  ${c}CopyWith get copyWith => _${c}CopyWith(this);');
    b.writeln('}\n');
  }

  // ---- schema -----------------------------------------------------------------------

  static String _indexKeyExpr(IndexModel i, String v) => 'indexKey((w) => ${indexEncodingOf(i.keyType).write(v)})';

  void _schema(ClassModel m, Map<String, ClassModel> models) {
    final c = m.className;
    final id = m.idType!;
    b.writeln('/// Table schema of [$c] (generated).');
    b.writeln('final EntitySchema<$c> ${m.schemaVar} = EntitySchema<$c>(');
    b.writeln("  name: '${m.collection}',");
    b.writeln('  idKind: IdKind.${id == 'int' ? 'int_' : 'string'},');
    b.writeln('  encode: \$$c.encode,');
    b.writeln('  decode: (id, r) => \$$c.decode(id as $id, r),');
    b.writeln('  getId: (e) => e.id,');
    b.writeln('  withId: (e, id) => e.copyWith(id: id as $id),');
    if (_immutable(m, models)) b.writeln('  immutable: true,');
    if (m.links.isNotEmpty) b.writeln('  linked: _\$${c}Linked.new,');
    b.writeln('  fields: const <FieldDef>[');
    for (final f in m.fields) {
      final hasDefault = m.params.any((p) => p.name == f.name && p.defaultValueCode != null);
      final args = [
        "${f.fieldId}, '${f.name}', '${f.type.storedKind}'",
        if (f.type.nullable) 'nullable: true',
        if (hasDefault) 'hasDefault: true',
      ];
      b.writeln('    FieldDef(${args.join(', ')}),');
    }
    b.writeln('  ],');
    b.writeln('  indexes: <IndexDef<$c>>[');
    for (final f in m.fields) {
      final i = f.index;
      if (i == null) continue;
      final enc = indexEncodingOf(i.keyType);
      final elemNullable = i.keyType.nullable;
      final fingerprint = i.multiEntry
          ? 'list<${enc.fingerprint}${elemNullable ? '?' : ''}>'
          : '${enc.fingerprint}${elemNullable ? '?' : ''}';
      String one(String v) {
        if (!elemNullable) return _indexKeyExpr(i, v);
        return i.unique
            ? 'if ($v != null) ${_indexKeyExpr(i, v)}'
            : '$v == null ? indexKey((w) => w.indexNull()) : ${_indexKeyExpr(i, v)}';
      }

      final String keys;
      if (i.multiEntry) {
        final list = f.type.nullable ? '(e.${f.name} ?? const [])' : 'e.${f.name}';
        keys = '(e) => [for (final x in $list) ${one('x')}]';
      } else {
        keys = '(e) { final x = e.${f.name}; return [${one('x')}]; }';
      }
      b.writeln(
        "    IndexDef<$c>('${i.name}', unique: ${i.unique}, multiEntry: ${i.multiEntry}, "
        "fingerprint: '$fingerprint', keys: $keys),",
      );
    }
    b.writeln('  ],');
    b.writeln('  links: <LinkDef<$c>>[');
    for (final l in m.links) {
      final target = models[l.targetClass]!;
      final inverse = _inverse(m, l, target);
      final inv = inverse == null ? '' : ', inverse: $inverse';
      if (l.backlink) {
        final index = target.field(l.via)!.index!.name;
        b.writeln(
          "    BacklinkDef<$c, ${l.targetClass}>('${l.field}', target: () => ${target.schemaVar}, index: '$index'$inv),",
        );
      } else {
        b.writeln(
          "    ForwardLinkDef<$c, ${l.targetClass}>('${l.field}', target: () => ${target.schemaVar}, "
          'foreignKey: (e) => e.${l.via}$inv),',
        );
      }
    }
    b.writeln('  ],');
    b.writeln(');\n');
    if (m.links.isNotEmpty) _linked(m);
  }

  /// Position in [target]'s links of the link over the same foreign key that
  /// points back to [m]: a backlink's forward link, a forward link's backlink.
  static int? _inverse(ClassModel m, LinkModel l, ClassModel target) {
    for (var j = 0; j < target.links.length; j++) {
      final t = target.links[j];
      if (t.backlink != l.backlink && t.targetClass == m.className && t.via == l.via) return j;
    }
    return null;
  }

  /// The subclass data_x hands out for included relations: relation fields are
  /// read through slots filled after loading, so they can point back at the
  /// same instances.
  void _linked(ClassModel m) {
    final c = m.className;
    final args = [for (final p in m.params) p.named ? '${p.name}: e.${p.name}' : 'e.${p.name}'].join(', ');
    String typeOf(LinkModel l) => m.params.firstWhere((p) => p.name == l.field).typeCode;
    b.writeln('/// [$c] with relations filled in by data_x after loading (generated).');
    b.writeln('final class _\$${c}Linked($c e) extends $c implements DxLinked {');
    b.writeln(
      '  this : ${[for (var j = 0; j < m.links.length; j++) '_l$j = e.${m.links[j].field}'].join(', ')}, super($args);\n',
    );
    for (var j = 0; j < m.links.length; j++) {
      final l = m.links[j];
      b.writeln('  ${typeOf(l)} _l$j;\n');
      b.writeln('  @override');
      b.writeln('  ${typeOf(l)} get ${l.field} => _l$j;\n');
    }
    b.writeln('  @override');
    b.writeln('  void \$dxSetLink(int link, Object? value) {');
    b.writeln('    switch (link) {');
    for (var j = 0; j < m.links.length; j++) {
      b.writeln('      case $j:');
      b.writeln('        _l$j = value as ${typeOf(m.links[j])};');
    }
    b.writeln('    }');
    b.writeln('  }');
    b.writeln('}\n');
  }

  // ---- queries, includes, deletes ---------------------------------------------------

  void _queries(ClassModel m, Map<String, ClassModel> models) {
    final c = m.className;
    final id = m.idType!;
    final where = 'Query<$c, QAfterWhere>';

    b.writeln('/// Id lookups and index conditions of [$c] queries (generated).');
    b.writeln('extension ${c}QueryStart on Query<$c, QStart> {');
    b.writeln('  Future<$c?> getById($id id) async => \$dxGetByIdSync(this, id);\n');
    b.writeln('  $c? getByIdSync($id id) => \$dxGetByIdSync(this, id);\n');
    b.writeln('  /// Entities for [ids] in order; null where missing.');
    b.writeln('  Future<List<$c?>> getByIds(Iterable<$id> ids) async => \$dxGetByIdsSync(this, ids);\n');
    b.writeln('  List<$c?> getByIdsSync(Iterable<$id> ids) => \$dxGetByIdsSync(this, ids);\n');
    b.writeln('  /// Emits the entity [id] (null while there is none) now when [fireImmediately],');
    b.writeln('  /// and again after every commit that wrote or deleted it.');
    b.writeln('  Stream<$c?> watchById($id id, {bool fireImmediately = true}) =>');
    b.writeln('      \$dxWatchById(this, id, fireImmediately: fireImmediately);\n');
    b.writeln('  $where idEqualTo($id id) => \$dxWhereId(this, id, id);\n');
    b.writeln('  $where idBetween($id lower, $id upper, {bool includeLower = true, bool includeUpper = true}) =>');
    b.writeln('      \$dxWhereId(this, lower, upper, includeLower: includeLower, includeUpper: includeUpper);\n');
    b.writeln('  $where idGreaterThan($id value, {bool include = false}) =>');
    b.writeln('      \$dxWhereId(this, value, null, includeLower: include);\n');
    b.writeln('  $where idLessThan($id value, {bool include = false}) =>');
    b.writeln('      \$dxWhereId(this, null, value, includeUpper: include);\n');
    if (id == 'String') {
      b.writeln('  $where idStartsWith(String prefix) => \$dxWhereIdPrefix(this, prefix);\n');
    }
    for (final f in m.fields) {
      final i = f.index;
      if (i == null) continue;
      final t = i.keyType.name;
      final enc = indexEncodingOf(i.keyType);
      final n = i.multiEntry ? '${f.name}Element' : f.name;
      final idx = "'${i.name}'";
      String key(String v) => _indexKeyExpr(i, v);
      String range(String lo, String hi) => '\$dxWhereIndex(this, $idx, $lo, $hi)';
      b.writeln('  $where ${n}EqualTo($t value) {');
      b.writeln('    final k = ${key('value')};');
      b.writeln('    return ${range('Bound(k)', 'Bound(k)')};');
      b.writeln('  }\n');
      if (enc.ordered) {
        b.writeln('  $where ${n}Between($t lower, $t upper, {bool includeLower = true, bool includeUpper = true}) =>');
        b.writeln(
          '      ${range('Bound(${key('lower')}, inclusive: includeLower)', 'Bound(${key('upper')}, inclusive: includeUpper)')};\n',
        );
        b.writeln('  $where ${n}GreaterThan($t value, {bool include = false}) =>');
        b.writeln('      ${range('Bound(${key('value')}, inclusive: include)', 'Bound.tagEnd(${enc.lastTag})')};\n');
        b.writeln('  $where ${n}LessThan($t value, {bool include = false}) =>');
        b.writeln('      ${range('Bound.tagStart(${enc.firstTag})', 'Bound(${key('value')}, inclusive: include)')};\n');
      }
      b.writeln('  /// Every entity with a non-null ${f.name}${enc.ordered ? ', in index order' : ''}.');
      b.writeln('  $where ${n}Any() => ${range('Bound.tagStart(${enc.firstTag})', 'Bound.tagEnd(${enc.lastTag})')};\n');
      if (i.keyType case ScalarType(kind: 'String')) {
        b.writeln('  $where ${n}StartsWith(String prefix) {');
        b.writeln('    final (lo, hi) = stringPrefixRange(prefix);');
        b.writeln('    return ${range('Bound(lo)', 'hi == null ? Bound.unbounded : Bound(hi, inclusive: false)')};');
        b.writeln('  }\n');
      }
      if (i.keyType.nullable && !i.unique) {
        b.writeln('  $where ${n}IsNull() {');
        b.writeln('    final k = indexKey((w) => w.indexNull());');
        b.writeln('    return ${range('Bound(k)', 'Bound(k)')};');
        b.writeln('  }\n');
      }
    }
    b.writeln('}\n');

    if (m.links.isNotEmpty) {
      b.writeln('/// Relation loading of [$c] queries (generated).');
      b.writeln('extension ${c}Includes<S extends QAfterSort> on Query<$c, S> {');
      for (var j = 0; j < m.links.length; j++) {
        final l = m.links[j];
        final t = l.targetClass;
        b.writeln('  /// Loads [$c.${l.field}] for every result; [nested] loads relations below it.');
        b.writeln('  Query<$c, S> include${cap(l.field)}([Include<$t> Function(Include<$t> ${l.field})? nested]) =>');
        b.writeln('      \$dxInclude(this, \$dxSpec(${m.schemaVar}.links[$j], nested));\n');
      }
      b.writeln('}\n');
      b.writeln('/// Relation loading of [$c] below an included relation (generated).');
      b.writeln('extension ${c}NestedIncludes on Include<$c> {');
      for (var j = 0; j < m.links.length; j++) {
        final l = m.links[j];
        final t = l.targetClass;
        b.writeln('  /// Also loads [$c.${l.field}]; [nested] loads relations below it.');
        b.writeln('  Include<$c> include${cap(l.field)}([Include<$t> Function(Include<$t> ${l.field})? nested]) =>');
        b.writeln('      \$dxIncludeAlso(this, \$dxSpec(${m.schemaVar}.links[$j], nested));\n');
      }
      b.writeln('}\n');
    }

    b.writeln('/// Writes of [$c] by id (generated).');
    b.writeln('extension ${c}Table on EntityTable<$c> {');
    b.writeln('  /// Replaces the entity [id] with what [change] returns for the stored one, and');
    b.writeln('  /// returns it; null (and [change] is not called) when there is none. Reading and');
    b.writeln('  /// writing are one transaction: changes made at the same time are all kept.');
    b.writeln('  Future<$c?> update($id id, $c Function($c current) change) => \$dxUpdate(this, id, change);\n');
    b.writeln('  $c? updateSync($id id, $c Function($c current) change) => \$dxUpdateSync(this, id, change);\n');
    b.writeln('  /// Deletes the entity [id]; returns whether it existed.');
    b.writeln('  Future<bool> delete($id id) => \$dxDelete(this, id);\n');
    b.writeln('  bool deleteSync($id id) => \$dxDeleteSync(this, id);\n');
    b.writeln('  /// Deletes [ids] in one transaction, or every entity when [ids] is null;');
    b.writeln('  /// returns how many were deleted.');
    b.writeln('  Future<int> deleteAll([Iterable<$id>? ids]) => \$dxDeleteAll(this, ids);\n');
    b.writeln('  int deleteAllSync([Iterable<$id>? ids]) => \$dxDeleteAllSync(this, ids);');
    b.writeln('}\n');
  }

  // ---- box value codecs -------------------------------------------------------------

  void _codec(ClassModel m) {
    final c = m.className;
    b.writeln('/// Box value codec of [$c] (generated).');
    b.writeln('final class _\$${c}Codec extends \$DxCodec<$c> {');
    b.writeln('  const _\$${c}Codec();\n');
    b.writeln('  @override');
    b.writeln('  void encode($c value, BytesWriter w) {');
    b.writeln('    final rw = RecordWriter(w);');
    if (m.idType case final id?) {
      b.writeln('    rw.field(0).${id == 'int' ? 'writeInt' : 'writeString'}(value.id);');
    }
    b.writeln('    \$$c.encode(value, rw);');
    b.writeln('    rw.end();');
    b.writeln('  }\n');
    b.writeln('  @override');
    final idArg = switch (m.idType) {
      'int' => '0, ',
      'String' => "'', ",
      _ => '',
    };
    b.writeln('  $c decode(BytesReader r) => \$$c.decode(${idArg}RecordReader(r));');
    if (_immutable(m, _models)) {
      b.writeln('\n  @override');
      b.writeln('  bool get immutable => true;');
    }
    b.writeln('}\n');
  }

  /// Whether every value of [m] is deeply immutable, so data_x may share one
  /// decoded instance between reads (object cache): all instance fields are
  /// final (and not late), and stored fields hold only immutable types — no
  /// List, Set, Map, Uint8List or dynamic anywhere inside.
  static bool _immutable(ClassModel m, Map<String, ClassModel> models, [Set<String>? seen]) {
    seen ??= {};
    if (!seen.add(m.className)) return true; // a cycle: decided by the outer call
    for (final f in instanceFields(m.element)) {
      if (!f.isOriginDeclaration && !f.isOriginDeclaringFormalParameter) continue; // getters
      if (!f.isFinal || f.isLate) return false;
    }
    bool immutableType(StoredType t) => switch (t) {
      ScalarType(:final kind) => kind != 'Uint8List',
      EnumType() => true,
      EmbeddedType() => switch (models[t.name]) {
        final ClassModel e => _immutable(e, models, seen),
        null => false,
      },
      ListType() || MapType() || DynamicStoredType() => false,
    };
    return m.fields.every((f) => immutableType(f.type));
  }
}
