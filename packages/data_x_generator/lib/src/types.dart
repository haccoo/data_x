import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import 'model.dart' show entityIdType;

/// How a Dart type is stored.
sealed class StoredType(final DartType dartType) {
  bool get nullable => dartType.nullabilitySuffix == NullabilitySuffix.question || dartType is DynamicType;

  /// Type name without `?`.
  String get name => dartType.getDisplayString().replaceFirst(RegExp(r'\?$'), '');

  /// Statement writing the non-null value [v] as a tagged value to BytesWriter [w].
  String write(String v, String w);

  /// Expression reading a value of this type (or null) from BytesReader [r].
  String read(String r);

  /// Default for a missing non-nullable value.
  String get defaultValue;

  /// How values are stored, for `FieldDef.kind` (data_x_core compares it with
  /// the kind the stored records were written with).
  String get storedKind;

  /// Statement writing [v] (possibly null) when the type is nullable.
  String writeNullable(String v, String w) => nullable ? '$v == null ? $w.writeNull() : ${write(v, w)}' : write(v, w);
}

/// [kind]: int, double, num, bool, String, DateTime, Duration or Uint8List.
final class ScalarType(super.dartType, final String kind) extends StoredType {
  @override
  String get storedKind => kind;

  @override
  String write(String v, String w) => switch (kind) {
    'int' => '$w.writeInt($v)',
    'double' => '$w.writeDouble($v)',
    'num' => '($v is int ? $w.writeInt($v) : $w.writeDouble($v.toDouble()))',
    'bool' => '$w.writeBool($v)',
    'String' => '$w.writeString($v)',
    'DateTime' => '$w.writeDateTime($v)',
    'Duration' => '$w.writeDuration($v)',
    'Uint8List' => '$w.writeBytes($v)',
    _ => throw StateError(kind),
  };

  @override
  String read(String r) => switch (kind) {
    'int' => '$r.readInt()',
    'double' => '$r.readDouble()',
    'num' => '$r.readNum()',
    'bool' => '$r.readBool()',
    'String' => '$r.readString()',
    'DateTime' => '$r.readDateTime()',
    'Duration' => '$r.readDuration()',
    'Uint8List' => '$r.readBytes()',
    _ => throw StateError(kind),
  };

  @override
  String get defaultValue => switch (kind) {
    'int' || 'num' => '0',
    'double' => '0.0',
    'bool' => 'false',
    'String' => "''",
    'DateTime' => 'DateTime.fromMicrosecondsSinceEpoch(0)',
    'Duration' => 'Duration.zero',
    'Uint8List' => 'Uint8List(0)',
    _ => throw StateError(kind),
  };
}

final class EnumType(super.dartType) extends StoredType {
  @override
  String get storedKind => 'enum';

  @override
  String write(String v, String w) => '$w.writeString($v.name)';

  @override
  String read(String r) => '$name.values.asNameMap()[$r.readString()]';

  @override
  String get defaultValue => '$name.values.first';
}

final class EmbeddedType(super.dartType) extends StoredType {
  @override
  String get storedKind => 'object';

  @override
  String write(String v, String w) => '$w.writeObject((rw) => \$$name.encode($v, rw))';

  @override
  String read(String r) => '$r.readObject(\$$name.decode)';

  @override
  String get defaultValue => '\$$name.decode(RecordReader.empty())';
}

final class ListType(super.dartType, final StoredType element, {required final bool isSet}) extends StoredType {
  @override
  String get storedKind => 'List<${element.storedKind}>';

  @override
  String write(String v, String w) => '$w.writeList($v, (w, e) => ${element.writeNullable('e', 'w')})';

  @override
  String read(String r) {
    final elem = element.nullable ? element.read('r') : '${element.read('r')} ?? ${element.defaultValue}';
    final list = '$r.readList<${element.dartType.getDisplayString()}>((r) => $elem)';
    return isSet ? '$list?.toSet()' : list;
  }

  @override
  String get defaultValue =>
      isSet ? '<${element.dartType.getDisplayString()}>{}' : '<${element.dartType.getDisplayString()}>[]';
}

final class MapType(super.dartType, final StoredType key, final StoredType value) extends StoredType {
  @override
  String get storedKind => 'Map<${key.storedKind}, ${value.storedKind}>';

  @override
  String write(String v, String w) =>
      '$w.writeMap($v, (w, k) => ${key.write('k', 'w')}, (w, e) => ${value.writeNullable('e', 'w')})';

  @override
  String read(String r) {
    final v = value.nullable ? value.read('r') : '${value.read('r')} ?? ${value.defaultValue}';
    return '$r.readMap<${key.name}, ${value.dartType.getDisplayString()}>((r) => ${key.read('r')} ?? ${key.defaultValue}, (r) => $v)';
  }

  @override
  String get defaultValue => '<${key.name}, ${value.dartType.getDisplayString()}>{}';
}

final class DynamicStoredType(super.dartType) extends StoredType {
  @override
  String get storedKind => 'dynamic';

  @override
  bool get nullable => true;

  @override
  String write(String v, String w) => '$w.writeDynamic($v)';

  @override
  String read(String r) => '$r.readDynamic()';

  @override
  String get defaultValue => 'null';
}

bool _isLib(InterfaceType t, String uri, String name) =>
    t.element.name == name && t.element.library.uri.toString() == uri;

/// Maps [type] to its storage, or throws with [where] in the message.
/// [valueClass] is called for every class stored as a nested value.
StoredType storedTypeOf(DartType type, Element where, void Function(ClassElement) valueClass) {
  if (type is DynamicType || type.isDartCoreObject) return DynamicStoredType(type);
  if (type is! InterfaceType) {
    throw InvalidGenerationSourceError('data_x cannot store type ${type.getDisplayString()}', element: where);
  }
  if (type.isDartCoreInt) return ScalarType(type, 'int');
  if (type.isDartCoreDouble) return ScalarType(type, 'double');
  if (type.isDartCoreNum) return ScalarType(type, 'num');
  if (type.isDartCoreBool) return ScalarType(type, 'bool');
  if (type.isDartCoreString) return ScalarType(type, 'String');
  if (_isLib(type, 'dart:core', 'DateTime')) return ScalarType(type, 'DateTime');
  if (_isLib(type, 'dart:core', 'Duration')) return ScalarType(type, 'Duration');
  if (_isLib(type, 'dart:typed_data', 'Uint8List')) return ScalarType(type, 'Uint8List');
  if (type.element is EnumElement) return EnumType(type);
  if (type.isDartCoreList || type.isDartCoreSet) {
    return ListType(type, storedTypeOf(type.typeArguments.single, where, valueClass), isSet: type.isDartCoreSet);
  }
  if (type.isDartCoreMap) {
    final key = storedTypeOf(type.typeArguments[0], where, valueClass);
    if (key is! ScalarType || key.nullable || !(key.kind == 'String' || key.kind == 'int')) {
      throw InvalidGenerationSourceError('data_x maps need String or int keys', element: where);
    }
    return MapType(type, key, storedTypeOf(type.typeArguments[1], where, valueClass));
  }
  final element = type.element;
  if (element is ClassElement && !element.isAbstract && !element.library.isInSdk) {
    if (entityIdType(element) != null) {
      throw InvalidGenerationSourceError(
        'data_x stores entities as relations only: use `${element.name}? x` with an id field `xId`, '
        'or `List<${element.name}>` for a backlink',
        element: where,
      );
    }
    valueClass(element);
    return EmbeddedType(type);
  }
  throw InvalidGenerationSourceError('data_x cannot store ${type.getDisplayString()}', element: where);
}

/// How a scalar or enum value is written into an index key.
final class IndexEncoding(
  /// Statement writing the non-null value expression to IndexKeyWriter `w`.
  final String Function(String v) write,

  /// First and last type tag the encoded keys start with.
  final int firstTag,
  final int lastTag,
  final String fingerprint, {

  /// Whether index order is meaningful (range conditions are generated).
  final bool ordered = true,
});

IndexEncoding indexEncodingOf(StoredType t, [Element? where]) => switch (t) {
  ScalarType(kind: 'int') => IndexEncoding((v) => 'w.indexInt($v)', 0x03, 0x03, 'int'),
  ScalarType(kind: 'double') => IndexEncoding((v) => 'w.indexDouble($v)', 0x04, 0x04, 'double'),
  ScalarType(kind: 'num') => IndexEncoding((v) => 'w.indexDouble($v.toDouble())', 0x04, 0x04, 'double'),
  ScalarType(kind: 'bool') => IndexEncoding((v) => 'w.indexBool($v)', 0x01, 0x02, 'bool', ordered: false),
  ScalarType(kind: 'String') => IndexEncoding((v) => 'w.indexString($v)', 0x05, 0x05, 'string'),
  ScalarType(kind: 'DateTime') => IndexEncoding((v) => 'w.indexDateTime($v)', 0x03, 0x03, 'datetime'),
  ScalarType(kind: 'Uint8List') => IndexEncoding((v) => 'w.indexBytes($v)', 0x06, 0x06, 'bytes'),
  EnumType() => IndexEncoding((v) => 'w.indexString($v.name)', 0x05, 0x05, 'enum', ordered: false),
  _ => throw InvalidGenerationSourceError('data_x cannot index ${t.dartType.getDisplayString()}', element: where),
};
