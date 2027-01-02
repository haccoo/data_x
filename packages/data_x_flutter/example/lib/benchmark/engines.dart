import 'dart:io';
import 'dart:typed_data';

import 'package:hive_ce/hive_ce.dart' as hive;

import 'bench_user.dart';
import 'engine.dart';
import 'objectbox/objectbox.g.dart' as obx;
import 'objectbox/ob_user.dart';

/// The same 32-byte key for every engine that encrypts.
final Uint8List _key = Uint8List(32)..fillRange(0, 32, 7);

const _dataXNotes =
    'durability normal (default: WAL synced at checkpoints, never corrupts); '
    'encryption AES-256-GCM per page with a raw key; compact() runs on a helper isolate';

/// data_x tables: generated codec, unique email + age index.
final class DataXTableEngine implements BenchEngine {
  late BenchDatabase _db;

  @override
  String get name => 'data_x Table';

  @override
  bool get hasIndexes => true;

  @override
  bool get canEncrypt => true;

  @override
  bool get canCompact => true;

  @override
  String get notes => _dataXNotes;

  @override
  Future<void> open(String directory, {bool encrypted = false}) async {
    _db = BenchDatabase(directory, 'datax_table', encryption: encrypted ? .key(() => .raw(_key)) : null)..openSync();
  }

  @override
  Future<void> putAll(List<BenchUser> users) => _db.users.putAll(users);

  @override
  Future<void> put(BenchUser user) => _db.users.put(user);

  @override
  BenchUser? get(int id) => _db.users.query().getByIdSync(id);

  @override
  int readAll() => _db.users.query().getSync().length;

  @override
  BenchUser? findByEmail(String email) => _db.users.query().emailEqualTo(email).getFirstSync();

  @override
  int countAgeBetween(int lower, int upper) => _db.users.query().ageBetween(lower, upper).countSync();

  @override
  Future<void> deleteAll(List<int> ids) => _db.users.deleteAll(ids);

  @override
  Future<void> compact() => _db.maintenance.compact();

  @override
  Future<void> putBlobs(Map<int, Uint8List> blobs) =>
      _db.blobs.putAll([for (final MapEntry(:key, :value) in blobs.entries) BenchBlob(value, id: key)]);

  @override
  int readBlobs() => _db.blobs.query().getSync().fold(0, (n, b) => n + b.data.length);

  @override
  Future<void> close() => _db.close();
}

/// data_x key-value boxes with the generated codec (no indexes).
final class DataXBoxEngine implements BenchEngine {
  late BenchDatabase _db;

  @override
  String get name => 'data_x Box';

  @override
  bool get hasIndexes => false;

  @override
  bool get canEncrypt => true;

  @override
  bool get canCompact => true;

  @override
  String get notes => _dataXNotes;

  @override
  Future<void> open(String directory, {bool encrypted = false}) async {
    _db = BenchDatabase(directory, 'datax_box', encryption: encrypted ? .key(() => .raw(_key)) : null)..openSync();
  }

  @override
  Future<void> putAll(List<BenchUser> users) => _db.userBox.putAll({for (final u in users) u.id: u});

  @override
  Future<void> put(BenchUser user) => _db.userBox.put(user.id, user);

  @override
  BenchUser? get(int id) => _db.userBox.getSync(id);

  @override
  int readAll() => _db.userBox.valuesSync().length;

  @override
  BenchUser? findByEmail(String email) => throw UnsupportedError('no indexes');

  @override
  int countAgeBetween(int lower, int upper) => throw UnsupportedError('no indexes');

  @override
  Future<void> deleteAll(List<int> ids) => _db.userBox.deleteAll(ids);

  @override
  Future<void> compact() => _db.maintenance.compact();

  @override
  Future<void> putBlobs(Map<int, Uint8List> blobs) => _db.blobBox.putAll(blobs);

  @override
  int readBlobs() => _db.blobBox.valuesSync().fold(0, (n, b) => n + b.length);

  @override
  Future<void> close() => _db.close();
}

/// Hive CE boxes with a hand-written adapter. Hive has no indexes and does not
/// fsync each write. Its automatic compaction is turned off so the explicit
/// `compact()` is what gets measured.
final class HiveEngine implements BenchEngine {
  late hive.Box<BenchUser> _users;
  late hive.Box<Uint8List> _blobs;

  @override
  String get name => 'Hive CE';

  @override
  bool get hasIndexes => false;

  @override
  bool get canEncrypt => true;

  @override
  bool get canCompact => true;

  @override
  String get notes =>
      'defaults (appends to its file, no fsync per write) except automatic compaction off; '
      'encryption HiveAesCipher (AES-256-CBC per entry, keys stay plain)';

  static bool _never(int entries, int deleted) => false;

  @override
  Future<void> open(String directory, {bool encrypted = false}) async {
    hive.Hive.init(directory);
    if (!hive.Hive.isAdapterRegistered(_BenchUserAdapter.id)) hive.Hive.registerAdapter(_BenchUserAdapter());
    final cipher = encrypted ? hive.HiveAesCipher(_key) : null;
    _users = await hive.Hive.openBox<BenchUser>('users', encryptionCipher: cipher, compactionStrategy: _never);
    _blobs = await hive.Hive.openBox<Uint8List>('blobs', encryptionCipher: cipher, compactionStrategy: _never);
  }

  @override
  Future<void> putAll(List<BenchUser> users) => _users.putAll({for (final u in users) u.id: u});

  @override
  Future<void> put(BenchUser user) => _users.put(user.id, user);

  @override
  BenchUser? get(int id) => _users.get(id);

  @override
  int readAll() => _users.values.toList().length;

  @override
  BenchUser? findByEmail(String email) => throw UnsupportedError('no indexes');

  @override
  int countAgeBetween(int lower, int upper) => throw UnsupportedError('no indexes');

  @override
  Future<void> deleteAll(List<int> ids) => _users.deleteAll(ids);

  @override
  Future<void> compact() async {
    await _users.compact();
    await _blobs.compact();
  }

  @override
  Future<void> putBlobs(Map<int, Uint8List> blobs) => _blobs.putAll(blobs);

  @override
  int readBlobs() => _blobs.values.fold(0, (n, b) => n + b.length);

  @override
  Future<void> close() => hive.Hive.close();
}

/// ObjectBox: unique email and age index; one transaction per put (its
/// synchronous API, the one apps use most). Its open-source edition has no
/// encryption and no compaction.
final class ObjectBoxEngine implements BenchEngine {
  late obx.Store _store;
  late obx.Box<ObUser> _users;
  late obx.Box<ObBlob> _blobs;
  late obx.Query<ObUser> _byEmail;
  late obx.Query<ObUser> _byAge;

  @override
  String get name => 'ObjectBox';

  @override
  bool get hasIndexes => true;

  @override
  bool get canEncrypt => false;

  @override
  bool get canCompact => false;

  @override
  String get notes => 'defaults (one transaction per put)';

  @override
  Future<void> open(String directory, {bool encrypted = false}) async {
    if (encrypted) throw UnsupportedError('no encryption');
    _store = obx.openStore(
      directory: '$directory/objectbox',
      // Sandboxed macOS apps: the group from macos/Runner/*.entitlements.
      macosApplicationGroup: Platform.isMacOS ? 'dxbench.obx' : null,
    );
    _users = _store.box<ObUser>();
    _blobs = _store.box<ObBlob>();
    _byEmail = _users.query(obx.ObUser_.email.equals('')).build();
    _byAge = _users.query(obx.ObUser_.age.between(0, 0)).build();
  }

  static ObUser _ob(BenchUser u) => ObUser(id: u.id, name: u.name, email: u.email, age: u.age, tags: u.tags);

  static BenchUser _bench(ObUser u) => BenchUser(u.name, id: u.id, email: u.email, age: u.age, tags: u.tags);

  @override
  Future<void> putAll(List<BenchUser> users) async => _users.putMany([for (final u in users) _ob(u)]);

  @override
  Future<void> put(BenchUser user) async => _users.put(_ob(user));

  @override
  BenchUser? get(int id) => switch (_users.get(id)) {
    final u? => _bench(u),
    null => null,
  };

  @override
  int readAll() => _users.getAll().length; // its own objects, like the others

  @override
  BenchUser? findByEmail(String email) {
    _byEmail.param(obx.ObUser_.email).value = email;
    return switch (_byEmail.findFirst()) {
      final u? => _bench(u),
      null => null,
    };
  }

  @override
  int countAgeBetween(int lower, int upper) {
    _byAge.param(obx.ObUser_.age).twoValues(lower, upper);
    return _byAge.count();
  }

  @override
  Future<void> deleteAll(List<int> ids) async => _users.removeMany(ids);

  @override
  Future<void> compact() => throw UnsupportedError('no compaction');

  @override
  Future<void> putBlobs(Map<int, Uint8List> blobs) async =>
      _blobs.putMany([for (final MapEntry(:key, :value) in blobs.entries) ObBlob(id: key, data: value)]);

  @override
  int readBlobs() => _blobs.getAll().fold(0, (n, b) => n + b.data.length);

  @override
  Future<void> close() async {
    _byEmail.close();
    _byAge.close();
    _store.close();
  }
}

final class _BenchUserAdapter extends hive.TypeAdapter<BenchUser> {
  static const id = 1;

  @override
  int get typeId => id;

  @override
  BenchUser read(hive.BinaryReader reader) => BenchUser(
    reader.readString(),
    id: reader.readInt(),
    email: reader.readString(),
    age: reader.readInt(),
    tags: reader.readStringList(),
  );

  @override
  void write(hive.BinaryWriter writer, BenchUser obj) => writer
    ..writeString(obj.name)
    ..writeInt(obj.id)
    ..writeString(obj.email)
    ..writeInt(obj.age)
    ..writeStringList(obj.tags);
}
