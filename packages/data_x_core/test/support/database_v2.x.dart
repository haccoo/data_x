// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// ignore_for_file: type=lint, unused_element, unnecessary_null_comparison, unnecessary_cast

part of 'database_v2.dart';

// **************************************************************************
// DataXGenerator
// **************************************************************************

const Object _dxUnset = Object();

/// Schemas of [TestDatabaseV2] (generated).
final DataXSchemas _schemas = DataXSchemas(
  tables: <Type, EntitySchema<Object?>>{User: _userSchema},
  codecs: <Type, Object>{},
);

// ---- User ----

/// Record encoding of [User] (generated).
abstract final class $User {
  static void encode(User e, RecordWriter w) {
    w.field(55616).writeString(e.email);
    w.field(12511).writeString(e.name);
    final _$age = e.age;
    if (_$age != null) w.field(26077).writeInt(_$age);
    w.field(8118).writeList(e.tags, (w, e) => w.writeString(e));
  }

  static User decode(int id, RecordReader r) {
    String? _$email;
    String? _$name;
    int? _$age;
    List<String>? _$tags;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 55616:
          _$email = r.input.readString();
        case 12511:
          _$name = r.input.readString();
        case 26077:
          _$age = r.input.readInt();
        case 8118:
          _$tags = r.input.readList<String>((r) => r.readString() ?? '');
        default:
          r.skip();
      }
    }
    return User(
      id: id,
      email: _$email ?? '',
      name: _$name ?? '',
      age: _$age,
      tags: _$tags ?? const [],
    );
  }
}

/// `copyWith` of [User]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class UserCopyWith {
  User call({int id, String email, String name, int? age, List<String> tags});
}

final class _UserCopyWith implements UserCopyWith {
  const _UserCopyWith(this._v);

  final User _v;

  @override
  User call({
    Object? id = _dxUnset,
    Object? email = _dxUnset,
    Object? name = _dxUnset,
    Object? age = _dxUnset,
    Object? tags = _dxUnset,
  }) => User(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    email: identical(email, _dxUnset) ? _v.email : email as String,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    age: identical(age, _dxUnset) ? _v.age : age as int?,
    tags: identical(tags, _dxUnset) ? _v.tags : tags as List<String>,
  );
}

extension UserCopyWithExtension on User {
  UserCopyWith get copyWith => _UserCopyWith(this);
}

/// Table schema of [User] (generated).
final EntitySchema<User> _userSchema = EntitySchema<User>(
  name: 'User',
  idKind: IdKind.int_,
  encode: $User.encode,
  decode: (id, r) => $User.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  fields: const <FieldDef>[
    FieldDef(55616, 'email', 'String'),
    FieldDef(12511, 'name', 'String'),
    FieldDef(26077, 'age', 'int', nullable: true),
    FieldDef(8118, 'tags', 'List<String>', hasDefault: true),
  ],
  indexes: <IndexDef<User>>[
    IndexDef<User>(
      'email',
      unique: true,
      multiEntry: false,
      fingerprint: 'string',
      keys: (e) {
        final x = e.email;
        return [indexKey((w) => w.indexString(x))];
      },
    ),
    IndexDef<User>(
      'name',
      unique: false,
      multiEntry: false,
      fingerprint: 'string',
      keys: (e) {
        final x = e.name;
        return [indexKey((w) => w.indexString(x))];
      },
    ),
  ],
  links: <LinkDef<User>>[],
);

/// Id lookups and index conditions of [User] queries (generated).
extension UserQueryStart on Query<User, QStart> {
  Future<User?> getById(int id) async => $dxGetByIdSync(this, id);

  User? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<User?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<User?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<User?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<User, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<User, QAfterWhere> idBetween(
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

  Query<User, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<User, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<User, QAfterWhere> emailEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'email', Bound(k), Bound(k));
  }

  Query<User, QAfterWhere> emailBetween(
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

  Query<User, QAfterWhere> emailGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'email',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<User, QAfterWhere> emailLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'email',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null email, in index order.
  Query<User, QAfterWhere> emailAny() =>
      $dxWhereIndex(this, 'email', Bound.tagStart(5), Bound.tagEnd(5));

  Query<User, QAfterWhere> emailStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'email',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }

  Query<User, QAfterWhere> nameEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'name', Bound(k), Bound(k));
  }

  Query<User, QAfterWhere> nameBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'name',
    Bound(indexKey((w) => w.indexString(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexString(upper)), inclusive: includeUpper),
  );

  Query<User, QAfterWhere> nameGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'name',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<User, QAfterWhere> nameLessThan(String value, {bool include = false}) =>
      $dxWhereIndex(
        this,
        'name',
        Bound.tagStart(5),
        Bound(indexKey((w) => w.indexString(value)), inclusive: include),
      );

  /// Every entity with a non-null name, in index order.
  Query<User, QAfterWhere> nameAny() =>
      $dxWhereIndex(this, 'name', Bound.tagStart(5), Bound.tagEnd(5));

  Query<User, QAfterWhere> nameStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'name',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }
}

/// Writes of [User] by id (generated).
extension UserTable on EntityTable<User> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<User?> update(int id, User Function(User current) change) =>
      $dxUpdate(this, id, change);

  User? updateSync(int id, User Function(User current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}
