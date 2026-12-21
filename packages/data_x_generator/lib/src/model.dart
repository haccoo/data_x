import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import 'types.dart';

/// Whether [e] is the class [name] of data_x_core.
bool isCore(Element? e, String name) =>
    e != null && e.name == name && (e.library?.uri.toString().startsWith('package:data_x_core/') ?? false);

bool isSubclassOfCore(InterfaceElement e, String name) => e.allSupertypes.any((t) => isCore(t.element, name));

/// Id type of an entity class (`int` or `String`), or null when it is no entity.
String? entityIdType(InterfaceElement e) {
  for (final t in e.allSupertypes) {
    if (!isCore(t.element, 'Entity')) continue;
    final k = t.typeArguments.single;
    if (k.isDartCoreInt) return 'int';
    if (k.isDartCoreString) return 'String';
    throw InvalidGenerationSourceError(
      '${e.name} extends Entity<${k.getDisplayString()}>: ids must be int or String',
      element: e,
    );
  }
  return null;
}

DartType? _entityIdDartType(InterfaceElement e) =>
    e.allSupertypes.where((t) => isCore(t.element, 'Entity')).firstOrNull?.typeArguments.single;

/// 16-bit field id of a stored name (FNV-1a, folded); 0 is reserved for the id.
int fieldIdOf(String storedName) {
  var h = 0x811c9dc5;
  for (final c in storedName.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  final id = ((h >> 16) ^ h) & 0xffff;
  return id == 0 ? 1 : id;
}

String decap(String s) => s[0].toLowerCase() + s.substring(1);

String cap(String s) => s[0].toUpperCase() + s.substring(1);

/// A constructor parameter; every one of them fills a field of the same name.
final class ParamModel(final String name, final bool named, final String? defaultValueCode, final DartType type) {
  bool get optional => defaultValueCode != null || type.nullabilitySuffix == NullabilitySuffix.question;

  /// Type as written, for `copyWith` signatures.
  String get typeCode => type.getDisplayString();
}

/// A stored field.
final class FieldModel(final String name, final String storedName, final int fieldId, final StoredType type) {
  IndexModel? index;
}

final class IndexModel(final String name, final bool unique, final bool multiEntry, final StoredType keyType);

/// A relation field (not stored).
final class LinkModel(
  final String field,
  final String targetClass,
  final bool backlink,

  /// Forward: foreign key field of this class. Backlink: index name on the target.
  final String via,
);

/// An entity (table) or a value class (embedded in entities, or a box value).
final class ClassModel(
  final ClassElement element,

  /// `int` / `String` for entities, null for value classes.
  final String? idType,
  final List<ParamModel> params,
  final List<FieldModel> fields,
) {
  final List<LinkModel> links = [];

  bool get isEntity => idType != null;

  String get className => element.name!;

  String get collection => className;

  /// `_carSchema`
  String get schemaVar => '_${decap(className)}Schema';

  FieldModel? field(String name) => fields.where((f) => f.name == name).firstOrNull;
}

Iterable<FieldElement> instanceFields(InterfaceElement cls) sync* {
  final seen = <String>{};
  for (InterfaceElement? c = cls; c != null && !(c.thisType.isDartCoreObject); c = c.supertype?.element) {
    for (final f in c.fields) {
      if (f.isStatic || f.isEnumConstant || f.name == null) continue;
      if (seen.add(f.name!)) yield f;
    }
  }
}

/// Declarations read from `configure(Indexes ix)`.
final class IndexConfig {
  /// class → field → unique
  final Map<String, Map<String, bool>> indexes = {};

  /// class → field → stored name
  final Map<String, Map<String, String>> renames = {};
}

/// Collects `ix.index<T>((x) => x.f)`, `ix.unique<T>(...)` and
/// `ix.rename<T>((x) => x.f, from: 'old')` calls.
final class ConfigureVisitor extends RecursiveAstVisitor<void> {
  final IndexConfig config = IndexConfig();

  @override
  void visitMethodInvocation(MethodInvocation node) {
    super.visitMethodInvocation(node);
    final method = node.methodName.name;
    if (method != 'index' && method != 'unique' && method != 'rename') return;
    final targetType = node.realTarget?.staticType;
    if (targetType is! InterfaceType || !isCore(targetType.element, 'Indexes')) return;

    final typeArg = node.typeArgumentTypes?.firstOrNull;
    if (typeArg is! InterfaceType || typeArg.element.name == null) {
      throw InvalidGenerationSourceError('data_x: give the entity type: ix.$method<Entity>((x) => x.field)');
    }
    final cls = typeArg.element.name!;
    final args = node.argumentList.arguments;
    final lambda = args.firstOrNull;
    final field = lambda is FunctionExpression ? _fieldOf(lambda) : null;
    if (field == null) {
      throw InvalidGenerationSourceError(
        'data_x: ix.$method needs a lambda returning one field, like (x) => x.name (in ${node.toSource()})',
      );
    }
    if (method == 'rename') {
      final from = args.whereType<NamedArgument>().where((a) => a.name.lexeme == 'from').firstOrNull;
      final value = from?.argumentExpression;
      if (value is! SimpleStringLiteral) {
        throw InvalidGenerationSourceError('data_x: ix.rename needs a string literal `from:` (${node.toSource()})');
      }
      (config.renames[cls] ??= {})[field] = value.value;
    } else {
      final fields = config.indexes[cls] ??= {};
      fields[field] = (fields[field] ?? false) || method == 'unique';
    }
  }

  static String? _fieldOf(FunctionExpression f) {
    final body = f.body;
    if (body is! ExpressionFunctionBody) return null;
    final e = body.expression;
    if (e is PrefixedIdentifier) return e.identifier.name;
    if (e is PropertyAccess) return e.propertyName.name;
    return null;
  }
}

/// Parameters and fields of the class's constructor.
(List<ParamModel>, Map<String, FieldElement>) constructorOf(ClassElement cls) {
  final name = cls.name!;
  if (cls.isAbstract) throw InvalidGenerationSourceError('$name must not be abstract', element: cls);
  final ctor = cls.unnamedConstructor;
  if (ctor == null || ctor.isFactory || ctor.isPrivate) {
    throw InvalidGenerationSourceError('$name needs a public unnamed generative constructor', element: cls);
  }
  final fields = {for (final f in instanceFields(cls)) f.name!: f};
  final params = <ParamModel>[];
  for (final p in ctor.formalParameters) {
    final f = fields[p.name];
    if (f == null) {
      throw InvalidGenerationSourceError(
        'constructor parameter "${p.name}" of $name must initialize a field of the same name '
        '(data_x rebuilds and copies instances through the constructor)',
        element: cls,
      );
    }
    // The id field is declared as `K id` in Entity<K>: use the bound type.
    final type = p.name == 'id' ? (_entityIdDartType(cls) ?? f.type) : f.type;
    params.add(ParamModel(p.name!, p.isNamed, p.defaultValueCode, type));
  }
  return (params, fields);
}

/// Analyzes a value class (no id, no relations).
ClassModel analyzeValueClass(ClassElement cls, IndexConfig config, void Function(ClassElement) needsValueClass) {
  final (params, fields) = constructorOf(cls);
  return ClassModel(cls, null, params, _storedFields(cls, params, fields, config, needsValueClass, const {}));
}

/// Analyzes an entity; [entities] maps class name → id type of every table.
ClassModel analyzeEntity(
  ClassElement cls,
  String idType,
  IndexConfig config,
  Map<String, String> entities,
  void Function(ClassElement) needsValueClass,
) {
  final name = cls.name!;
  final (params, fields) = constructorOf(cls);
  if (!params.any((p) => p.name == 'id')) {
    throw InvalidGenerationSourceError('$name needs an `id` constructor parameter (super.id)', element: cls);
  }
  final relationNames = {
    for (final p in params)
      if (p.name != 'id' && _relationTarget(p.type) != null) p.name,
  };
  if (relationNames.isNotEmpty && (cls.isFinal || cls.isSealed || cls.isInterface)) {
    throw InvalidGenerationSourceError(
      '$name has relations, so data_x subclasses it to fill them in after loading: '
      'it must not be final, sealed or interface',
      element: cls,
    );
  }
  final model = ClassModel(
    cls,
    idType,
    params,
    _storedFields(cls, params, fields, config, needsValueClass, {'id', ...relationNames}),
  );
  for (final rel in relationNames) {
    final f = fields[rel]!;
    final (target, isList) = _relationTarget(f.type)!;
    final targetName = target.name!;
    final targetId = entities[targetName];
    if (targetId == null) {
      throw InvalidGenerationSourceError(
        '$name.$rel points to $targetName, which is not a table of this database (add an EntityTable getter)',
        element: f,
      );
    }
    if (isList) {
      // Backlink: entities of the target whose `<thisClass>Id` holds this id.
      final fk = '${decap(name)}Id';
      final fkField = instanceFields(target).where((x) => x.name == fk).firstOrNull;
      if (fkField == null || !_isIdType(fkField.type, idType)) {
        throw InvalidGenerationSourceError(
          '$name.$rel (List<$targetName>) needs a field `$idType $fk` (or `$idType? $fk`) in $targetName',
          element: f,
        );
      }
      model.links.add(LinkModel(rel, targetName, true, fk));
    } else {
      if (f.type.nullabilitySuffix != NullabilitySuffix.question) {
        throw InvalidGenerationSourceError('$name.$rel must be nullable ($targetName?): it is loaded on demand', element: f);
      }
      final fk = '${rel}Id';
      final fkField = model.field(fk);
      if (fkField == null || !_isIdType(fkField.type.dartType, targetId)) {
        throw InvalidGenerationSourceError(
          '$name.$rel ($targetName?) needs a field `$targetId $fk` (or `$targetId? $fk`) in $name',
          element: f,
        );
      }
      model.links.add(LinkModel(rel, targetName, false, fk));
    }
  }
  return model;
}

bool _isIdType(DartType t, String idType) => idType == 'int' ? t.isDartCoreInt : t.isDartCoreString;

/// (entity class, isList) when [t] is an entity or a List of entities.
(ClassElement, bool)? _relationTarget(DartType t) {
  if (t is! InterfaceType) return null;
  if (t.element case final ClassElement c when entityIdType(c) != null) return (c, false);
  if (t.isDartCoreList) {
    final e = t.typeArguments.single;
    if (e is InterfaceType && e.element is ClassElement && entityIdType(e.element) != null) {
      return (e.element as ClassElement, true);
    }
  }
  return null;
}

List<FieldModel> _storedFields(
  ClassElement cls,
  List<ParamModel> params,
  Map<String, FieldElement> fields,
  IndexConfig config,
  void Function(ClassElement) needsValueClass,
  Set<String> skip,
) {
  final name = cls.name!;
  final renames = config.renames[name] ?? const {};
  final out = <FieldModel>[];
  final usedIds = <int, String>{};
  for (final p in params) {
    if (skip.contains(p.name)) continue;
    final f = fields[p.name]!;
    final storedName = renames[p.name] ?? p.name;
    final id = fieldIdOf(storedName);
    if (usedIds[id] case final other?) {
      throw InvalidGenerationSourceError(
        'fields "$other" and "$storedName" of $name hash to the same field id; '
        'rename one, or keep its data with ix.rename',
        element: f,
      );
    }
    usedIds[id] = storedName;
    out.add(FieldModel(p.name, storedName, id, storedTypeOf(f.type, f, needsValueClass)));
  }
  for (final field in renames.keys) {
    if (!out.any((f) => f.name == field)) {
      throw InvalidGenerationSourceError('ix.rename: $name has no stored field "$field"', element: cls);
    }
  }
  return out;
}

/// Attaches indexes from the configuration and implicit foreign key indexes.
void attachIndexes(List<ClassModel> entities, IndexConfig config) {
  final byName = {for (final e in entities) e.className: e};
  void add(ClassModel m, String field, bool unique) {
    final f = m.field(field);
    if (f == null) throw InvalidGenerationSourceError('index: ${m.className} has no stored field "$field"', element: m.element);
    final t = f.type;
    final multi = t is ListType;
    final key = multi ? t.element : t;
    indexEncodingOf(key, m.element); // validates the type
    final existing = f.index;
    f.index = IndexModel(f.storedName, unique || (existing?.unique ?? false), multi, key);
  }

  for (final MapEntry(key: cls, value: fields) in config.indexes.entries) {
    final m = byName[cls];
    if (m == null) throw InvalidGenerationSourceError('index declared on $cls, which is not a table of this database');
    for (final MapEntry(key: field, value: unique) in fields.entries) {
      add(m, field, unique);
    }
  }
  // Backlinks look up the target's foreign key: it is always indexed.
  for (final m in entities) {
    for (final l in m.links.where((l) => l.backlink)) {
      final target = byName[l.targetClass]!;
      if (target.field(l.via)?.index == null) add(target, l.via, false);
    }
  }
}
