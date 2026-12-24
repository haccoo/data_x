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
  codecs: <Type, Object>{Settings: const _$SettingsCodec()},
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
  fields: const <FieldDef>[
    FieldDef(11628, 'title', 'String'),
    FieldDef(42626, 'done', 'bool', hasDefault: true),
  ],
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

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Todo?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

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

/// Writes of [Todo] by id (generated).
extension TodoTable on EntityTable<Todo> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Todo?> update(int id, Todo Function(Todo current) change) =>
      $dxUpdate(this, id, change);

  Todo? updateSync(int id, Todo Function(Todo current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Settings ----

/// Record encoding of [Settings] (generated).
abstract final class $Settings {
  static void encode(Settings e, RecordWriter w) {
    w.field(41688).writeBool(e.darkMode);
    w.field(33172).writeString(e.language);
  }

  static Settings decode(RecordReader r) {
    bool? _$darkMode;
    String? _$language;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 41688:
          _$darkMode = r.input.readBool();
        case 33172:
          _$language = r.input.readString();
        default:
          r.skip();
      }
    }
    return Settings(
      darkMode: _$darkMode ?? false,
      language: _$language ?? 'en',
    );
  }
}

/// `copyWith` of [Settings]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class SettingsCopyWith {
  Settings call({bool darkMode, String language});
}

final class _SettingsCopyWith implements SettingsCopyWith {
  const _SettingsCopyWith(this._v);

  final Settings _v;

  @override
  Settings call({
    Object? darkMode = _dxUnset,
    Object? language = _dxUnset,
  }) => Settings(
    darkMode: identical(darkMode, _dxUnset) ? _v.darkMode : darkMode as bool,
    language: identical(language, _dxUnset) ? _v.language : language as String,
  );
}

extension SettingsCopyWithExtension on Settings {
  SettingsCopyWith get copyWith => _SettingsCopyWith(this);
}

/// Box value codec of [Settings] (generated).
final class _$SettingsCodec extends $DxCodec<Settings> {
  const _$SettingsCodec();

  @override
  void encode(Settings value, BytesWriter w) {
    final rw = RecordWriter(w);
    $Settings.encode(value, rw);
    rw.end();
  }

  @override
  Settings decode(BytesReader r) => $Settings.decode(RecordReader(r));

  @override
  bool get immutable => true;
}
