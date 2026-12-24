// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// ignore_for_file: type=lint, unused_element, unnecessary_null_comparison, unnecessary_cast

part of 'database.dart';

// **************************************************************************
// DataXGenerator
// **************************************************************************

const Object _dxUnset = Object();

/// Schemas of [TestDatabase] (generated).
final DataXSchemas _schemas = DataXSchemas(
  tables: <Type, EntitySchema<Object?>>{
    Person: _personSchema,
    User: _userSchema,
    Team: _teamSchema,
    Member: _memberSchema,
    Customer: _customerSchema,
    Invoice: _invoiceSchema,
    Car: _carSchema,
    Passenger: _passengerSchema,
    Country: _countrySchema,
    City: _citySchema,
    License: _licenseSchema,
    Article: _articleSchema,
    Remark: _remarkSchema,
  },
  codecs: <Type, Object>{
    Address: const _$AddressCodec(),
    Person: const _$PersonCodec(),
    Sketch: const _$SketchCodec(),
    Preferences: const _$PreferencesCodec(),
  },
);

// ---- Person ----

/// Record encoding of [Person] (generated).
abstract final class $Person {
  static void encode(Person e, RecordWriter w) {
    w.field(12511).writeString(e.name);
    w.field(55616).writeString(e.email);
    final _$age = e.age;
    if (_$age != null) w.field(26077).writeInt(_$age);
    w.field(15846).writeString(e.role.name);
    w.field(8118).writeList(e.tags, (w, e) => w.writeString(e));
    final _$address = e.address;
    if (_$address != null)
      w.field(1337).writeObject((rw) => $Address.encode(_$address, rw));
    w
        .field(52142)
        .writeList(
          e.history,
          (w, e) => w.writeObject((rw) => $Address.encode(e, rw)),
        );
    w
        .field(56563)
        .writeMap(
          e.scores,
          (w, k) => w.writeString(k),
          (w, e) => w.writeInt(e),
        );
    final _$born = e.born;
    if (_$born != null) w.field(1657).writeDateTime(_$born);
    final _$avatar = e.avatar;
    if (_$avatar != null) w.field(27632).writeBytes(_$avatar);
    final _$nickname = e.nickname;
    if (_$nickname != null) w.field(65475).writeString(_$nickname);
    w.field(24624).writeList(e.lucky, (w, e) => w.writeInt(e));
    final _$extra = e.extra;
    if (_$extra != null) w.field(46457).writeDynamic(_$extra);
  }

  static Person decode(int id, RecordReader r) {
    String? _$name;
    String? _$email;
    int? _$age;
    Role? _$role;
    List<String>? _$tags;
    Address? _$address;
    List<Address>? _$history;
    Map<String, int>? _$scores;
    DateTime? _$born;
    Uint8List? _$avatar;
    String? _$nickname;
    Set<int>? _$lucky;
    Object? _$extra;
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
        case 15846:
          _$role = Role.values.asNameMap()[r.input.readString()];
        case 8118:
          _$tags = r.input.readList<String>((r) => r.readString() ?? '');
        case 1337:
          _$address = r.input.readObject($Address.decode);
        case 52142:
          _$history = r.input.readList<Address>(
            (r) =>
                r.readObject($Address.decode) ??
                $Address.decode(RecordReader.empty()),
          );
        case 56563:
          _$scores = r.input.readMap<String, int>(
            (r) => r.readString() ?? '',
            (r) => r.readInt() ?? 0,
          );
        case 1657:
          _$born = r.input.readDateTime();
        case 27632:
          _$avatar = r.input.readBytes();
        case 65475:
          _$nickname = r.input.readString();
        case 24624:
          _$lucky = r.input.readList<int>((r) => r.readInt() ?? 0)?.toSet();
        case 46457:
          _$extra = r.input.readDynamic();
        default:
          r.skip();
      }
    }
    return Person(
      _$name ?? '',
      id: id,
      email: _$email ?? '',
      age: _$age,
      role: _$role ?? Role.member,
      tags: _$tags ?? const [],
      address: _$address,
      history: _$history ?? const [],
      scores: _$scores ?? const {},
      born: _$born,
      avatar: _$avatar,
      nickname: _$nickname,
      lucky: _$lucky ?? const {},
      extra: _$extra,
    );
  }
}

/// `copyWith` of [Person]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class PersonCopyWith {
  Person call({
    String name,
    int id,
    String email,
    int? age,
    Role role,
    List<String> tags,
    Address? address,
    List<Address> history,
    Map<String, int> scores,
    DateTime? born,
    Uint8List? avatar,
    String? nickname,
    Set<int> lucky,
    Object? extra,
  });
}

final class _PersonCopyWith implements PersonCopyWith {
  const _PersonCopyWith(this._v);

  final Person _v;

  @override
  Person call({
    Object? name = _dxUnset,
    Object? id = _dxUnset,
    Object? email = _dxUnset,
    Object? age = _dxUnset,
    Object? role = _dxUnset,
    Object? tags = _dxUnset,
    Object? address = _dxUnset,
    Object? history = _dxUnset,
    Object? scores = _dxUnset,
    Object? born = _dxUnset,
    Object? avatar = _dxUnset,
    Object? nickname = _dxUnset,
    Object? lucky = _dxUnset,
    Object? extra = _dxUnset,
  }) => Person(
    identical(name, _dxUnset) ? _v.name : name as String,
    id: identical(id, _dxUnset) ? _v.id : id as int,
    email: identical(email, _dxUnset) ? _v.email : email as String,
    age: identical(age, _dxUnset) ? _v.age : age as int?,
    role: identical(role, _dxUnset) ? _v.role : role as Role,
    tags: identical(tags, _dxUnset) ? _v.tags : tags as List<String>,
    address: identical(address, _dxUnset) ? _v.address : address as Address?,
    history: identical(history, _dxUnset)
        ? _v.history
        : history as List<Address>,
    scores: identical(scores, _dxUnset)
        ? _v.scores
        : scores as Map<String, int>,
    born: identical(born, _dxUnset) ? _v.born : born as DateTime?,
    avatar: identical(avatar, _dxUnset) ? _v.avatar : avatar as Uint8List?,
    nickname: identical(nickname, _dxUnset) ? _v.nickname : nickname as String?,
    lucky: identical(lucky, _dxUnset) ? _v.lucky : lucky as Set<int>,
    extra: identical(extra, _dxUnset) ? _v.extra : extra as Object?,
  );
}

extension PersonCopyWithExtension on Person {
  PersonCopyWith get copyWith => _PersonCopyWith(this);
}

/// Table schema of [Person] (generated).
final EntitySchema<Person> _personSchema = EntitySchema<Person>(
  name: 'Person',
  idKind: IdKind.int_,
  encode: $Person.encode,
  decode: (id, r) => $Person.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  fields: const <FieldDef>[
    FieldDef(12511, 'name', 'String'),
    FieldDef(55616, 'email', 'String'),
    FieldDef(26077, 'age', 'int', nullable: true),
    FieldDef(15846, 'role', 'enum', hasDefault: true),
    FieldDef(8118, 'tags', 'List<String>', hasDefault: true),
    FieldDef(1337, 'address', 'object', nullable: true),
    FieldDef(52142, 'history', 'List<object>', hasDefault: true),
    FieldDef(56563, 'scores', 'Map<String, int>', hasDefault: true),
    FieldDef(1657, 'born', 'DateTime', nullable: true),
    FieldDef(27632, 'avatar', 'Uint8List', nullable: true),
    FieldDef(65475, 'nickname', 'String', nullable: true),
    FieldDef(24624, 'lucky', 'List<int>', hasDefault: true),
    FieldDef(46457, 'extra', 'dynamic', nullable: true),
  ],
  indexes: <IndexDef<Person>>[
    IndexDef<Person>(
      'email',
      unique: true,
      multiEntry: false,
      fingerprint: 'string',
      keys: (e) {
        final x = e.email;
        return [indexKey((w) => w.indexString(x))];
      },
    ),
    IndexDef<Person>(
      'age',
      unique: false,
      multiEntry: false,
      fingerprint: 'int?',
      keys: (e) {
        final x = e.age;
        return [
          x == null
              ? indexKey((w) => w.indexNull())
              : indexKey((w) => w.indexInt(x)),
        ];
      },
    ),
    IndexDef<Person>(
      'role',
      unique: false,
      multiEntry: false,
      fingerprint: 'enum',
      keys: (e) {
        final x = e.role;
        return [indexKey((w) => w.indexString(x.name))];
      },
    ),
    IndexDef<Person>(
      'tags',
      unique: false,
      multiEntry: true,
      fingerprint: 'list<string>',
      keys: (e) => [for (final x in e.tags) indexKey((w) => w.indexString(x))],
    ),
  ],
  links: <LinkDef<Person>>[],
);

/// Id lookups and index conditions of [Person] queries (generated).
extension PersonQueryStart on Query<Person, QStart> {
  Future<Person?> getById(int id) async => $dxGetByIdSync(this, id);

  Person? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Person?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Person?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Person?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Person, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Person, QAfterWhere> idBetween(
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

  Query<Person, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Person, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Person, QAfterWhere> emailEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'email', Bound(k), Bound(k));
  }

  Query<Person, QAfterWhere> emailBetween(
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

  Query<Person, QAfterWhere> emailGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'email',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<Person, QAfterWhere> emailLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'email',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null email, in index order.
  Query<Person, QAfterWhere> emailAny() =>
      $dxWhereIndex(this, 'email', Bound.tagStart(5), Bound.tagEnd(5));

  Query<Person, QAfterWhere> emailStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'email',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }

  Query<Person, QAfterWhere> ageEqualTo(int value) {
    final k = indexKey((w) => w.indexInt(value));
    return $dxWhereIndex(this, 'age', Bound(k), Bound(k));
  }

  Query<Person, QAfterWhere> ageBetween(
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

  Query<Person, QAfterWhere> ageGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'age',
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Person, QAfterWhere> ageLessThan(int value, {bool include = false}) =>
      $dxWhereIndex(
        this,
        'age',
        Bound.tagStart(3),
        Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
      );

  /// Every entity with a non-null age, in index order.
  Query<Person, QAfterWhere> ageAny() =>
      $dxWhereIndex(this, 'age', Bound.tagStart(3), Bound.tagEnd(3));

  Query<Person, QAfterWhere> ageIsNull() {
    final k = indexKey((w) => w.indexNull());
    return $dxWhereIndex(this, 'age', Bound(k), Bound(k));
  }

  Query<Person, QAfterWhere> roleEqualTo(Role value) {
    final k = indexKey((w) => w.indexString(value.name));
    return $dxWhereIndex(this, 'role', Bound(k), Bound(k));
  }

  /// Every entity with a non-null role.
  Query<Person, QAfterWhere> roleAny() =>
      $dxWhereIndex(this, 'role', Bound.tagStart(5), Bound.tagEnd(5));

  Query<Person, QAfterWhere> tagsElementEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'tags', Bound(k), Bound(k));
  }

  Query<Person, QAfterWhere> tagsElementBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound(indexKey((w) => w.indexString(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexString(upper)), inclusive: includeUpper),
  );

  Query<Person, QAfterWhere> tagsElementGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<Person, QAfterWhere> tagsElementLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null tags, in index order.
  Query<Person, QAfterWhere> tagsElementAny() =>
      $dxWhereIndex(this, 'tags', Bound.tagStart(5), Bound.tagEnd(5));

  Query<Person, QAfterWhere> tagsElementStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'tags',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }
}

/// Writes of [Person] by id (generated).
extension PersonTable on EntityTable<Person> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Person?> update(int id, Person Function(Person current) change) =>
      $dxUpdate(this, id, change);

  Person? updateSync(int id, Person Function(Person current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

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
      'age',
      unique: false,
      multiEntry: false,
      fingerprint: 'int?',
      keys: (e) {
        final x = e.age;
        return [
          x == null
              ? indexKey((w) => w.indexNull())
              : indexKey((w) => w.indexInt(x)),
        ];
      },
    ),
    IndexDef<User>(
      'tags',
      unique: false,
      multiEntry: true,
      fingerprint: 'list<string>',
      keys: (e) => [for (final x in e.tags) indexKey((w) => w.indexString(x))],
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

  Query<User, QAfterWhere> ageEqualTo(int value) {
    final k = indexKey((w) => w.indexInt(value));
    return $dxWhereIndex(this, 'age', Bound(k), Bound(k));
  }

  Query<User, QAfterWhere> ageBetween(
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

  Query<User, QAfterWhere> ageGreaterThan(int value, {bool include = false}) =>
      $dxWhereIndex(
        this,
        'age',
        Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
        Bound.tagEnd(3),
      );

  Query<User, QAfterWhere> ageLessThan(int value, {bool include = false}) =>
      $dxWhereIndex(
        this,
        'age',
        Bound.tagStart(3),
        Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
      );

  /// Every entity with a non-null age, in index order.
  Query<User, QAfterWhere> ageAny() =>
      $dxWhereIndex(this, 'age', Bound.tagStart(3), Bound.tagEnd(3));

  Query<User, QAfterWhere> ageIsNull() {
    final k = indexKey((w) => w.indexNull());
    return $dxWhereIndex(this, 'age', Bound(k), Bound(k));
  }

  Query<User, QAfterWhere> tagsElementEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'tags', Bound(k), Bound(k));
  }

  Query<User, QAfterWhere> tagsElementBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound(indexKey((w) => w.indexString(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexString(upper)), inclusive: includeUpper),
  );

  Query<User, QAfterWhere> tagsElementGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<User, QAfterWhere> tagsElementLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null tags, in index order.
  Query<User, QAfterWhere> tagsElementAny() =>
      $dxWhereIndex(this, 'tags', Bound.tagStart(5), Bound.tagEnd(5));

  Query<User, QAfterWhere> tagsElementStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'tags',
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

// ---- Team ----

/// Record encoding of [Team] (generated).
abstract final class $Team {
  static void encode(Team e, RecordWriter w) {
    w.field(11628).writeString(e.title);
  }

  static Team decode(int id, RecordReader r) {
    String? _$title;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 11628:
          _$title = r.input.readString();
        default:
          r.skip();
      }
    }
    return Team(id: id, title: _$title ?? '');
  }
}

/// `copyWith` of [Team]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class TeamCopyWith {
  Team call({int id, String title, List<Member> members});
}

final class _TeamCopyWith implements TeamCopyWith {
  const _TeamCopyWith(this._v);

  final Team _v;

  @override
  Team call({
    Object? id = _dxUnset,
    Object? title = _dxUnset,
    Object? members = _dxUnset,
  }) => Team(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    title: identical(title, _dxUnset) ? _v.title : title as String,
    members: identical(members, _dxUnset)
        ? _v.members
        : members as List<Member>,
  );
}

extension TeamCopyWithExtension on Team {
  TeamCopyWith get copyWith => _TeamCopyWith(this);
}

/// Table schema of [Team] (generated).
final EntitySchema<Team> _teamSchema = EntitySchema<Team>(
  name: 'Team',
  idKind: IdKind.int_,
  encode: $Team.encode,
  decode: (id, r) => $Team.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$TeamLinked.new,
  fields: const <FieldDef>[FieldDef(11628, 'title', 'String')],
  indexes: <IndexDef<Team>>[],
  links: <LinkDef<Team>>[
    BacklinkDef<Team, Member>(
      'members',
      target: () => _memberSchema,
      index: 'teamId',
      inverse: 0,
    ),
  ],
);

/// [Team] with relations filled in by data_x after loading (generated).
final class _$TeamLinked(Team e) extends Team implements DxLinked {
  this : _l0 = e.members, super(id: e.id, title: e.title, members: e.members);

  List<Member> _l0;

  @override
  List<Member> get members => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as List<Member>;
    }
  }
}

/// Id lookups and index conditions of [Team] queries (generated).
extension TeamQueryStart on Query<Team, QStart> {
  Future<Team?> getById(int id) async => $dxGetByIdSync(this, id);

  Team? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Team?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Team?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Team?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Team, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Team, QAfterWhere> idBetween(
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

  Query<Team, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Team, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);
}

/// Relation loading of [Team] queries (generated).
extension TeamIncludes<S extends QAfterSort> on Query<Team, S> {
  /// Loads [Team.members] for every result; [nested] loads relations below it.
  Query<Team, S> includeMembers([
    Include<Member> Function(Include<Member> members)? nested,
  ]) => $dxInclude(this, $dxSpec(_teamSchema.links[0], nested));
}

/// Relation loading of [Team] below an included relation (generated).
extension TeamNestedIncludes on Include<Team> {
  /// Also loads [Team.members]; [nested] loads relations below it.
  Include<Team> includeMembers([
    Include<Member> Function(Include<Member> members)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_teamSchema.links[0], nested));
}

/// Writes of [Team] by id (generated).
extension TeamTable on EntityTable<Team> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Team?> update(int id, Team Function(Team current) change) =>
      $dxUpdate(this, id, change);

  Team? updateSync(int id, Team Function(Team current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Member ----

/// Record encoding of [Member] (generated).
abstract final class $Member {
  static void encode(Member e, RecordWriter w) {
    w.field(59412).writeInt(e.teamId);
    w.field(45919).writeString(e.nick);
  }

  static Member decode(int id, RecordReader r) {
    int? _$teamId;
    String? _$nick;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 59412:
          _$teamId = r.input.readInt();
        case 45919:
          _$nick = r.input.readString();
        default:
          r.skip();
      }
    }
    return Member(id: id, teamId: _$teamId ?? 0, nick: _$nick ?? '');
  }
}

/// `copyWith` of [Member]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class MemberCopyWith {
  Member call({int id, int teamId, String nick, Team? team});
}

final class _MemberCopyWith implements MemberCopyWith {
  const _MemberCopyWith(this._v);

  final Member _v;

  @override
  Member call({
    Object? id = _dxUnset,
    Object? teamId = _dxUnset,
    Object? nick = _dxUnset,
    Object? team = _dxUnset,
  }) => Member(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    teamId: identical(teamId, _dxUnset) ? _v.teamId : teamId as int,
    nick: identical(nick, _dxUnset) ? _v.nick : nick as String,
    team: identical(team, _dxUnset) ? _v.team : team as Team?,
  );
}

extension MemberCopyWithExtension on Member {
  MemberCopyWith get copyWith => _MemberCopyWith(this);
}

/// Table schema of [Member] (generated).
final EntitySchema<Member> _memberSchema = EntitySchema<Member>(
  name: 'Member',
  idKind: IdKind.int_,
  encode: $Member.encode,
  decode: (id, r) => $Member.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$MemberLinked.new,
  fields: const <FieldDef>[
    FieldDef(59412, 'teamId', 'int'),
    FieldDef(45919, 'nick', 'String'),
  ],
  indexes: <IndexDef<Member>>[
    IndexDef<Member>(
      'teamId',
      unique: false,
      multiEntry: false,
      fingerprint: 'int',
      keys: (e) {
        final x = e.teamId;
        return [indexKey((w) => w.indexInt(x))];
      },
    ),
  ],
  links: <LinkDef<Member>>[
    ForwardLinkDef<Member, Team>(
      'team',
      target: () => _teamSchema,
      foreignKey: (e) => e.teamId,
      inverse: 0,
    ),
  ],
);

/// [Member] with relations filled in by data_x after loading (generated).
final class _$MemberLinked(Member e) extends Member implements DxLinked {
  this
    : _l0 = e.team,
      super(id: e.id, teamId: e.teamId, nick: e.nick, team: e.team);

  Team? _l0;

  @override
  Team? get team => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as Team?;
    }
  }
}

/// Id lookups and index conditions of [Member] queries (generated).
extension MemberQueryStart on Query<Member, QStart> {
  Future<Member?> getById(int id) async => $dxGetByIdSync(this, id);

  Member? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Member?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Member?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Member?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Member, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Member, QAfterWhere> idBetween(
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

  Query<Member, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Member, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Member, QAfterWhere> teamIdEqualTo(int value) {
    final k = indexKey((w) => w.indexInt(value));
    return $dxWhereIndex(this, 'teamId', Bound(k), Bound(k));
  }

  Query<Member, QAfterWhere> teamIdBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'teamId',
    Bound(indexKey((w) => w.indexInt(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexInt(upper)), inclusive: includeUpper),
  );

  Query<Member, QAfterWhere> teamIdGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'teamId',
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Member, QAfterWhere> teamIdLessThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'teamId',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
  );

  /// Every entity with a non-null teamId, in index order.
  Query<Member, QAfterWhere> teamIdAny() =>
      $dxWhereIndex(this, 'teamId', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Relation loading of [Member] queries (generated).
extension MemberIncludes<S extends QAfterSort> on Query<Member, S> {
  /// Loads [Member.team] for every result; [nested] loads relations below it.
  Query<Member, S> includeTeam([
    Include<Team> Function(Include<Team> team)? nested,
  ]) => $dxInclude(this, $dxSpec(_memberSchema.links[0], nested));
}

/// Relation loading of [Member] below an included relation (generated).
extension MemberNestedIncludes on Include<Member> {
  /// Also loads [Member.team]; [nested] loads relations below it.
  Include<Member> includeTeam([
    Include<Team> Function(Include<Team> team)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_memberSchema.links[0], nested));
}

/// Writes of [Member] by id (generated).
extension MemberTable on EntityTable<Member> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Member?> update(int id, Member Function(Member current) change) =>
      $dxUpdate(this, id, change);

  Member? updateSync(int id, Member Function(Member current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Customer ----

/// Record encoding of [Customer] (generated).
abstract final class $Customer {
  static void encode(Customer e, RecordWriter w) {
    w.field(12511).writeString(e.name);
  }

  static Customer decode(String id, RecordReader r) {
    String? _$name;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readString() ?? id;
        case 12511:
          _$name = r.input.readString();
        default:
          r.skip();
      }
    }
    return Customer(id: id, name: _$name ?? '');
  }
}

/// `copyWith` of [Customer]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class CustomerCopyWith {
  Customer call({String id, String name, List<Invoice> invoices});
}

final class _CustomerCopyWith implements CustomerCopyWith {
  const _CustomerCopyWith(this._v);

  final Customer _v;

  @override
  Customer call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? invoices = _dxUnset,
  }) => Customer(
    id: identical(id, _dxUnset) ? _v.id : id as String,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    invoices: identical(invoices, _dxUnset)
        ? _v.invoices
        : invoices as List<Invoice>,
  );
}

extension CustomerCopyWithExtension on Customer {
  CustomerCopyWith get copyWith => _CustomerCopyWith(this);
}

/// Table schema of [Customer] (generated).
final EntitySchema<Customer> _customerSchema = EntitySchema<Customer>(
  name: 'Customer',
  idKind: IdKind.string,
  encode: $Customer.encode,
  decode: (id, r) => $Customer.decode(id as String, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as String),
  immutable: true,
  linked: _$CustomerLinked.new,
  fields: const <FieldDef>[FieldDef(12511, 'name', 'String')],
  indexes: <IndexDef<Customer>>[],
  links: <LinkDef<Customer>>[
    BacklinkDef<Customer, Invoice>(
      'invoices',
      target: () => _invoiceSchema,
      index: 'customerId',
      inverse: 0,
    ),
  ],
);

/// [Customer] with relations filled in by data_x after loading (generated).
final class _$CustomerLinked(Customer e) extends Customer implements DxLinked {
  this : _l0 = e.invoices, super(id: e.id, name: e.name, invoices: e.invoices);

  List<Invoice> _l0;

  @override
  List<Invoice> get invoices => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as List<Invoice>;
    }
  }
}

/// Id lookups and index conditions of [Customer] queries (generated).
extension CustomerQueryStart on Query<Customer, QStart> {
  Future<Customer?> getById(String id) async => $dxGetByIdSync(this, id);

  Customer? getByIdSync(String id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Customer?>> getByIds(Iterable<String> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Customer?> getByIdsSync(Iterable<String> ids) =>
      $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Customer?> watchById(String id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Customer, QAfterWhere> idEqualTo(String id) => $dxWhereId(this, id, id);

  Query<Customer, QAfterWhere> idBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereId(
    this,
    lower,
    upper,
    includeLower: includeLower,
    includeUpper: includeUpper,
  );

  Query<Customer, QAfterWhere> idGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Customer, QAfterWhere> idLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereId(this, null, value, includeUpper: include);

  Query<Customer, QAfterWhere> idStartsWith(String prefix) =>
      $dxWhereIdPrefix(this, prefix);
}

/// Relation loading of [Customer] queries (generated).
extension CustomerIncludes<S extends QAfterSort> on Query<Customer, S> {
  /// Loads [Customer.invoices] for every result; [nested] loads relations below it.
  Query<Customer, S> includeInvoices([
    Include<Invoice> Function(Include<Invoice> invoices)? nested,
  ]) => $dxInclude(this, $dxSpec(_customerSchema.links[0], nested));
}

/// Relation loading of [Customer] below an included relation (generated).
extension CustomerNestedIncludes on Include<Customer> {
  /// Also loads [Customer.invoices]; [nested] loads relations below it.
  Include<Customer> includeInvoices([
    Include<Invoice> Function(Include<Invoice> invoices)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_customerSchema.links[0], nested));
}

/// Writes of [Customer] by id (generated).
extension CustomerTable on EntityTable<Customer> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Customer?> update(
    String id,
    Customer Function(Customer current) change,
  ) => $dxUpdate(this, id, change);

  Customer? updateSync(String id, Customer Function(Customer current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(String id) => $dxDelete(this, id);

  bool deleteSync(String id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<String>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<String>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Invoice ----

/// Record encoding of [Invoice] (generated).
abstract final class $Invoice {
  static void encode(Invoice e, RecordWriter w) {
    w.field(42088).writeString(e.customerId);
    w.field(38445).writeDouble(e.total);
  }

  static Invoice decode(int id, RecordReader r) {
    String? _$customerId;
    double? _$total;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 42088:
          _$customerId = r.input.readString();
        case 38445:
          _$total = r.input.readDouble();
        default:
          r.skip();
      }
    }
    return Invoice(
      id: id,
      customerId: _$customerId ?? '',
      total: _$total ?? 0.0,
    );
  }
}

/// `copyWith` of [Invoice]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class InvoiceCopyWith {
  Invoice call({int id, String customerId, double total, Customer? customer});
}

final class _InvoiceCopyWith implements InvoiceCopyWith {
  const _InvoiceCopyWith(this._v);

  final Invoice _v;

  @override
  Invoice call({
    Object? id = _dxUnset,
    Object? customerId = _dxUnset,
    Object? total = _dxUnset,
    Object? customer = _dxUnset,
  }) => Invoice(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    customerId: identical(customerId, _dxUnset)
        ? _v.customerId
        : customerId as String,
    total: identical(total, _dxUnset) ? _v.total : total as double,
    customer: identical(customer, _dxUnset)
        ? _v.customer
        : customer as Customer?,
  );
}

extension InvoiceCopyWithExtension on Invoice {
  InvoiceCopyWith get copyWith => _InvoiceCopyWith(this);
}

/// Table schema of [Invoice] (generated).
final EntitySchema<Invoice> _invoiceSchema = EntitySchema<Invoice>(
  name: 'Invoice',
  idKind: IdKind.int_,
  encode: $Invoice.encode,
  decode: (id, r) => $Invoice.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$InvoiceLinked.new,
  fields: const <FieldDef>[
    FieldDef(42088, 'customerId', 'String'),
    FieldDef(38445, 'total', 'double'),
  ],
  indexes: <IndexDef<Invoice>>[
    IndexDef<Invoice>(
      'customerId',
      unique: false,
      multiEntry: false,
      fingerprint: 'string',
      keys: (e) {
        final x = e.customerId;
        return [indexKey((w) => w.indexString(x))];
      },
    ),
    IndexDef<Invoice>(
      'total',
      unique: false,
      multiEntry: false,
      fingerprint: 'double',
      keys: (e) {
        final x = e.total;
        return [indexKey((w) => w.indexDouble(x))];
      },
    ),
  ],
  links: <LinkDef<Invoice>>[
    ForwardLinkDef<Invoice, Customer>(
      'customer',
      target: () => _customerSchema,
      foreignKey: (e) => e.customerId,
      inverse: 0,
    ),
  ],
);

/// [Invoice] with relations filled in by data_x after loading (generated).
final class _$InvoiceLinked(Invoice e) extends Invoice implements DxLinked {
  this
    : _l0 = e.customer,
      super(
        id: e.id,
        customerId: e.customerId,
        total: e.total,
        customer: e.customer,
      );

  Customer? _l0;

  @override
  Customer? get customer => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as Customer?;
    }
  }
}

/// Id lookups and index conditions of [Invoice] queries (generated).
extension InvoiceQueryStart on Query<Invoice, QStart> {
  Future<Invoice?> getById(int id) async => $dxGetByIdSync(this, id);

  Invoice? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Invoice?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Invoice?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Invoice?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Invoice, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Invoice, QAfterWhere> idBetween(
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

  Query<Invoice, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Invoice, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Invoice, QAfterWhere> customerIdEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'customerId', Bound(k), Bound(k));
  }

  Query<Invoice, QAfterWhere> customerIdBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'customerId',
    Bound(indexKey((w) => w.indexString(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexString(upper)), inclusive: includeUpper),
  );

  Query<Invoice, QAfterWhere> customerIdGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'customerId',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<Invoice, QAfterWhere> customerIdLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'customerId',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null customerId, in index order.
  Query<Invoice, QAfterWhere> customerIdAny() =>
      $dxWhereIndex(this, 'customerId', Bound.tagStart(5), Bound.tagEnd(5));

  Query<Invoice, QAfterWhere> customerIdStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'customerId',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }

  Query<Invoice, QAfterWhere> totalEqualTo(double value) {
    final k = indexKey((w) => w.indexDouble(value));
    return $dxWhereIndex(this, 'total', Bound(k), Bound(k));
  }

  Query<Invoice, QAfterWhere> totalBetween(
    double lower,
    double upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'total',
    Bound(indexKey((w) => w.indexDouble(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexDouble(upper)), inclusive: includeUpper),
  );

  Query<Invoice, QAfterWhere> totalGreaterThan(
    double value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'total',
    Bound(indexKey((w) => w.indexDouble(value)), inclusive: include),
    Bound.tagEnd(4),
  );

  Query<Invoice, QAfterWhere> totalLessThan(
    double value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'total',
    Bound.tagStart(4),
    Bound(indexKey((w) => w.indexDouble(value)), inclusive: include),
  );

  /// Every entity with a non-null total, in index order.
  Query<Invoice, QAfterWhere> totalAny() =>
      $dxWhereIndex(this, 'total', Bound.tagStart(4), Bound.tagEnd(4));
}

/// Relation loading of [Invoice] queries (generated).
extension InvoiceIncludes<S extends QAfterSort> on Query<Invoice, S> {
  /// Loads [Invoice.customer] for every result; [nested] loads relations below it.
  Query<Invoice, S> includeCustomer([
    Include<Customer> Function(Include<Customer> customer)? nested,
  ]) => $dxInclude(this, $dxSpec(_invoiceSchema.links[0], nested));
}

/// Relation loading of [Invoice] below an included relation (generated).
extension InvoiceNestedIncludes on Include<Invoice> {
  /// Also loads [Invoice.customer]; [nested] loads relations below it.
  Include<Invoice> includeCustomer([
    Include<Customer> Function(Include<Customer> customer)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_invoiceSchema.links[0], nested));
}

/// Writes of [Invoice] by id (generated).
extension InvoiceTable on EntityTable<Invoice> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Invoice?> update(int id, Invoice Function(Invoice current) change) =>
      $dxUpdate(this, id, change);

  Invoice? updateSync(int id, Invoice Function(Invoice current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Car ----

/// Record encoding of [Car] (generated).
abstract final class $Car {
  static void encode(Car e, RecordWriter w) {
    w.field(12511).writeString(e.name);
  }

  static Car decode(int id, RecordReader r) {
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
    return Car(id: id, name: _$name ?? '');
  }
}

/// `copyWith` of [Car]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class CarCopyWith {
  Car call({int id, String name, List<Passenger> passengers});
}

final class _CarCopyWith implements CarCopyWith {
  const _CarCopyWith(this._v);

  final Car _v;

  @override
  Car call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? passengers = _dxUnset,
  }) => Car(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    passengers: identical(passengers, _dxUnset)
        ? _v.passengers
        : passengers as List<Passenger>,
  );
}

extension CarCopyWithExtension on Car {
  CarCopyWith get copyWith => _CarCopyWith(this);
}

/// Table schema of [Car] (generated).
final EntitySchema<Car> _carSchema = EntitySchema<Car>(
  name: 'Car',
  idKind: IdKind.int_,
  encode: $Car.encode,
  decode: (id, r) => $Car.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$CarLinked.new,
  fields: const <FieldDef>[FieldDef(12511, 'name', 'String')],
  indexes: <IndexDef<Car>>[],
  links: <LinkDef<Car>>[
    BacklinkDef<Car, Passenger>(
      'passengers',
      target: () => _passengerSchema,
      index: 'carId',
      inverse: 0,
    ),
  ],
);

/// [Car] with relations filled in by data_x after loading (generated).
final class _$CarLinked(Car e) extends Car implements DxLinked {
  this
    : _l0 = e.passengers,
      super(id: e.id, name: e.name, passengers: e.passengers);

  List<Passenger> _l0;

  @override
  List<Passenger> get passengers => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as List<Passenger>;
    }
  }
}

/// Id lookups and index conditions of [Car] queries (generated).
extension CarQueryStart on Query<Car, QStart> {
  Future<Car?> getById(int id) async => $dxGetByIdSync(this, id);

  Car? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Car?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Car?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Car?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Car, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Car, QAfterWhere> idBetween(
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

  Query<Car, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Car, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);
}

/// Relation loading of [Car] queries (generated).
extension CarIncludes<S extends QAfterSort> on Query<Car, S> {
  /// Loads [Car.passengers] for every result; [nested] loads relations below it.
  Query<Car, S> includePassengers([
    Include<Passenger> Function(Include<Passenger> passengers)? nested,
  ]) => $dxInclude(this, $dxSpec(_carSchema.links[0], nested));
}

/// Relation loading of [Car] below an included relation (generated).
extension CarNestedIncludes on Include<Car> {
  /// Also loads [Car.passengers]; [nested] loads relations below it.
  Include<Car> includePassengers([
    Include<Passenger> Function(Include<Passenger> passengers)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_carSchema.links[0], nested));
}

/// Writes of [Car] by id (generated).
extension CarTable on EntityTable<Car> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Car?> update(int id, Car Function(Car current) change) =>
      $dxUpdate(this, id, change);

  Car? updateSync(int id, Car Function(Car current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Passenger ----

/// Record encoding of [Passenger] (generated).
abstract final class $Passenger {
  static void encode(Passenger e, RecordWriter w) {
    w.field(12511).writeString(e.name);
    w.field(22355).writeInt(e.carId);
    final _$countryId = e.countryId;
    if (_$countryId != null) w.field(46264).writeInt(_$countryId);
    final _$licenseId = e.licenseId;
    if (_$licenseId != null) w.field(28953).writeInt(_$licenseId);
  }

  static Passenger decode(int id, RecordReader r) {
    String? _$name;
    int? _$carId;
    int? _$countryId;
    int? _$licenseId;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 12511:
          _$name = r.input.readString();
        case 22355:
          _$carId = r.input.readInt();
        case 46264:
          _$countryId = r.input.readInt();
        case 28953:
          _$licenseId = r.input.readInt();
        default:
          r.skip();
      }
    }
    return Passenger(
      id: id,
      name: _$name ?? '',
      carId: _$carId ?? 0,
      countryId: _$countryId,
      licenseId: _$licenseId,
    );
  }
}

/// `copyWith` of [Passenger]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class PassengerCopyWith {
  Passenger call({
    int id,
    String name,
    int carId,
    int? countryId,
    int? licenseId,
    Car? car,
    Country? country,
    License? license,
  });
}

final class _PassengerCopyWith implements PassengerCopyWith {
  const _PassengerCopyWith(this._v);

  final Passenger _v;

  @override
  Passenger call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? carId = _dxUnset,
    Object? countryId = _dxUnset,
    Object? licenseId = _dxUnset,
    Object? car = _dxUnset,
    Object? country = _dxUnset,
    Object? license = _dxUnset,
  }) => Passenger(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    carId: identical(carId, _dxUnset) ? _v.carId : carId as int,
    countryId: identical(countryId, _dxUnset)
        ? _v.countryId
        : countryId as int?,
    licenseId: identical(licenseId, _dxUnset)
        ? _v.licenseId
        : licenseId as int?,
    car: identical(car, _dxUnset) ? _v.car : car as Car?,
    country: identical(country, _dxUnset) ? _v.country : country as Country?,
    license: identical(license, _dxUnset) ? _v.license : license as License?,
  );
}

extension PassengerCopyWithExtension on Passenger {
  PassengerCopyWith get copyWith => _PassengerCopyWith(this);
}

/// Table schema of [Passenger] (generated).
final EntitySchema<Passenger> _passengerSchema = EntitySchema<Passenger>(
  name: 'Passenger',
  idKind: IdKind.int_,
  encode: $Passenger.encode,
  decode: (id, r) => $Passenger.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$PassengerLinked.new,
  fields: const <FieldDef>[
    FieldDef(12511, 'name', 'String'),
    FieldDef(22355, 'carId', 'int'),
    FieldDef(46264, 'countryId', 'int', nullable: true),
    FieldDef(28953, 'licenseId', 'int', nullable: true),
  ],
  indexes: <IndexDef<Passenger>>[
    IndexDef<Passenger>(
      'carId',
      unique: false,
      multiEntry: false,
      fingerprint: 'int',
      keys: (e) {
        final x = e.carId;
        return [indexKey((w) => w.indexInt(x))];
      },
    ),
  ],
  links: <LinkDef<Passenger>>[
    ForwardLinkDef<Passenger, Car>(
      'car',
      target: () => _carSchema,
      foreignKey: (e) => e.carId,
      inverse: 0,
    ),
    ForwardLinkDef<Passenger, Country>(
      'country',
      target: () => _countrySchema,
      foreignKey: (e) => e.countryId,
    ),
    ForwardLinkDef<Passenger, License>(
      'license',
      target: () => _licenseSchema,
      foreignKey: (e) => e.licenseId,
    ),
  ],
);

/// [Passenger] with relations filled in by data_x after loading (generated).
final class _$PassengerLinked(Passenger e)
    extends Passenger
    implements DxLinked {
  this
    : _l0 = e.car,
      _l1 = e.country,
      _l2 = e.license,
      super(
        id: e.id,
        name: e.name,
        carId: e.carId,
        countryId: e.countryId,
        licenseId: e.licenseId,
        car: e.car,
        country: e.country,
        license: e.license,
      );

  Car? _l0;

  @override
  Car? get car => _l0;

  Country? _l1;

  @override
  Country? get country => _l1;

  License? _l2;

  @override
  License? get license => _l2;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as Car?;
      case 1:
        _l1 = value as Country?;
      case 2:
        _l2 = value as License?;
    }
  }
}

/// Id lookups and index conditions of [Passenger] queries (generated).
extension PassengerQueryStart on Query<Passenger, QStart> {
  Future<Passenger?> getById(int id) async => $dxGetByIdSync(this, id);

  Passenger? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Passenger?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Passenger?> getByIdsSync(Iterable<int> ids) =>
      $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Passenger?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Passenger, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Passenger, QAfterWhere> idBetween(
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

  Query<Passenger, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Passenger, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Passenger, QAfterWhere> carIdEqualTo(int value) {
    final k = indexKey((w) => w.indexInt(value));
    return $dxWhereIndex(this, 'carId', Bound(k), Bound(k));
  }

  Query<Passenger, QAfterWhere> carIdBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'carId',
    Bound(indexKey((w) => w.indexInt(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexInt(upper)), inclusive: includeUpper),
  );

  Query<Passenger, QAfterWhere> carIdGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'carId',
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Passenger, QAfterWhere> carIdLessThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'carId',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
  );

  /// Every entity with a non-null carId, in index order.
  Query<Passenger, QAfterWhere> carIdAny() =>
      $dxWhereIndex(this, 'carId', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Relation loading of [Passenger] queries (generated).
extension PassengerIncludes<S extends QAfterSort> on Query<Passenger, S> {
  /// Loads [Passenger.car] for every result; [nested] loads relations below it.
  Query<Passenger, S> includeCar([
    Include<Car> Function(Include<Car> car)? nested,
  ]) => $dxInclude(this, $dxSpec(_passengerSchema.links[0], nested));

  /// Loads [Passenger.country] for every result; [nested] loads relations below it.
  Query<Passenger, S> includeCountry([
    Include<Country> Function(Include<Country> country)? nested,
  ]) => $dxInclude(this, $dxSpec(_passengerSchema.links[1], nested));

  /// Loads [Passenger.license] for every result; [nested] loads relations below it.
  Query<Passenger, S> includeLicense([
    Include<License> Function(Include<License> license)? nested,
  ]) => $dxInclude(this, $dxSpec(_passengerSchema.links[2], nested));
}

/// Relation loading of [Passenger] below an included relation (generated).
extension PassengerNestedIncludes on Include<Passenger> {
  /// Also loads [Passenger.car]; [nested] loads relations below it.
  Include<Passenger> includeCar([
    Include<Car> Function(Include<Car> car)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_passengerSchema.links[0], nested));

  /// Also loads [Passenger.country]; [nested] loads relations below it.
  Include<Passenger> includeCountry([
    Include<Country> Function(Include<Country> country)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_passengerSchema.links[1], nested));

  /// Also loads [Passenger.license]; [nested] loads relations below it.
  Include<Passenger> includeLicense([
    Include<License> Function(Include<License> license)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_passengerSchema.links[2], nested));
}

/// Writes of [Passenger] by id (generated).
extension PassengerTable on EntityTable<Passenger> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Passenger?> update(
    int id,
    Passenger Function(Passenger current) change,
  ) => $dxUpdate(this, id, change);

  Passenger? updateSync(int id, Passenger Function(Passenger current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Country ----

/// Record encoding of [Country] (generated).
abstract final class $Country {
  static void encode(Country e, RecordWriter w) {
    w.field(12511).writeString(e.name);
  }

  static Country decode(int id, RecordReader r) {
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
    return Country(id: id, name: _$name ?? '');
  }
}

/// `copyWith` of [Country]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class CountryCopyWith {
  Country call({int id, String name, List<City> cities});
}

final class _CountryCopyWith implements CountryCopyWith {
  const _CountryCopyWith(this._v);

  final Country _v;

  @override
  Country call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? cities = _dxUnset,
  }) => Country(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    cities: identical(cities, _dxUnset) ? _v.cities : cities as List<City>,
  );
}

extension CountryCopyWithExtension on Country {
  CountryCopyWith get copyWith => _CountryCopyWith(this);
}

/// Table schema of [Country] (generated).
final EntitySchema<Country> _countrySchema = EntitySchema<Country>(
  name: 'Country',
  idKind: IdKind.int_,
  encode: $Country.encode,
  decode: (id, r) => $Country.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$CountryLinked.new,
  fields: const <FieldDef>[FieldDef(12511, 'name', 'String')],
  indexes: <IndexDef<Country>>[],
  links: <LinkDef<Country>>[
    BacklinkDef<Country, City>(
      'cities',
      target: () => _citySchema,
      index: 'countryId',
      inverse: 0,
    ),
  ],
);

/// [Country] with relations filled in by data_x after loading (generated).
final class _$CountryLinked(Country e) extends Country implements DxLinked {
  this : _l0 = e.cities, super(id: e.id, name: e.name, cities: e.cities);

  List<City> _l0;

  @override
  List<City> get cities => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as List<City>;
    }
  }
}

/// Id lookups and index conditions of [Country] queries (generated).
extension CountryQueryStart on Query<Country, QStart> {
  Future<Country?> getById(int id) async => $dxGetByIdSync(this, id);

  Country? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Country?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Country?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Country?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Country, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Country, QAfterWhere> idBetween(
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

  Query<Country, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Country, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);
}

/// Relation loading of [Country] queries (generated).
extension CountryIncludes<S extends QAfterSort> on Query<Country, S> {
  /// Loads [Country.cities] for every result; [nested] loads relations below it.
  Query<Country, S> includeCities([
    Include<City> Function(Include<City> cities)? nested,
  ]) => $dxInclude(this, $dxSpec(_countrySchema.links[0], nested));
}

/// Relation loading of [Country] below an included relation (generated).
extension CountryNestedIncludes on Include<Country> {
  /// Also loads [Country.cities]; [nested] loads relations below it.
  Include<Country> includeCities([
    Include<City> Function(Include<City> cities)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_countrySchema.links[0], nested));
}

/// Writes of [Country] by id (generated).
extension CountryTable on EntityTable<Country> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Country?> update(int id, Country Function(Country current) change) =>
      $dxUpdate(this, id, change);

  Country? updateSync(int id, Country Function(Country current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- City ----

/// Record encoding of [City] (generated).
abstract final class $City {
  static void encode(City e, RecordWriter w) {
    w.field(12511).writeString(e.name);
    w.field(46264).writeInt(e.countryId);
  }

  static City decode(int id, RecordReader r) {
    String? _$name;
    int? _$countryId;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 12511:
          _$name = r.input.readString();
        case 46264:
          _$countryId = r.input.readInt();
        default:
          r.skip();
      }
    }
    return City(id: id, name: _$name ?? '', countryId: _$countryId ?? 0);
  }
}

/// `copyWith` of [City]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class CityCopyWith {
  City call({int id, String name, int countryId, Country? country});
}

final class _CityCopyWith implements CityCopyWith {
  const _CityCopyWith(this._v);

  final City _v;

  @override
  City call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? countryId = _dxUnset,
    Object? country = _dxUnset,
  }) => City(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    countryId: identical(countryId, _dxUnset) ? _v.countryId : countryId as int,
    country: identical(country, _dxUnset) ? _v.country : country as Country?,
  );
}

extension CityCopyWithExtension on City {
  CityCopyWith get copyWith => _CityCopyWith(this);
}

/// Table schema of [City] (generated).
final EntitySchema<City> _citySchema = EntitySchema<City>(
  name: 'City',
  idKind: IdKind.int_,
  encode: $City.encode,
  decode: (id, r) => $City.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  linked: _$CityLinked.new,
  fields: const <FieldDef>[
    FieldDef(12511, 'name', 'String'),
    FieldDef(46264, 'countryId', 'int'),
  ],
  indexes: <IndexDef<City>>[
    IndexDef<City>(
      'countryId',
      unique: false,
      multiEntry: false,
      fingerprint: 'int',
      keys: (e) {
        final x = e.countryId;
        return [indexKey((w) => w.indexInt(x))];
      },
    ),
  ],
  links: <LinkDef<City>>[
    ForwardLinkDef<City, Country>(
      'country',
      target: () => _countrySchema,
      foreignKey: (e) => e.countryId,
      inverse: 0,
    ),
  ],
);

/// [City] with relations filled in by data_x after loading (generated).
final class _$CityLinked(City e) extends City implements DxLinked {
  this
    : _l0 = e.country,
      super(id: e.id, name: e.name, countryId: e.countryId, country: e.country);

  Country? _l0;

  @override
  Country? get country => _l0;

  @override
  void $dxSetLink(int link, Object? value) {
    switch (link) {
      case 0:
        _l0 = value as Country?;
    }
  }
}

/// Id lookups and index conditions of [City] queries (generated).
extension CityQueryStart on Query<City, QStart> {
  Future<City?> getById(int id) async => $dxGetByIdSync(this, id);

  City? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<City?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<City?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<City?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<City, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<City, QAfterWhere> idBetween(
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

  Query<City, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<City, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<City, QAfterWhere> countryIdEqualTo(int value) {
    final k = indexKey((w) => w.indexInt(value));
    return $dxWhereIndex(this, 'countryId', Bound(k), Bound(k));
  }

  Query<City, QAfterWhere> countryIdBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'countryId',
    Bound(indexKey((w) => w.indexInt(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexInt(upper)), inclusive: includeUpper),
  );

  Query<City, QAfterWhere> countryIdGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'countryId',
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<City, QAfterWhere> countryIdLessThan(
    int value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'countryId',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexInt(value)), inclusive: include),
  );

  /// Every entity with a non-null countryId, in index order.
  Query<City, QAfterWhere> countryIdAny() =>
      $dxWhereIndex(this, 'countryId', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Relation loading of [City] queries (generated).
extension CityIncludes<S extends QAfterSort> on Query<City, S> {
  /// Loads [City.country] for every result; [nested] loads relations below it.
  Query<City, S> includeCountry([
    Include<Country> Function(Include<Country> country)? nested,
  ]) => $dxInclude(this, $dxSpec(_citySchema.links[0], nested));
}

/// Relation loading of [City] below an included relation (generated).
extension CityNestedIncludes on Include<City> {
  /// Also loads [City.country]; [nested] loads relations below it.
  Include<City> includeCountry([
    Include<Country> Function(Include<Country> country)? nested,
  ]) => $dxIncludeAlso(this, $dxSpec(_citySchema.links[0], nested));
}

/// Writes of [City] by id (generated).
extension CityTable on EntityTable<City> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<City?> update(int id, City Function(City current) change) =>
      $dxUpdate(this, id, change);

  City? updateSync(int id, City Function(City current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- License ----

/// Record encoding of [License] (generated).
abstract final class $License {
  static void encode(License e, RecordWriter w) {
    w.field(38341).writeString(e.code);
  }

  static License decode(int id, RecordReader r) {
    String? _$code;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 38341:
          _$code = r.input.readString();
        default:
          r.skip();
      }
    }
    return License(id: id, code: _$code ?? '');
  }
}

/// `copyWith` of [License]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class LicenseCopyWith {
  License call({int id, String code});
}

final class _LicenseCopyWith implements LicenseCopyWith {
  const _LicenseCopyWith(this._v);

  final License _v;

  @override
  License call({Object? id = _dxUnset, Object? code = _dxUnset}) => License(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    code: identical(code, _dxUnset) ? _v.code : code as String,
  );
}

extension LicenseCopyWithExtension on License {
  LicenseCopyWith get copyWith => _LicenseCopyWith(this);
}

/// Table schema of [License] (generated).
final EntitySchema<License> _licenseSchema = EntitySchema<License>(
  name: 'License',
  idKind: IdKind.int_,
  encode: $License.encode,
  decode: (id, r) => $License.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  fields: const <FieldDef>[FieldDef(38341, 'code', 'String')],
  indexes: <IndexDef<License>>[],
  links: <LinkDef<License>>[],
);

/// Id lookups and index conditions of [License] queries (generated).
extension LicenseQueryStart on Query<License, QStart> {
  Future<License?> getById(int id) async => $dxGetByIdSync(this, id);

  License? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<License?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<License?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<License?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<License, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<License, QAfterWhere> idBetween(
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

  Query<License, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<License, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);
}

/// Writes of [License] by id (generated).
extension LicenseTable on EntityTable<License> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<License?> update(int id, License Function(License current) change) =>
      $dxUpdate(this, id, change);

  License? updateSync(int id, License Function(License current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Article ----

/// Record encoding of [Article] (generated).
abstract final class $Article {
  static void encode(Article e, RecordWriter w) {
    w.field(56982).writeDateTime(e.createdAt);
    w.field(11628).writeString(e.title);
  }

  static Article decode(int id, RecordReader r) {
    DateTime? _$createdAt;
    String? _$title;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 56982:
          _$createdAt = r.input.readDateTime();
        case 11628:
          _$title = r.input.readString();
        default:
          r.skip();
      }
    }
    return Article(
      id: id,
      createdAt: _$createdAt ?? DateTime.fromMicrosecondsSinceEpoch(0),
      editedBy: null,
      title: _$title ?? '',
      draft: '',
    );
  }
}

/// `copyWith` of [Article]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class ArticleCopyWith {
  Article call({
    int id,
    DateTime createdAt,
    String? editedBy,
    String title,
    String draft,
  });
}

final class _ArticleCopyWith implements ArticleCopyWith {
  const _ArticleCopyWith(this._v);

  final Article _v;

  @override
  Article call({
    Object? id = _dxUnset,
    Object? createdAt = _dxUnset,
    Object? editedBy = _dxUnset,
    Object? title = _dxUnset,
    Object? draft = _dxUnset,
  }) => Article(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    createdAt: identical(createdAt, _dxUnset)
        ? _v.createdAt
        : createdAt as DateTime,
    editedBy: identical(editedBy, _dxUnset) ? _v.editedBy : editedBy as String?,
    title: identical(title, _dxUnset) ? _v.title : title as String,
    draft: identical(draft, _dxUnset) ? _v.draft : draft as String,
  );
}

extension ArticleCopyWithExtension on Article {
  ArticleCopyWith get copyWith => _ArticleCopyWith(this);
}

/// Table schema of [Article] (generated).
final EntitySchema<Article> _articleSchema = EntitySchema<Article>(
  name: 'Article',
  idKind: IdKind.int_,
  encode: $Article.encode,
  decode: (id, r) => $Article.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  fields: const <FieldDef>[
    FieldDef(56982, 'createdAt', 'DateTime'),
    FieldDef(11628, 'title', 'String'),
  ],
  indexes: <IndexDef<Article>>[
    IndexDef<Article>(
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
  links: <LinkDef<Article>>[],
);

/// Id lookups and index conditions of [Article] queries (generated).
extension ArticleQueryStart on Query<Article, QStart> {
  Future<Article?> getById(int id) async => $dxGetByIdSync(this, id);

  Article? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Article?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Article?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Article?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Article, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Article, QAfterWhere> idBetween(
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

  Query<Article, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Article, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Article, QAfterWhere> createdAtEqualTo(DateTime value) {
    final k = indexKey((w) => w.indexDateTime(value));
    return $dxWhereIndex(this, 'createdAt', Bound(k), Bound(k));
  }

  Query<Article, QAfterWhere> createdAtBetween(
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

  Query<Article, QAfterWhere> createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'createdAt',
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Article, QAfterWhere> createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'createdAt',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
  );

  /// Every entity with a non-null createdAt, in index order.
  Query<Article, QAfterWhere> createdAtAny() =>
      $dxWhereIndex(this, 'createdAt', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Writes of [Article] by id (generated).
extension ArticleTable on EntityTable<Article> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Article?> update(int id, Article Function(Article current) change) =>
      $dxUpdate(this, id, change);

  Article? updateSync(int id, Article Function(Article current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Remark ----

/// Record encoding of [Remark] (generated).
abstract final class $Remark {
  static void encode(Remark e, RecordWriter w) {
    w.field(56982).writeDateTime(e.createdAt);
    w.field(62424).writeString(e.text);
  }

  static Remark decode(int id, RecordReader r) {
    DateTime? _$createdAt;
    String? _$text;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 56982:
          _$createdAt = r.input.readDateTime();
        case 62424:
          _$text = r.input.readString();
        default:
          r.skip();
      }
    }
    return Remark(
      id: id,
      createdAt: _$createdAt ?? DateTime.fromMicrosecondsSinceEpoch(0),
      editedBy: null,
      text: _$text ?? '',
    );
  }
}

/// `copyWith` of [Remark]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class RemarkCopyWith {
  Remark call({int id, DateTime createdAt, String? editedBy, String text});
}

final class _RemarkCopyWith implements RemarkCopyWith {
  const _RemarkCopyWith(this._v);

  final Remark _v;

  @override
  Remark call({
    Object? id = _dxUnset,
    Object? createdAt = _dxUnset,
    Object? editedBy = _dxUnset,
    Object? text = _dxUnset,
  }) => Remark(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    createdAt: identical(createdAt, _dxUnset)
        ? _v.createdAt
        : createdAt as DateTime,
    editedBy: identical(editedBy, _dxUnset) ? _v.editedBy : editedBy as String?,
    text: identical(text, _dxUnset) ? _v.text : text as String,
  );
}

extension RemarkCopyWithExtension on Remark {
  RemarkCopyWith get copyWith => _RemarkCopyWith(this);
}

/// Table schema of [Remark] (generated).
final EntitySchema<Remark> _remarkSchema = EntitySchema<Remark>(
  name: 'Remark',
  idKind: IdKind.int_,
  encode: $Remark.encode,
  decode: (id, r) => $Remark.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  fields: const <FieldDef>[
    FieldDef(56982, 'createdAt', 'DateTime'),
    FieldDef(62424, 'text', 'String'),
  ],
  indexes: <IndexDef<Remark>>[
    IndexDef<Remark>(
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
  links: <LinkDef<Remark>>[],
);

/// Id lookups and index conditions of [Remark] queries (generated).
extension RemarkQueryStart on Query<Remark, QStart> {
  Future<Remark?> getById(int id) async => $dxGetByIdSync(this, id);

  Remark? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Remark?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Remark?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Remark?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Remark, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Remark, QAfterWhere> idBetween(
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

  Query<Remark, QAfterWhere> idGreaterThan(int value, {bool include = false}) =>
      $dxWhereId(this, value, null, includeLower: include);

  Query<Remark, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Remark, QAfterWhere> createdAtEqualTo(DateTime value) {
    final k = indexKey((w) => w.indexDateTime(value));
    return $dxWhereIndex(this, 'createdAt', Bound(k), Bound(k));
  }

  Query<Remark, QAfterWhere> createdAtBetween(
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

  Query<Remark, QAfterWhere> createdAtGreaterThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'createdAt',
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Remark, QAfterWhere> createdAtLessThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'createdAt',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
  );

  /// Every entity with a non-null createdAt, in index order.
  Query<Remark, QAfterWhere> createdAtAny() =>
      $dxWhereIndex(this, 'createdAt', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Writes of [Remark] by id (generated).
extension RemarkTable on EntityTable<Remark> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Remark?> update(int id, Remark Function(Remark current) change) =>
      $dxUpdate(this, id, change);

  Remark? updateSync(int id, Remark Function(Remark current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Address ----

/// Record encoding of [Address] (generated).
abstract final class $Address {
  static void encode(Address e, RecordWriter w) {
    w.field(35974).writeString(e.city);
    final _$zip = e.zip;
    if (_$zip != null) w.field(55350).writeString(_$zip);
  }

  static Address decode(RecordReader r) {
    String? _$city;
    String? _$zip;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 35974:
          _$city = r.input.readString();
        case 55350:
          _$zip = r.input.readString();
        default:
          r.skip();
      }
    }
    return Address(_$city ?? '', zip: _$zip);
  }
}

/// `copyWith` of [Address]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class AddressCopyWith {
  Address call({String city, String? zip});
}

final class _AddressCopyWith implements AddressCopyWith {
  const _AddressCopyWith(this._v);

  final Address _v;

  @override
  Address call({Object? city = _dxUnset, Object? zip = _dxUnset}) => Address(
    identical(city, _dxUnset) ? _v.city : city as String,
    zip: identical(zip, _dxUnset) ? _v.zip : zip as String?,
  );
}

extension AddressCopyWithExtension on Address {
  AddressCopyWith get copyWith => _AddressCopyWith(this);
}

// ---- Sketch ----

/// Record encoding of [Sketch] (generated).
abstract final class $Sketch {
  static void encode(Sketch e, RecordWriter w) {
    w.field(62424).writeString(e.text);
    final _$author = e.author;
    if (_$author != null) w.field(62764).writeString(_$author);
  }

  static Sketch decode(RecordReader r) {
    String? _$text;
    String? _$author;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 62424:
          _$text = r.input.readString();
        case 62764:
          _$author = r.input.readString();
        default:
          r.skip();
      }
    }
    return Sketch(_$text ?? '', -1, _$author);
  }
}

/// `copyWith` of [Sketch]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class SketchCopyWith {
  Sketch call({String text, int cursor, String? author});
}

final class _SketchCopyWith implements SketchCopyWith {
  const _SketchCopyWith(this._v);

  final Sketch _v;

  @override
  Sketch call({
    Object? text = _dxUnset,
    Object? cursor = _dxUnset,
    Object? author = _dxUnset,
  }) => Sketch(
    identical(text, _dxUnset) ? _v.text : text as String,
    identical(cursor, _dxUnset) ? _v.cursor : cursor as int,
    identical(author, _dxUnset) ? _v.author : author as String?,
  );
}

extension SketchCopyWithExtension on Sketch {
  SketchCopyWith get copyWith => _SketchCopyWith(this);
}

// ---- Preferences ----

/// Record encoding of [Preferences] (generated).
abstract final class $Preferences {
  static void encode(Preferences e, RecordWriter w) {
    w.field(41688).writeBool(e.darkMode);
    w.field(33172).writeString(e.language);
    final _$fontSize = e.fontSize;
    if (_$fontSize != null) w.field(11760).writeInt(_$fontSize);
    w.field(37856).writeList(e.pinned, (w, e) => w.writeString(e));
  }

  static Preferences decode(RecordReader r) {
    bool? _$darkMode;
    String? _$language;
    int? _$fontSize;
    List<String>? _$pinned;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 41688:
          _$darkMode = r.input.readBool();
        case 33172:
          _$language = r.input.readString();
        case 11760:
          _$fontSize = r.input.readInt();
        case 37856:
          _$pinned = r.input.readList<String>((r) => r.readString() ?? '');
        default:
          r.skip();
      }
    }
    return Preferences(
      darkMode: _$darkMode ?? false,
      language: _$language ?? 'en',
      fontSize: _$fontSize,
      pinned: _$pinned ?? const [],
    );
  }
}

/// `copyWith` of [Preferences]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class PreferencesCopyWith {
  Preferences call({
    bool darkMode,
    String language,
    int? fontSize,
    List<String> pinned,
  });
}

final class _PreferencesCopyWith implements PreferencesCopyWith {
  const _PreferencesCopyWith(this._v);

  final Preferences _v;

  @override
  Preferences call({
    Object? darkMode = _dxUnset,
    Object? language = _dxUnset,
    Object? fontSize = _dxUnset,
    Object? pinned = _dxUnset,
  }) => Preferences(
    darkMode: identical(darkMode, _dxUnset) ? _v.darkMode : darkMode as bool,
    language: identical(language, _dxUnset) ? _v.language : language as String,
    fontSize: identical(fontSize, _dxUnset) ? _v.fontSize : fontSize as int?,
    pinned: identical(pinned, _dxUnset) ? _v.pinned : pinned as List<String>,
  );
}

extension PreferencesCopyWithExtension on Preferences {
  PreferencesCopyWith get copyWith => _PreferencesCopyWith(this);
}

/// Box value codec of [Address] (generated).
final class _$AddressCodec extends $DxCodec<Address> {
  const _$AddressCodec();

  @override
  void encode(Address value, BytesWriter w) {
    final rw = RecordWriter(w);
    $Address.encode(value, rw);
    rw.end();
  }

  @override
  Address decode(BytesReader r) => $Address.decode(RecordReader(r));

  @override
  bool get immutable => true;
}

/// Box value codec of [Person] (generated).
final class _$PersonCodec extends $DxCodec<Person> {
  const _$PersonCodec();

  @override
  void encode(Person value, BytesWriter w) {
    final rw = RecordWriter(w);
    rw.field(0).writeInt(value.id);
    $Person.encode(value, rw);
    rw.end();
  }

  @override
  Person decode(BytesReader r) => $Person.decode(0, RecordReader(r));
}

/// Box value codec of [Sketch] (generated).
final class _$SketchCodec extends $DxCodec<Sketch> {
  const _$SketchCodec();

  @override
  void encode(Sketch value, BytesWriter w) {
    final rw = RecordWriter(w);
    $Sketch.encode(value, rw);
    rw.end();
  }

  @override
  Sketch decode(BytesReader r) => $Sketch.decode(RecordReader(r));

  @override
  bool get immutable => true;
}

/// Box value codec of [Preferences] (generated).
final class _$PreferencesCodec extends $DxCodec<Preferences> {
  const _$PreferencesCodec();

  @override
  void encode(Preferences value, BytesWriter w) {
    final rw = RecordWriter(w);
    $Preferences.encode(value, rw);
    rw.end();
  }

  @override
  Preferences decode(BytesReader r) => $Preferences.decode(RecordReader(r));
}
