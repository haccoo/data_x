// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// ignore_for_file: type=lint, unused_element, unnecessary_null_comparison, unnecessary_cast

part of 'database.dart';

// **************************************************************************
// DataXGenerator
// **************************************************************************

const Object _dxUnset = Object();

/// Schemas of [Database] (generated).
final DataXSchemas _schemas = DataXSchemas(
  tables: <Type, EntitySchema<Object?>>{
    Car: _carSchema,
    Passenger: _passengerSchema,
    Country: _countrySchema,
    City: _citySchema,
    License: _licenseSchema,
    Product: _productSchema,
    Account: _accountSchema,
    Transfer: _transferSchema,
  },
  codecs: <Type, Object>{
    Settings: const _$SettingsCodec(),
    Note: const _$NoteCodec(),
  },
);

// ---- Car ----

/// Record encoding of [Car] (generated).
abstract final class $Car {
  static void encode(Car e, RecordWriter w) {
    w.field(12511).writeString(e.name);
    w.field(54993).writeString(e.model);
  }

  static Car decode(int id, RecordReader r) {
    String? _$name;
    String? _$model;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 12511:
          _$name = r.input.readString();
        case 54993:
          _$model = r.input.readString();
        default:
          r.skip();
      }
    }
    return Car(id: id, name: _$name ?? '', model: _$model ?? '');
  }
}

/// `copyWith` of [Car]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class CarCopyWith {
  Car call({int id, String name, String model, List<Passenger> passengers});
}

final class _CarCopyWith implements CarCopyWith {
  const _CarCopyWith(this._v);

  final Car _v;

  @override
  Car call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? model = _dxUnset,
    Object? passengers = _dxUnset,
  }) => Car(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    model: identical(model, _dxUnset) ? _v.model : model as String,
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
  fields: const <FieldDef>[
    FieldDef(12511, 'name', 'String'),
    FieldDef(54993, 'model', 'String'),
  ],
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
      super(id: e.id, name: e.name, model: e.model, passengers: e.passengers);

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
    w.field(22355).writeInt(e.carId);
    w.field(12511).writeString(e.name);
    w.field(26077).writeInt(e.age);
    final _$countryId = e.countryId;
    if (_$countryId != null) w.field(46264).writeInt(_$countryId);
    final _$licenseId = e.licenseId;
    if (_$licenseId != null) w.field(28953).writeInt(_$licenseId);
  }

  static Passenger decode(int id, RecordReader r) {
    int? _$carId;
    String? _$name;
    int? _$age;
    int? _$countryId;
    int? _$licenseId;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 22355:
          _$carId = r.input.readInt();
        case 12511:
          _$name = r.input.readString();
        case 26077:
          _$age = r.input.readInt();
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
      carId: _$carId ?? 0,
      name: _$name ?? '',
      age: _$age ?? 0,
      countryId: _$countryId,
      licenseId: _$licenseId,
    );
  }
}

/// `copyWith` of [Passenger]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class PassengerCopyWith {
  Passenger call({
    int id,
    int carId,
    String name,
    int age,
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
    Object? carId = _dxUnset,
    Object? name = _dxUnset,
    Object? age = _dxUnset,
    Object? countryId = _dxUnset,
    Object? licenseId = _dxUnset,
    Object? car = _dxUnset,
    Object? country = _dxUnset,
    Object? license = _dxUnset,
  }) => Passenger(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    carId: identical(carId, _dxUnset) ? _v.carId : carId as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    age: identical(age, _dxUnset) ? _v.age : age as int,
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
    FieldDef(22355, 'carId', 'int'),
    FieldDef(12511, 'name', 'String'),
    FieldDef(26077, 'age', 'int'),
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
        carId: e.carId,
        name: e.name,
        age: e.age,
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
    w.field(5437).writeString(e.flag);
  }

  static Country decode(int id, RecordReader r) {
    String? _$name;
    String? _$flag;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 12511:
          _$name = r.input.readString();
        case 5437:
          _$flag = r.input.readString();
        default:
          r.skip();
      }
    }
    return Country(id: id, name: _$name ?? '', flag: _$flag ?? '');
  }
}

/// `copyWith` of [Country]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class CountryCopyWith {
  Country call({int id, String name, String flag, List<City> cities});
}

final class _CountryCopyWith implements CountryCopyWith {
  const _CountryCopyWith(this._v);

  final Country _v;

  @override
  Country call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? flag = _dxUnset,
    Object? cities = _dxUnset,
  }) => Country(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    flag: identical(flag, _dxUnset) ? _v.flag : flag as String,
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
  fields: const <FieldDef>[
    FieldDef(12511, 'name', 'String'),
    FieldDef(5437, 'flag', 'String'),
  ],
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
  this
    : _l0 = e.cities,
      super(id: e.id, name: e.name, flag: e.flag, cities: e.cities);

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
    w.field(46264).writeInt(e.countryId);
    w.field(12511).writeString(e.name);
  }

  static City decode(int id, RecordReader r) {
    int? _$countryId;
    String? _$name;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 46264:
          _$countryId = r.input.readInt();
        case 12511:
          _$name = r.input.readString();
        default:
          r.skip();
      }
    }
    return City(id: id, countryId: _$countryId ?? 0, name: _$name ?? '');
  }
}

/// `copyWith` of [City]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class CityCopyWith {
  City call({int id, int countryId, String name, Country? country});
}

final class _CityCopyWith implements CityCopyWith {
  const _CityCopyWith(this._v);

  final City _v;

  @override
  City call({
    Object? id = _dxUnset,
    Object? countryId = _dxUnset,
    Object? name = _dxUnset,
    Object? country = _dxUnset,
  }) => City(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    countryId: identical(countryId, _dxUnset) ? _v.countryId : countryId as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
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
    FieldDef(46264, 'countryId', 'int'),
    FieldDef(12511, 'name', 'String'),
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
      super(id: e.id, countryId: e.countryId, name: e.name, country: e.country);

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
    w.field(10841).writeString(e.vehicles);
  }

  static License decode(int id, RecordReader r) {
    String? _$code;
    String? _$vehicles;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 38341:
          _$code = r.input.readString();
        case 10841:
          _$vehicles = r.input.readString();
        default:
          r.skip();
      }
    }
    return License(id: id, code: _$code ?? '', vehicles: _$vehicles ?? '');
  }
}

/// `copyWith` of [License]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class LicenseCopyWith {
  License call({int id, String code, String vehicles});
}

final class _LicenseCopyWith implements LicenseCopyWith {
  const _LicenseCopyWith(this._v);

  final License _v;

  @override
  License call({
    Object? id = _dxUnset,
    Object? code = _dxUnset,
    Object? vehicles = _dxUnset,
  }) => License(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    code: identical(code, _dxUnset) ? _v.code : code as String,
    vehicles: identical(vehicles, _dxUnset) ? _v.vehicles : vehicles as String,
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
  fields: const <FieldDef>[
    FieldDef(38341, 'code', 'String'),
    FieldDef(10841, 'vehicles', 'String'),
  ],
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

// ---- Product ----

/// Record encoding of [Product] (generated).
abstract final class $Product {
  static void encode(Product e, RecordWriter w) {
    w.field(12511).writeString(e.name);
    w.field(36190).writeString(e.category.name);
    w.field(20078).writeDouble(e.price);
    w.field(16793).writeInt(e.stock);
    w.field(8118).writeList(e.tags, (w, e) => w.writeString(e));
  }

  static Product decode(int id, RecordReader r) {
    String? _$name;
    Category? _$category;
    double? _$price;
    int? _$stock;
    List<String>? _$tags;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 12511:
          _$name = r.input.readString();
        case 36190:
          _$category = Category.values.asNameMap()[r.input.readString()];
        case 20078:
          _$price = r.input.readDouble();
        case 16793:
          _$stock = r.input.readInt();
        case 8118:
          _$tags = r.input.readList<String>((r) => r.readString() ?? '');
        default:
          r.skip();
      }
    }
    return Product(
      id: id,
      name: _$name ?? '',
      category: _$category ?? Category.values.first,
      price: _$price ?? 0.0,
      stock: _$stock ?? 0,
      tags: _$tags ?? const [],
    );
  }
}

/// `copyWith` of [Product]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class ProductCopyWith {
  Product call({
    int id,
    String name,
    Category category,
    double price,
    int stock,
    List<String> tags,
  });
}

final class _ProductCopyWith implements ProductCopyWith {
  const _ProductCopyWith(this._v);

  final Product _v;

  @override
  Product call({
    Object? id = _dxUnset,
    Object? name = _dxUnset,
    Object? category = _dxUnset,
    Object? price = _dxUnset,
    Object? stock = _dxUnset,
    Object? tags = _dxUnset,
  }) => Product(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    name: identical(name, _dxUnset) ? _v.name : name as String,
    category: identical(category, _dxUnset)
        ? _v.category
        : category as Category,
    price: identical(price, _dxUnset) ? _v.price : price as double,
    stock: identical(stock, _dxUnset) ? _v.stock : stock as int,
    tags: identical(tags, _dxUnset) ? _v.tags : tags as List<String>,
  );
}

extension ProductCopyWithExtension on Product {
  ProductCopyWith get copyWith => _ProductCopyWith(this);
}

/// Table schema of [Product] (generated).
final EntitySchema<Product> _productSchema = EntitySchema<Product>(
  name: 'Product',
  idKind: IdKind.int_,
  encode: $Product.encode,
  decode: (id, r) => $Product.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  fields: const <FieldDef>[
    FieldDef(12511, 'name', 'String'),
    FieldDef(36190, 'category', 'enum'),
    FieldDef(20078, 'price', 'double'),
    FieldDef(16793, 'stock', 'int'),
    FieldDef(8118, 'tags', 'List<String>', hasDefault: true),
  ],
  indexes: <IndexDef<Product>>[
    IndexDef<Product>(
      'name',
      unique: false,
      multiEntry: false,
      fingerprint: 'string',
      keys: (e) {
        final x = e.name;
        return [indexKey((w) => w.indexString(x))];
      },
    ),
    IndexDef<Product>(
      'category',
      unique: false,
      multiEntry: false,
      fingerprint: 'enum',
      keys: (e) {
        final x = e.category;
        return [indexKey((w) => w.indexString(x.name))];
      },
    ),
    IndexDef<Product>(
      'price',
      unique: false,
      multiEntry: false,
      fingerprint: 'double',
      keys: (e) {
        final x = e.price;
        return [indexKey((w) => w.indexDouble(x))];
      },
    ),
    IndexDef<Product>(
      'tags',
      unique: false,
      multiEntry: true,
      fingerprint: 'list<string>',
      keys: (e) => [for (final x in e.tags) indexKey((w) => w.indexString(x))],
    ),
  ],
  links: <LinkDef<Product>>[],
);

/// Id lookups and index conditions of [Product] queries (generated).
extension ProductQueryStart on Query<Product, QStart> {
  Future<Product?> getById(int id) async => $dxGetByIdSync(this, id);

  Product? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Product?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Product?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Product?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Product, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Product, QAfterWhere> idBetween(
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

  Query<Product, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Product, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Product, QAfterWhere> nameEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'name', Bound(k), Bound(k));
  }

  Query<Product, QAfterWhere> nameBetween(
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

  Query<Product, QAfterWhere> nameGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'name',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<Product, QAfterWhere> nameLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'name',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null name, in index order.
  Query<Product, QAfterWhere> nameAny() =>
      $dxWhereIndex(this, 'name', Bound.tagStart(5), Bound.tagEnd(5));

  Query<Product, QAfterWhere> nameStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'name',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }

  Query<Product, QAfterWhere> categoryEqualTo(Category value) {
    final k = indexKey((w) => w.indexString(value.name));
    return $dxWhereIndex(this, 'category', Bound(k), Bound(k));
  }

  /// Every entity with a non-null category.
  Query<Product, QAfterWhere> categoryAny() =>
      $dxWhereIndex(this, 'category', Bound.tagStart(5), Bound.tagEnd(5));

  Query<Product, QAfterWhere> priceEqualTo(double value) {
    final k = indexKey((w) => w.indexDouble(value));
    return $dxWhereIndex(this, 'price', Bound(k), Bound(k));
  }

  Query<Product, QAfterWhere> priceBetween(
    double lower,
    double upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'price',
    Bound(indexKey((w) => w.indexDouble(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexDouble(upper)), inclusive: includeUpper),
  );

  Query<Product, QAfterWhere> priceGreaterThan(
    double value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'price',
    Bound(indexKey((w) => w.indexDouble(value)), inclusive: include),
    Bound.tagEnd(4),
  );

  Query<Product, QAfterWhere> priceLessThan(
    double value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'price',
    Bound.tagStart(4),
    Bound(indexKey((w) => w.indexDouble(value)), inclusive: include),
  );

  /// Every entity with a non-null price, in index order.
  Query<Product, QAfterWhere> priceAny() =>
      $dxWhereIndex(this, 'price', Bound.tagStart(4), Bound.tagEnd(4));

  Query<Product, QAfterWhere> tagsElementEqualTo(String value) {
    final k = indexKey((w) => w.indexString(value));
    return $dxWhereIndex(this, 'tags', Bound(k), Bound(k));
  }

  Query<Product, QAfterWhere> tagsElementBetween(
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

  Query<Product, QAfterWhere> tagsElementGreaterThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
    Bound.tagEnd(5),
  );

  Query<Product, QAfterWhere> tagsElementLessThan(
    String value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'tags',
    Bound.tagStart(5),
    Bound(indexKey((w) => w.indexString(value)), inclusive: include),
  );

  /// Every entity with a non-null tags, in index order.
  Query<Product, QAfterWhere> tagsElementAny() =>
      $dxWhereIndex(this, 'tags', Bound.tagStart(5), Bound.tagEnd(5));

  Query<Product, QAfterWhere> tagsElementStartsWith(String prefix) {
    final (lo, hi) = stringPrefixRange(prefix);
    return $dxWhereIndex(
      this,
      'tags',
      Bound(lo),
      hi == null ? Bound.unbounded : Bound(hi, inclusive: false),
    );
  }
}

/// Writes of [Product] by id (generated).
extension ProductTable on EntityTable<Product> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Product?> update(int id, Product Function(Product current) change) =>
      $dxUpdate(this, id, change);

  Product? updateSync(int id, Product Function(Product current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Account ----

/// Record encoding of [Account] (generated).
abstract final class $Account {
  static void encode(Account e, RecordWriter w) {
    w.field(47539).writeString(e.owner);
    w.field(2673).writeInt(e.balance);
  }

  static Account decode(int id, RecordReader r) {
    String? _$owner;
    int? _$balance;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 47539:
          _$owner = r.input.readString();
        case 2673:
          _$balance = r.input.readInt();
        default:
          r.skip();
      }
    }
    return Account(id: id, owner: _$owner ?? '', balance: _$balance ?? 0);
  }
}

/// `copyWith` of [Account]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class AccountCopyWith {
  Account call({int id, String owner, int balance});
}

final class _AccountCopyWith implements AccountCopyWith {
  const _AccountCopyWith(this._v);

  final Account _v;

  @override
  Account call({
    Object? id = _dxUnset,
    Object? owner = _dxUnset,
    Object? balance = _dxUnset,
  }) => Account(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    owner: identical(owner, _dxUnset) ? _v.owner : owner as String,
    balance: identical(balance, _dxUnset) ? _v.balance : balance as int,
  );
}

extension AccountCopyWithExtension on Account {
  AccountCopyWith get copyWith => _AccountCopyWith(this);
}

/// Table schema of [Account] (generated).
final EntitySchema<Account> _accountSchema = EntitySchema<Account>(
  name: 'Account',
  idKind: IdKind.int_,
  encode: $Account.encode,
  decode: (id, r) => $Account.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  fields: const <FieldDef>[
    FieldDef(47539, 'owner', 'String'),
    FieldDef(2673, 'balance', 'int'),
  ],
  indexes: <IndexDef<Account>>[],
  links: <LinkDef<Account>>[],
);

/// Id lookups and index conditions of [Account] queries (generated).
extension AccountQueryStart on Query<Account, QStart> {
  Future<Account?> getById(int id) async => $dxGetByIdSync(this, id);

  Account? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Account?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Account?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Account?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Account, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Account, QAfterWhere> idBetween(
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

  Query<Account, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Account, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);
}

/// Writes of [Account] by id (generated).
extension AccountTable on EntityTable<Account> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Account?> update(int id, Account Function(Account current) change) =>
      $dxUpdate(this, id, change);

  Account? updateSync(int id, Account Function(Account current) change) =>
      $dxUpdateSync(this, id, change);

  /// Deletes the entity [id]; returns whether it existed.
  Future<bool> delete(int id) => $dxDelete(this, id);

  bool deleteSync(int id) => $dxDeleteSync(this, id);

  /// Deletes [ids] in one transaction, or every entity when [ids] is null;
  /// returns how many were deleted.
  Future<int> deleteAll([Iterable<int>? ids]) => $dxDeleteAll(this, ids);

  int deleteAllSync([Iterable<int>? ids]) => $dxDeleteAllSync(this, ids);
}

// ---- Transfer ----

/// Record encoding of [Transfer] (generated).
abstract final class $Transfer {
  static void encode(Transfer e, RecordWriter w) {
    w.field(30701).writeInt(e.fromId);
    w.field(31296).writeInt(e.toId);
    w.field(14796).writeInt(e.amount);
    w.field(17069).writeDateTime(e.at);
  }

  static Transfer decode(int id, RecordReader r) {
    int? _$fromId;
    int? _$toId;
    int? _$amount;
    DateTime? _$at;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 0:
          id = r.input.readInt() ?? id;
        case 30701:
          _$fromId = r.input.readInt();
        case 31296:
          _$toId = r.input.readInt();
        case 14796:
          _$amount = r.input.readInt();
        case 17069:
          _$at = r.input.readDateTime();
        default:
          r.skip();
      }
    }
    return Transfer(
      id: id,
      fromId: _$fromId ?? 0,
      toId: _$toId ?? 0,
      amount: _$amount ?? 0,
      at: _$at ?? DateTime.fromMicrosecondsSinceEpoch(0),
    );
  }
}

/// `copyWith` of [Transfer]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class TransferCopyWith {
  Transfer call({int id, int fromId, int toId, int amount, DateTime at});
}

final class _TransferCopyWith implements TransferCopyWith {
  const _TransferCopyWith(this._v);

  final Transfer _v;

  @override
  Transfer call({
    Object? id = _dxUnset,
    Object? fromId = _dxUnset,
    Object? toId = _dxUnset,
    Object? amount = _dxUnset,
    Object? at = _dxUnset,
  }) => Transfer(
    id: identical(id, _dxUnset) ? _v.id : id as int,
    fromId: identical(fromId, _dxUnset) ? _v.fromId : fromId as int,
    toId: identical(toId, _dxUnset) ? _v.toId : toId as int,
    amount: identical(amount, _dxUnset) ? _v.amount : amount as int,
    at: identical(at, _dxUnset) ? _v.at : at as DateTime,
  );
}

extension TransferCopyWithExtension on Transfer {
  TransferCopyWith get copyWith => _TransferCopyWith(this);
}

/// Table schema of [Transfer] (generated).
final EntitySchema<Transfer> _transferSchema = EntitySchema<Transfer>(
  name: 'Transfer',
  idKind: IdKind.int_,
  encode: $Transfer.encode,
  decode: (id, r) => $Transfer.decode(id as int, r),
  getId: (e) => e.id,
  withId: (e, id) => e.copyWith(id: id as int),
  immutable: true,
  fields: const <FieldDef>[
    FieldDef(30701, 'fromId', 'int'),
    FieldDef(31296, 'toId', 'int'),
    FieldDef(14796, 'amount', 'int'),
    FieldDef(17069, 'at', 'DateTime'),
  ],
  indexes: <IndexDef<Transfer>>[
    IndexDef<Transfer>(
      'at',
      unique: false,
      multiEntry: false,
      fingerprint: 'datetime',
      keys: (e) {
        final x = e.at;
        return [indexKey((w) => w.indexDateTime(x))];
      },
    ),
  ],
  links: <LinkDef<Transfer>>[],
);

/// Id lookups and index conditions of [Transfer] queries (generated).
extension TransferQueryStart on Query<Transfer, QStart> {
  Future<Transfer?> getById(int id) async => $dxGetByIdSync(this, id);

  Transfer? getByIdSync(int id) => $dxGetByIdSync(this, id);

  /// Entities for [ids] in order; null where missing.
  Future<List<Transfer?>> getByIds(Iterable<int> ids) async =>
      $dxGetByIdsSync(this, ids);

  List<Transfer?> getByIdsSync(Iterable<int> ids) => $dxGetByIdsSync(this, ids);

  /// Emits the entity [id] (null while there is none) now when [fireImmediately],
  /// and again after every commit that wrote or deleted it.
  Stream<Transfer?> watchById(int id, {bool fireImmediately = true}) =>
      $dxWatchById(this, id, fireImmediately: fireImmediately);

  Query<Transfer, QAfterWhere> idEqualTo(int id) => $dxWhereId(this, id, id);

  Query<Transfer, QAfterWhere> idBetween(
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

  Query<Transfer, QAfterWhere> idGreaterThan(
    int value, {
    bool include = false,
  }) => $dxWhereId(this, value, null, includeLower: include);

  Query<Transfer, QAfterWhere> idLessThan(int value, {bool include = false}) =>
      $dxWhereId(this, null, value, includeUpper: include);

  Query<Transfer, QAfterWhere> atEqualTo(DateTime value) {
    final k = indexKey((w) => w.indexDateTime(value));
    return $dxWhereIndex(this, 'at', Bound(k), Bound(k));
  }

  Query<Transfer, QAfterWhere> atBetween(
    DateTime lower,
    DateTime upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) => $dxWhereIndex(
    this,
    'at',
    Bound(indexKey((w) => w.indexDateTime(lower)), inclusive: includeLower),
    Bound(indexKey((w) => w.indexDateTime(upper)), inclusive: includeUpper),
  );

  Query<Transfer, QAfterWhere> atGreaterThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'at',
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
    Bound.tagEnd(3),
  );

  Query<Transfer, QAfterWhere> atLessThan(
    DateTime value, {
    bool include = false,
  }) => $dxWhereIndex(
    this,
    'at',
    Bound.tagStart(3),
    Bound(indexKey((w) => w.indexDateTime(value)), inclusive: include),
  );

  /// Every entity with a non-null at, in index order.
  Query<Transfer, QAfterWhere> atAny() =>
      $dxWhereIndex(this, 'at', Bound.tagStart(3), Bound.tagEnd(3));
}

/// Writes of [Transfer] by id (generated).
extension TransferTable on EntityTable<Transfer> {
  /// Replaces the entity [id] with what [change] returns for the stored one, and
  /// returns it; null (and [change] is not called) when there is none. Reading and
  /// writing are one transaction: changes made at the same time are all kept.
  Future<Transfer?> update(
    int id,
    Transfer Function(Transfer current) change,
  ) => $dxUpdate(this, id, change);

  Transfer? updateSync(int id, Transfer Function(Transfer current) change) =>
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
    w.field(39254).writeString(e.userName);
    w.field(41688).writeBool(e.darkMode);
    w.field(11739).writeDouble(e.fontScale);
  }

  static Settings decode(RecordReader r) {
    String? _$userName;
    bool? _$darkMode;
    double? _$fontScale;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 39254:
          _$userName = r.input.readString();
        case 41688:
          _$darkMode = r.input.readBool();
        case 11739:
          _$fontScale = r.input.readDouble();
        default:
          r.skip();
      }
    }
    return Settings(
      userName: _$userName ?? 'Guest',
      darkMode: _$darkMode ?? false,
      fontScale: _$fontScale ?? 1,
    );
  }
}

/// `copyWith` of [Settings]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class SettingsCopyWith {
  Settings call({String userName, bool darkMode, double fontScale});
}

final class _SettingsCopyWith implements SettingsCopyWith {
  const _SettingsCopyWith(this._v);

  final Settings _v;

  @override
  Settings call({
    Object? userName = _dxUnset,
    Object? darkMode = _dxUnset,
    Object? fontScale = _dxUnset,
  }) => Settings(
    userName: identical(userName, _dxUnset) ? _v.userName : userName as String,
    darkMode: identical(darkMode, _dxUnset) ? _v.darkMode : darkMode as bool,
    fontScale: identical(fontScale, _dxUnset)
        ? _v.fontScale
        : fontScale as double,
  );
}

extension SettingsCopyWithExtension on Settings {
  SettingsCopyWith get copyWith => _SettingsCopyWith(this);
}

// ---- Note ----

/// Record encoding of [Note] (generated).
abstract final class $Note {
  static void encode(Note e, RecordWriter w) {
    w.field(62424).writeString(e.text);
    w.field(56982).writeDateTime(e.createdAt);
    w.field(37856).writeBool(e.pinned);
  }

  static Note decode(RecordReader r) {
    String? _$text;
    DateTime? _$createdAt;
    bool? _$pinned;
    while (r.nextField()) {
      switch (r.fieldId) {
        case 62424:
          _$text = r.input.readString();
        case 56982:
          _$createdAt = r.input.readDateTime();
        case 37856:
          _$pinned = r.input.readBool();
        default:
          r.skip();
      }
    }
    return Note(
      text: _$text ?? '',
      createdAt: _$createdAt ?? DateTime.fromMicrosecondsSinceEpoch(0),
      pinned: _$pinned ?? false,
    );
  }
}

/// `copyWith` of [Note]: unnamed fields keep their value; nullable fields can be set to null.
abstract interface class NoteCopyWith {
  Note call({String text, DateTime createdAt, bool pinned});
}

final class _NoteCopyWith implements NoteCopyWith {
  const _NoteCopyWith(this._v);

  final Note _v;

  @override
  Note call({
    Object? text = _dxUnset,
    Object? createdAt = _dxUnset,
    Object? pinned = _dxUnset,
  }) => Note(
    text: identical(text, _dxUnset) ? _v.text : text as String,
    createdAt: identical(createdAt, _dxUnset)
        ? _v.createdAt
        : createdAt as DateTime,
    pinned: identical(pinned, _dxUnset) ? _v.pinned : pinned as bool,
  );
}

extension NoteCopyWithExtension on Note {
  NoteCopyWith get copyWith => _NoteCopyWith(this);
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

/// Box value codec of [Note] (generated).
final class _$NoteCodec extends $DxCodec<Note> {
  const _$NoteCodec();

  @override
  void encode(Note value, BytesWriter w) {
    final rw = RecordWriter(w);
    $Note.encode(value, rw);
    rw.end();
  }

  @override
  Note decode(BytesReader r) => $Note.decode(RecordReader(r));

  @override
  bool get immutable => true;
}
