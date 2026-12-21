// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// ignore_for_file: type=lint, unused_element, unnecessary_null_comparison, unnecessary_cast

part of 'example.dart';

// **************************************************************************
// DataXGenerator
// **************************************************************************

const Object _dxUnset = Object();

/// Schemas of [NotesDatabase] (generated).
final DataXSchemas _schemas = DataXSchemas(
  tables: <Type, EntitySchema<Object?>>{
    Folder: _folderSchema,
    Note: _noteSchema,
  },
  codecs: <Type, Object>{},
);

// ---- Folder ----

/// Record encoding of [Folder] (generated).
abstract final class $Folder {
  static void encode(Folder e, RecordWriter w) {
    w.field(12511).writeString(e.name);
  }

  static Folder decode(int id, RecordReader r) {
    String? _$name;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 12511:
          _$name = r.input.readString();
        default:
          r.skip();
      }
    }
    return Folder(id: id, name: _$name ?? '');
  }
}

/// `copyWith` of [Folder]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class FolderCopyWith {
  Folder call({int id, String name, List<Note> notes});
}

final class _FolderCopyWith implements FolderCopyWith {
  const _FolderCopyWith(this._v);

  final Folder _v;

  @override
  Folder call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? notes = _dxUnset,
  }) => Folder(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    notes: identical(notes, _dxUnset) ? _v.notes : notes as List<Note>,
  );
}

extension FolderCopyWithExtension on Folder {
  FolderCopyWith get copyWith => _FolderCopyWith(this);
}

/// Table schema of [Folder] (generated).
final EntitySchema<Folder> _folderSchema = EntitySchema<Folder>(
  name: 'Folder',
  idKind: IdKind.int_,
  encode: $Folder.encode,
  decode: (id, r) => $Folder.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$FolderLinked.new,
  indexes: <IndexDef<Folder>>[],
  links: <LinkDef<Folder>>[
    BacklinkDef<Folder, Note>(
      'notes',
      target: () => _noteSchema,
      index: 'folderId',
      inverse: 0,
    ),
  ],
);

/// [Folder] with relations filled in by data_x after loading (generated).
final class _$FolderLinked(Folder e) extends Folder implements DxLinked {
  this : _l0 = e.notes, super(id: e.id, name: e.name, notes: e.notes);

  List<Note> _l0;

  @override
  List<Note> get notes => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as List<Note>;
    }
  }
}

/// Id lookups and index conditions of [Folder] queries (generated).
extension FolderQueryStart on Query<Folder, QStart> {
  Future<Folder?> getById(int id) async => $dxGetByIdSync(this, id);

  Folder? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Folder?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Folder?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  Query<Folder, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Folder, QAfterWhere> idBetween(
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

  Query<Folder, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Folder, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);
}

/// Relation loading of [Folder] queries (generated).
extension FolderIncludes<S extends QAfterSort> on Query<Folder, S> {
  /// Loads [Folder.notes] for every result; [nested] loads relations below it.
  Query<Folder, S> includeNotes([
    Include<Note> Function(Include<Note> notes)? nested,
  ]) => $dxInclude(this, $dxSpec(_folderSchema.links[0], nested));
}

/// Relation loading of [Folder] below an included relation (generated).
extension FolderNestedIncludes on Include<Folder> {
  /// Also loads [Folder.notes]; [nested] loads relations below it.
  Include<Folder> includeNotes([
    Include<Note> Function(Include<Note> notes)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_folderSchema.links[0], nested));
}

/// Typed deletes of [Folder] (generated).
extension FolderTable on EntityTable<Folder> {
  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Note ----

/// Record encoding of [Note] (generated).
abstract final class $Note {
  static void encode(Note e, RecordWriter w) {
    w.field(37968).writeInt(e.folderId);
    w.field(62424).writeString(e.text);
    w.field(56982).writeDateTime(e.createdAt);
  }

  static Note decode(int id, RecordReader r) {
    int? _$folderId;
    String? _$text;
    DateTime? _$createdAt;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 37968:
          _$folderId = r.input.readInt();
        case 62424:
          _$text = r.input.readString();
        case 56982:
          _$createdAt = r.input.readDateTime();
        default:
          r.skip();
      }
    }
    return Note(
      id: id,
      folderId: _$folderId ?? 0,
      text: _$text ?? '',
      createdAt: _$createdAt ?? DateTime.fromMicrosecondsSinceEpoch(0),
    );
  }
}

/// `copyWith` of [Note]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class NoteCopyWith {
  Note call({
    int id,
    int folderId,
    String text,
    DateTime createdAt,
    Folder? folder,
  });
}

final class _NoteCopyWith implements NoteCopyWith {
  const _NoteCopyWith(this._v);

  final Note _v;

  @override
  Note call({
    Object? id = _dxUnset,
    Object? folderId = _dxUnset,
    Object? text = _dxUnset,
    Object? createdAt = _dxUnset,
    Object? folder = _dxUnset,
  }) => Note(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    folderId: identical(folderId, _dxUnset) ? _v.folderId : folderId as int,
    text: identical(text, _dxUnset) ? _v.text : text as String,
    createdAt: identical(createdAt, _dxUnset)
        ? _v.createdAt
        : createdAt as DateTime,
    folder: identical(folder, _dxUnset) ? _v.folder : folder as Folder?,
  );
}

extension NoteCopyWithExtension on Note {
  NoteCopyWith get copyWith => _NoteCopyWith(this);
}

/// Table schema of [Note] (generated).
final EntitySchema<Note> _noteSchema = EntitySchema<Note>(
  name: 'Note',
  idKind: IdKind.int_,
  encode: $Note.encode,
  decode: (id, r) => $Note.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$NoteLinked.new,
  indexes: <IndexDef<Note>>[
    IndexDef<Note>(
      'folderId',
      unique: false,
      multiEntry: false,
      fingerprint: 'int',
      keys: (e) {
        final x = e.folderId;
        return [indexKey((w) => w.indexInt(x))];
      },
    ),
    IndexDef<Note>(
      'createdAt',
      unique: false,
      multiEntry: false,
      fingerprint: 'datetime',
      keys: (e) {
        final x = e.createdAt;
        return [indexKey((w) => w.indexDateTime(x))];
      },
    ),
  ],
  links: <LinkDef<Note>>[
    ForwardLinkDef<Note, Folder>(
      'folder',
      target: () => _folderSchema,
      foreignKey: (e) => e.folderId,
      inverse: 0,
    ),
  ],
);

/// [Note] with relations filled in by data_x after loading (generated).
final class _$NoteLinked(Note e) extends Note implements DxLinked {
  this
    : _l0 = e.folder,
      super(
        id: e.id,
        folderId: e.folderId,
        text: e.text,
        createdAt: e.createdAt,
        folder: e.folder,
      );

  Folder? _l0;

  @override
  Folder? get folder => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as Folder?;
    }
  }
}

/// Id lookups and index conditions of [Note] queries (generated).
extension NoteQueryStart on Query<Note, QStart> {
  Future<Note?> getById(int id) async => $dxGetByIdSync(this, id);

  Note? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Note?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Note?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  Query<Note, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Note, QAfterWhere> idBetween(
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

  Query<Note, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Note, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Note, QAfterWhere> folderIdEqualTo(int value) {
    final k = indexKey((w) => w.indexInt(value));
    return $dxWhereIndex(this, 'folderId', Bound(k), Bound(k));
  }

  Query<Note, QAfterWhere> folderIdBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'folderId',
    Bound(indexKey((w) => w.indexInt(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexInt(upper)), inclusive: includeUpper),
  );

  Query<Note, QAfterWhere> folderIdGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'folderId',
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Note, QAfterWhere> folderIdLessThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'folderId',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
  );

  /// Every entity with a non-null folderId, in index order.
  Query<Note, QAfterWhere> folderIdAny() =>
      $dxWhereIndex(this, 'folderId', Bound.tagStart(3), Bound.tagEnd(3));

  Query<Note, QAfterWhere> createdAtEqualTo(DateTime value) {
    final k = indexKey((w) => w.indexDateTime(value));
    return $dxWhereIndex(this, 'createdAt', Bound(k), Bound(k));
  }

  Query<Note, QAfterWhere> createdAtBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'createdAt',
    Bound(indexKey((w) => w.indexDateTime(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexDateTime(upper)), inclusive: includeUpper),
  );

  Query<Note, QAfterWhere> createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'createdAt',
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Note, QAfterWhere> createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'createdAt',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
  );

  /// Every entity with a non-null createdAt, in index order.
  Query<Note, QAfterWhere> createdAtAny() =>
      $dxWhereIndex(this, 'createdAt', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Relation loading of [Note] queries (generated).
extension NoteIncludes<S extends QAfterSort> on Query<Note, S> {
  /// Loads [Note.folder] for every result; [nested] loads relations below it.
  Query<Note, S> includeFolder([
    Include<Folder> Function(Include<Folder> folder)? nested,
  ]) => $dxInclude(this, $dxSpec(_noteSchema.links[0], nested));
}

/// Relation loading of [Note] below an included relation (generated).
extension NoteNestedIncludes on Include<Note> {
  /// Also loads [Note.folder]; [nested] loads relations below it.
  Include<Note> includeFolder([
    Include<Folder> Function(Include<Folder> folder)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_noteSchema.links[0], nested));
}

/// Typed deletes of [Note] (generated).
extension NoteTable on EntityTable<Note> {
  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}
