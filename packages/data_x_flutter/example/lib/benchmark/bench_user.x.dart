// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// ignore_for_file: type=lint, unused_element, unnecessary_null_comparison, unnecessary_cast

part of 'bench_user.dart';

// **************************************************************************
// DataXGenerator
// **************************************************************************

const Object _dxUnset = Object();

/// Schemas of [BenchDatabase] (generated).
final DataXSchemas _schemas = DataXSchemas(
  tables: <Type, EntitySchema<Object?>>{
    BenchUser: _benchUserSchema,
    BenchBlob: _benchBlobSchema,
  },
  codecs: <Type, Object>{BenchUser: const _$BenchUserCodec()},
);

// ---- BenchUser ----

/// Record encoding of [BenchUser] (generated).
abstract final class $BenchUser {
  static void encode(BenchUser e, RecordWriter w) {
    w.field(12511).writeString(e.name);
    w.field(55616).writeString(e.email);
    w.field(26077).writeInt(e.age);
    w.field(8118).writeList(e.tags, (w, e) => w.writeString(e));
  }

  static BenchUser decode(int id, RecordReader r) {
    String? _$name;
    String? _$email;
    int? _$age;
    List<String>? _$tags;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 12511:
          _$name = r.input.readString();
        case 55616:
          _$email = r.input.readString();
        case 26077:
          _$age = r.input.readInt();
        case 8118:
          _$tags = r.input.readList<String>((r) => r.readString() ?? '');
        default:
          r.skip();
      }
    }
    return BenchUser(
      _$name ?? '',
      id: id,
      email: _$email ?? '',
      age: _$age ?? 0,
      tags: _$tags ?? const [],
    );
  }
}

/// `copyWith` of [BenchUser]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class BenchUserCopyWith {
  BenchUser call({
    String name,
    int id,
    String email,
    int age,
    List<String> tags,
  });
}

final class _BenchUserCopyWith implements BenchUserCopyWith {
  const _BenchUserCopyWith(this._v);

  final BenchUser _v;

  @override
  BenchUser call({
    Object? name = _dxUnset,
    Object? id = _dxUnset,
    Object? email = _dxUnset,
    Object? age = _dxUnset,
    Object? tags = _dxUnset,
  }) => BenchUser(
    identical(name, _dxUnset) ? _v.name : name as String,
    id: identical(id, _dxUnset) ? _v.id : id as int,
    email: identical(email, _dxUnset) ? _v.email : email as String,
    age: identical(age, _dxUnset) ? _v.age : age as int,
    tags: identical(tags, _dxUnset) ? _v.tags : tags as List<String>,
  );
}

extension BenchUserCopyWithExtension on BenchUser {
  BenchUserCopyWith get copyWith => _BenchUserCopyWith(this);
}

/// Table schema of [BenchUser] (generated).
final EntitySchema<BenchUser> _benchUserSchema = EntitySchema<BenchUser>(
  name: 'BenchUser',
  idKind: IdKind.int_,
  encode: $BenchUser.encode,
  decode: (id, r) => $BenchUser.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  fields: const <FieldDef>[
    FieldDef(12511, 'name', 'String'),
    FieldDef(55616, 'email', 'String'),
    FieldDef(26077, 'age', 'int'),
    FieldDef(8118, 'tags', 'List<String>', hasDefault: true),
  ],
  indexes: <IndexDef<BenchUser>>[
    IndexDef<BenchUser>(
      'email',
      unique: true,
      multiEntry: false,
      fingerprint: 'string',
      keys: (e) {
        final x = e.email;
        return [indexKey((w) => w.indexString(x))];
      },
    ),
    IndexDef<BenchUser>(
      'age',
      unique: false,
      multiEntry: false,
      fingerprint: 'int',
      keys: (e) {
        final x = e.age;
        return [indexKey((w) => w.indexInt(x))];
      },
    ),
  ],
  links: <LinkDef<BenchUser>>[],
);

/// Id lookups and index conditions of [BenchUser] queries (generated).
extension BenchUserQueryStart on Query<BenchUser, QStart> {
  Future<BenchUser?> getById(int id) async => $dxGetByIdSync(this, id);

  BenchUser? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<BenchUser?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<BenchUser?> getByIdsSync(Iterable<int> ids) =>
      $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<BenchUser?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<BenchUser, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<BenchUser, QAfterWhere> idBetween(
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

  Query<BenchUser, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<BenchUser, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<BenchUser, QAfterWhere> emailEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'email', Bound(k), Bound(k));
  }

  Query<BenchUser, QAfterWhere> emailBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'email',
    Bound(indexKey((w) => w.indexString(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexString(upper)), inclusive: includeUpper),
  );

  Query<BenchUser, QAfterWhere> emailGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'email',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<BenchUser, QAfterWhere> emailLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'email',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null email, in index order.
  Query<BenchUser, QAfterWhere> emailAny() =>
      $dxWhereIndex(this, 'email', Bound.tagStart(5), Bound.tagEnd(5));

  Query<BenchUser, QAfterWhere> emailStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'email',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }

  Query<BenchUser, QAfterWhere> ageEqualTo(int value) {
    final k = indexKey((w) => w.indexInt(value));
    return $dxWhereIndex(this, 'age', Bound(k), Bound(k));
  }

  Query<BenchUser, QAfterWhere> ageBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'age',
    Bound(indexKey((w) => w.indexInt(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexInt(upper)), inclusive: includeUpper),
  );

  Query<BenchUser, QAfterWhere> ageGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'age',
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<BenchUser, QAfterWhere> ageLessThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'age',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
  );

  /// Every entity with a non-null age, in index order.
  Query<BenchUser, QAfterWhere> ageAny() =>
      $dxWhereIndex(this, 'age', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Writes of [BenchUser] by id (generated).
extension BenchUserTable on EntityTable<BenchUser> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<BenchUser?> update(
    int id,
    BenchUser Function(BenchUser current) change,
  ) => $dxUpdate(this, id, change);

  BenchUser? updateSync(int id, BenchUser Function(BenchUser current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- BenchBlob ----

/// Record encoding of [BenchBlob] (generated).
abstract final class $BenchBlob {
  static void encode(BenchBlob e, RecordWriter w) {
    w.field(15063).writeBytes(e.data);
  }

  static BenchBlob decode(int id, RecordReader r) {
    Uint8List? _$data;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 15063:
          _$data = r.input.readBytes();
        default:
          r.skip();
      }
    }
    return BenchBlob(_$data ?? Uint8List(0), id: id);
  }
}

/// `copyWith` of [BenchBlob]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class BenchBlobCopyWith {
  BenchBlob call({Uint8List data, int id});
}

final class _BenchBlobCopyWith implements BenchBlobCopyWith {
  const _BenchBlobCopyWith(this._v);

  final BenchBlob _v;

  @override
  BenchBlob call({Object? data = _dxUnset, Object? id = _dxUnset}) => BenchBlob(
    identical(data, _dxUnset) ? _v.data : data as Uint8List,
    id: identical(id, _dxUnset) ? _v.id : id as int,
  );
}

extension BenchBlobCopyWithExtension on BenchBlob {
  BenchBlobCopyWith get copyWith => _BenchBlobCopyWith(this);
}

/// Table schema of [BenchBlob] (generated).
final EntitySchema<BenchBlob> _benchBlobSchema = EntitySchema<BenchBlob>(
  name: 'BenchBlob',
  idKind: IdKind.int_,
  encode: $BenchBlob.encode,
  decode: (id, r) => $BenchBlob.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  fields: const <FieldDef>[FieldDef(15063, 'data', 'Uint8List')],
  indexes: <IndexDef<BenchBlob>>[],
  links: <LinkDef<BenchBlob>>[],
);

/// Id lookups and index conditions of [BenchBlob] queries (generated).
extension BenchBlobQueryStart on Query<BenchBlob, QStart> {
  Future<BenchBlob?> getById(int id) async => $dxGetByIdSync(this, id);

  BenchBlob? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<BenchBlob?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<BenchBlob?> getByIdsSync(Iterable<int> ids) =>
      $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<BenchBlob?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<BenchBlob, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<BenchBlob, QAfterWhere> idBetween(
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

  Query<BenchBlob, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<BenchBlob, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);
}

/// Writes of [BenchBlob] by id (generated).
extension BenchBlobTable on EntityTable<BenchBlob> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<BenchBlob?> update(
    int id,
    BenchBlob Function(BenchBlob current) change,
  ) => $dxUpdate(this, id, change);

  BenchBlob? updateSync(int id, BenchBlob Function(BenchBlob current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

/// Box value codec of [BenchUser] (generated).
final class _$BenchUserCodec extends $DxCodec<BenchUser> {
  const _$BenchUserCodec();

  @override
  void encode(BenchUser value, BytesWriter w) {
    final rw = RecordWriter(w);
    rw.field(0).writeInt(value.id);
    $BenchUser.encode(value, rw);
    rw.end();
  }

  @override
  BenchUser decode(BytesReader r) => $BenchUser.decode(0, RecordReader(r));
}
