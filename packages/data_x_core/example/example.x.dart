// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// ignore_for_file: type=lint, unused_element, unnecessary_null_comparison, unnecessary_cast

part of 'example.dart';

// **************************************************************************
// DataXGenerator
// **************************************************************************

const Object _dxUnset = Object();

/// Schemas of [AppDatabase] (generated).
final DataXSchemas _schemas = DataXSchemas(
  tables: <Type, EntitySchema<Object?>>{Todo: _todoSchema},
  codecs: <Type, Object>{},
);

// ---- Todo ----

/// Record encoding of [Todo] (generated).
abstract final class $Todo {
  static void encode(Todo e, RecordWriter w) {
    w.field(11628).writeString(e.title);
    w.field(42626).writeBool(e.done);
  }

  static Todo decode(int id, RecordReader r) {
    String? _$title;
    bool? _$done;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 11628:
          _$title = r.input.readString();
        case 42626:
          _$done = r.input.readBool();
        default:
          r.skip();
      }
    }
    return Todo(id: id, title: _$title ?? '', done: _$done ?? false);
  }
}

/// `copyWith` of [Todo]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class TodoCopyWith {
  Todo call({int id, String title, bool done});
}

final class _TodoCopyWith implements TodoCopyWith {
  const _TodoCopyWith(this._v);

  final Todo _v;

  @override
  Todo call({
    Object? id = _dxUnset,
    Object? title = _dxUnset,
    Object? done = _dxUnset,
  }) => Todo(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    title: identical(title, _dxUnset) ? _v.title : title as String,
    done: identical(done, _dxUnset) ? _v.done : done as bool,
  );
}

extension TodoCopyWithExtension on Todo {
  TodoCopyWith get copyWith => _TodoCopyWith(this);
}

/// Table schema of [Todo] (generated).
final EntitySchema<Todo> _todoSchema = EntitySchema<Todo>(
  name: 'Todo',
  idKind: IdKind.int_,
  encode: $Todo.encode,
  decode: (id, r) => $Todo.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  indexes: <IndexDef<Todo>>[
    IndexDef<Todo>(
      'done',
      unique: false,
      multiEntry: false,
      fingerprint: 'bool',
      keys: (e) {
        final x = e.done;
        return [indexKey((w) => w.indexBool(x))];
      },
    ),
  ],
  links: <LinkDef<Todo>>[],
);

/// Id lookups and index conditions of [Todo] queries (generated).
extension TodoQueryStart on Query<Todo, QStart> {
  Future<Todo?> getById(int id) async => $dxGetByIdSync(this, id);

  Todo? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Todo?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Todo?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  Query<Todo, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Todo, QAfterWhere> idBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereId(
    this,
    lower,
    upper,
    includeLower: includeLower,
    includeUpper: includeUpper,
  );

  Query<Todo, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Todo, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Todo, QAfterWhere> doneEqualTo(bool value) {
    final k = indexKey((w) => w.indexBool(value));
    return $dxWhereIndex(this, 'done', Bound(k), Bound(k));
  }

  /// Every entity with a non-null done.
  Query<Todo, QAfterWhere> doneAny() =>
      $dxWhereIndex(this, 'done', Bound.tagStart(1), Bound.tagEnd(2));
}

/// Typed deletes of [Todo] (generated).
extension TodoTable on EntityTable<Todo> {
  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}
