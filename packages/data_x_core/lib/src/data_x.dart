import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'codec/bytes.dart';
import 'codec/codec.dart';
import 'codec/keys.dart';
import 'codec/value.dart';
import 'errors.dart';
import 'native/native.dart';
import 'native/ops.dart';
import 'schema.dart';

part 'box.dart';
part 'cache.dart';
part 'field_check.dart';
part 'single_box.dart';
part 'table.dart';

/// Keys that changed in one collection after a commit; `keys == null` means the
/// whole collection may have changed (clear, migration).
final class DataXChange(final String collection, final Set<Object>? keys);

/// Called when the stored schema version is older than the requested one.
typedef Migration = FutureOr<void> Function(DataX db, int fromVersion, int toVersion);

/// What a write changed: keys per collection (null = everything), for change
/// notifications and the object cache.
final class _ChangeSet {
  final Map<String, Set<Object>?> _byCollection = {};

  /// The collection [add] used last and its key set (null: all changed), so
  /// bulk writes skip the map lookups.
  String? _lastCollection;
  Set<Object>? _lastKeys;

  /// Auto-id put ops (collection, op index) whose ids come with the results.
  List<(String, int)>? _autoOps;

  bool get isEmpty => _byCollection.isEmpty && _autoOps == null;

  /// Op [op] of the batch stores a record under an id the engine assigns.
  void autoId(String collection, int op) => (_autoOps ??= []).add((collection, op));

  /// Reads the assigned ids from the batch [results] (call once per batch).
  void resolve(Uint8List results) {
    final ops = _autoOps;
    if (ops == null) return;
    _autoOps = null;
    for (final (collection, op) in ops) {
      add(collection, opResult(results, op));
    }
  }

  /// [resolve] for a batch whose results are lost.
  void resolveUnknown() {
    final ops = _autoOps;
    _autoOps = null;
    for (final (collection, _) in ops ?? const <(String, int)>[]) {
      all(collection);
    }
  }

  void _invalidate(_ObjectCache cache) {
    for (final MapEntry(:key, :value) in _byCollection.entries) {
      if (value == null) {
        cache.dropCollection(key);
      } else {
        cache.dropKeys(key, value);
      }
    }
  }

  void add(String collection, Object key) {
    if (!identical(collection, _lastCollection)) {
      _lastCollection = collection;
      _lastKeys = _byCollection.containsKey(collection)
          ? _byCollection[collection]
          : (_byCollection[collection] = <Object>{});
    }
    _lastKeys?.add(key);
  }

  void addAll(String collection, Iterable<Object> keys) {
    for (final k in keys) {
      add(collection, k);
    }
  }

  /// Marks the whole collection as changed.
  void all(String collection) {
    _byCollection[collection] = null;
    if (collection == _lastCollection) _lastKeys = null;
  }

  /// Adds the changes of a batch whose results were [resolve]d.
  void merge(_ChangeSet other) {
    assert(other._autoOps == null, 'resolve() the batch first');
    for (final MapEntry(:key, :value) in other._byCollection.entries) {
      if (value == null) {
        all(key);
      } else {
        addAll(key, value);
      }
    }
  }

  Iterable<DataXChange> get changes => _byCollection.entries.map((e) => DataXChange(e.key, e.value));
}

final class _WriteScope(final NativeTxn txn) {
  final _ChangeSet changes = _ChangeSet();
  bool done = false;

  /// Fsync the commit even with `normal` durability.
  bool full = false;
}

typedef _OpenOptions = ({bool create, Durability durability, EncryptionKey? key, int cachePages, int checkpointFrames});

/// WAL recoveries nobody was told about yet, by path. Kept here because the open
/// that did it may fail afterwards (say, in `onUpgrade`) and be tried again.
final _walRecoveries = <String, WalRecovery>{};

/// What opening the database at [path] did about a damaged WAL; only once.
WalRecovery? takeWalRecovery(String path) => _walRecoveries.remove(path);

/// The box data_x keeps the version and the list of indexes in.
const metaBox = '__dx_meta';
const _versionKey = 'version';

/// A data_x database: Tables (typed entities with indexes and queries) and Boxes
/// (key-value) on one storage engine.
///
/// Open each database file once per isolate and share the instance.
final class DataX._(final NativeDatabase _native, final String path, final Durability durability) {
  final StreamController<DataXChange> _changes = StreamController.broadcast();
  final Map<String, EntityTable<Object?>> _tables = {};
  final Map<String, Box<Object, Object?>> _boxes = {};
  final Object _zoneKey = Object();
  NativeTxn? _cachedRead;

  /// Whether [_cachedRead]'s snapshot is the state the object cache holds.
  bool _cacheUsable = false;
  final _ObjectCache _objects = _ObjectCache();
  _WriteScope? _active;
  Future<void> _writeQueue = Future.value();
  final Set<Future<void>> _backups = {};

  /// Whether this open raised the stored version (see [_checkFields]).
  bool _upgrading = false;

  /// Until `onUpgrade` is done: reconciles the tables whose new unique indexes
  /// were created without uniqueness. Null outside an upgrade.
  List<void Function()>? _deferredUnique;

  /// Opens (or creates) the database at [path].
  ///
  /// [schemas] are reconciled on open (collections and indexes created, changed
  /// indexes rebuilt); tables not listed are reconciled on first use. When the
  /// stored [version] is lower, reconciling, [onUpgrade] and storing the new
  /// version are one write transaction: when it fails, nothing is kept and the
  /// next open runs it again. New unique indexes accept duplicates until
  /// [onUpgrade] is done, so it can remove them. It cannot call [checkpoint]
  /// or [compact].
  static Future<DataX> open(
    String path, {
    List<EntitySchema<Object?>> schemas = const [],
    int version = 1,
    Migration? onUpgrade,
    Durability durability = .normal,
    EncryptionKey? key,
    bool create = true,
    int cachePages = 0,
    int checkpointFrames = 0,
  }) async {
    final options = (
      create: create,
      durability: durability,
      key: key,
      cachePages: cachePages,
      checkpointFrames: checkpointFrames,
    );
    // Argon2id takes tens of milliseconds: derive the key off this isolate.
    final address = key != null && key.isPassphrase ? await _openOnIsolate(path, options) : _openAddress(path, options);
    final db = DataX._(NativeDatabase.fromAddress(address), path, durability).._noteWalRecovery();
    try {
      if (db._needsUpgrade(version)) {
        await db.write(() async {
          final from = db._beginUpgrade(version, schemas);
          if (from != null) await onUpgrade?.call(db, from, version);
          db._endUpgrade(version);
        });
      } else {
        db._openTables(schemas);
        db._storeVersion(version);
      }
    } catch (_) {
      await db.close();
      rethrow;
    }
    return db;
  }

  // Static: the closure sent to the isolate must not capture [open]'s other
  // arguments ([onUpgrade] holds the whole context, which cannot be sent).
  static Future<int> _openOnIsolate(String path, _OpenOptions options) =>
      Isolate.run(() => _openAddress(path, options));

  static int _openAddress(String path, _OpenOptions o) => NativeDatabase.openAddress(
    path,
    create: o.create,
    durability: o.durability,
    key: o.key,
    cachePages: o.cachePages,
    checkpointFrames: o.checkpointFrames,
  );

  /// Synchronous [open]; [onUpgrade] must complete synchronously.
  static DataX openSync(
    String path, {
    List<EntitySchema<Object?>> schemas = const [],
    int version = 1,
    void Function(DataX db, int fromVersion, int toVersion)? onUpgrade,
    Durability durability = .normal,
    EncryptionKey? key,
    bool create = true,
    int cachePages = 0,
    int checkpointFrames = 0,
  }) {
    final native = NativeDatabase.open(
      path,
      create: create,
      durability: durability,
      key: key,
      cachePages: cachePages,
      checkpointFrames: checkpointFrames,
    );
    final db = DataX._(native, path, durability).._noteWalRecovery();
    try {
      if (db._needsUpgrade(version)) {
        db.writeSync(() {
          final from = db._beginUpgrade(version, schemas);
          if (from != null) onUpgrade?.call(db, from, version);
          db._endUpgrade(version);
        });
      } else {
        db._openTables(schemas);
        db._storeVersion(version);
      }
    } catch (_) {
      db._closeNow();
      rethrow;
    }
    return db;
  }

  void _noteWalRecovery() {
    if (_native.takeWalRecovery() case final recovery?) _walRecoveries[path] = recovery;
  }

  /// Whether the stored version is older than [version] (false for a new database).
  bool _needsUpgrade(int version) {
    if (version < 1) throw ArgumentError.value(version, 'version', 'must be >= 1');
    final stored = _storedVersion(version);
    return stored != null && stored < version;
  }

  void _openTables(List<EntitySchema<Object?>> schemas) {
    for (final s in schemas) {
      s.withType(<X>(schema) => table<X>(schema));
    }
  }

  /// First step of the upgrade's transaction: opens the tables, with new unique
  /// indexes still accepting duplicates. Returns the version to upgrade from,
  /// or null when another isolate that opened the file at the same time has
  /// upgraded it already (so the version is read again here).
  int? _beginUpgrade(int version, List<EntitySchema<Object?>> schemas) {
    final stored = _storedVersion(version);
    final from = stored == version ? null : stored;
    if (from != null) {
      _upgrading = true;
      _deferredUnique = [];
    }
    _openTables(schemas);
    return from;
  }

  /// Last step: makes the deferred indexes unique (throws when duplicates are
  /// left, which rolls the whole upgrade back) and stores the version.
  void _endUpgrade(int version) {
    final deferred = _deferredUnique;
    _deferredUnique = null;
    deferred?.forEach((reconcile) => reconcile());
    _storeVersion(version);
  }

  /// The stored version (null for a new database); throws when it is newer than [version].
  int? _storedVersion(int version) {
    final stored = box<String, Object?>(metaBox).getSync(_versionKey) as int?;
    if (stored != null && stored > version) {
      throw UnsupportedVersionException(
        -4,
        'database version $stored is newer than $version (downgrades are not supported)',
      );
    }
    return stored;
  }

  void _storeVersion(int version) {
    final meta = box<String, Object?>(metaBox);
    if (meta.getSync(_versionKey) != version) meta.putSync(_versionKey, version);
  }

  /// Schema version stored in the database.
  int get version => box<String, Object?>(metaBox).getSync(_versionKey) as int? ?? 0;

  bool get isClosed => _native.isClosed;

  /// Commits of this instance, after they are durable.
  Stream<DataXChange> get changes => _changes.stream;

  /// The box [name] with `int` or `String` keys. Values use [codec], by default
  /// [DynamicCodec] (primitives, lists, maps).
  Box<K, V> box<K extends Object, V>(String name, {DataXCodec<V>? codec}) {
    if (K != int && K != String) throw ArgumentError('data_x: box keys must be int or String, not $K');
    final existing = _boxes[name];
    if (existing != null) {
      if (existing is! Box<K, V>) throw StateError('data_x: box "$name" is already open as ${existing.runtimeType}');
      return existing;
    }
    if (_readTxn((t) => t.info(name)) == null) {
      _writeBatchSync(OpBatch()..openCollection(name, .box), _ChangeSet());
    }
    final b = Box<K, V>._(this, name, codec ?? DynamicCodec<V>());
    _boxes[name] = b;
    return b;
  }

  /// The box [name] that holds one value without a key. Values use [codec] as
  /// in [box].
  SingleBox<V> singleBox<V extends Object>(String name, {DataXCodec<V>? codec}) =>
      SingleBox<V>._(box<String, V>(name, codec: codec));

  /// The table of [schema]; reconciles its collection and indexes on first use.
  EntityTable<T> table<T>(EntitySchema<T> schema) {
    final existing = _tables[schema.name];
    if (existing != null) {
      if (existing is! EntityTable<T>) {
        throw StateError('data_x: "${schema.name}" is already open as ${existing.runtimeType}');
      }
      return existing;
    }
    final t = EntityTable<T>._(this, schema, _reconcile(schema));
    assert(_checkFields(schema));
    _tables[schema.name] = t;
    return t;
  }

  // ------------------------------------------------------------------------------
  // Transactions
  // ------------------------------------------------------------------------------

  _WriteScope? get _scope {
    final s = Zone.current[_zoneKey];
    return s is _WriteScope && !s.done ? s : null;
  }

  /// Whether the caller runs inside a write transaction of this database.
  bool get inWriteTransaction => _scope != null;

  /// Runs [fn] with a read snapshot: the write transaction of the current zone,
  /// or a snapshot shared by all reads of the current event-loop turn.
  R _readTxn<R>(R Function(NativeTxn t) fn) {
    final scope = _scope;
    if (scope != null) return fn(scope.txn);
    final t = _cachedRead ??= _beginCachedRead();
    return fn(t);
  }

  /// The cached values of [collection] when reads outside a write transaction
  /// may use them right now, else null. Values are cached only when
  /// [immutable] (shareable between callers). Reads that use the returned
  /// entries must run in the same synchronous stretch (same read snapshot).
  _Entries? _cacheFor(String collection, {required bool immutable}) {
    if (!immutable || _scope != null) return null;
    _cachedRead ??= _beginCachedRead();
    return _cacheUsable ? _objects.entries(collection) : null;
  }

  NativeTxn _beginCachedRead() {
    final t = _native.begin(write: false);
    _cacheUsable = _objects.validate(t.txnId);
    scheduleMicrotask(() {
      if (identical(_cachedRead, t)) _cachedRead = null;
      t.abort();
    });
    return t;
  }

  void _dropCachedRead() {
    final t = _cachedRead;
    _cachedRead = null;
    t?.abort();
  }

  /// Applies [batch] now: inside the current write transaction, or as its own
  /// committed transaction. Returns one u64 per op.
  Uint8List _writeBatchSync(OpBatch batch, _ChangeSet changes) {
    final scope = _scope;
    if (scope != null) {
      final r = scope.txn.write(batch.bytes);
      scope.changes.merge(changes..resolve(r));
      return r;
    }
    _guardNoActiveWrite();
    _dropCachedRead();
    final txn = _native.begin(write: true);
    try {
      final base = txn.txnId;
      final r = txn.write(batch.bytes);
      changes.resolve(r);
      _committed(base, txn.commit(), changes);
      return r;
    } catch (_) {
      txn.abort();
      rethrow;
    }
  }

  /// Largest batch [_writeBatch] may commit on the calling thread (about a
  /// hundred small records: well under a millisecond).
  static const _inlineBytes = 16 * 1024;

  /// Bookkeeping after a commit of this instance: object cache, read
  /// snapshot, notifications.
  void _committed(int baseTxn, int txn, _ChangeSet changes) {
    _objects.committed(baseTxn, txn, changes);
    _dropCachedRead();
    _emit(changes);
  }

  /// Applies [batch] as its own transaction, or inside the current write
  /// transaction.
  ///
  /// With `normal` durability a small batch commits right here when that cannot
  /// block this thread (no fsync, no async batch in flight, writer slot free:
  /// about the cost of a sync read). Anything else runs on the engine's writer
  /// thread (group commit), so the caller's thread never waits for disk or for
  /// another writer.
  Future<Uint8List> _writeBatch(OpBatch batch, _ChangeSet changes) {
    final scope = _scope;
    if (scope != null) {
      final r = scope.txn.write(batch.bytes);
      scope.changes.merge(changes..resolve(r));
      return Future.value(r);
    }
    if (durability == .normal &&
        _active == null &&
        _native.pendingWrites == 0 &&
        batch.isLight &&
        batch.bytes.length <= _inlineBytes) {
      try {
        final r = _native.writeNow(batch.bytes);
        if (r != null) {
          _committed(r.baseTxn, r.txn, changes..resolve(r.results));
          return Future.value(r.results);
        }
      } catch (e, s) {
        return Future.error(e, s);
      }
    }
    return _native.writeAsync(batch.bytes).then((r) {
      final unsynced = r.unsynced;
      if (unsynced != null) {
        // The data is there for every reader, so watchers hear about it; which
        // ids were assigned is not known.
        _committed(r.baseTxn, r.txn, changes..resolveUnknown());
        throw unsynced;
      }
      _committed(r.baseTxn, r.txn, changes..resolve(r.results));
      return r.results;
    });
  }

  void _guardNoActiveWrite() {
    if (_active != null) {
      throw StateError(
        'data_x: a write transaction of this database is running; '
        'run this inside it or await it first (a blocking write here would deadlock)',
      );
    }
  }

  /// Runs [fn] in one write transaction: all Box and Table operations of this
  /// database inside it (sync or async variants) see each other and commit
  /// together; an exception rolls everything back. The fsync runs off this thread.
  ///
  /// With [durability] `.full` the result arrives once this transaction, and
  /// every one before it, is on disk: for the few writes a power loss must not
  /// undo in a database with `.normal` durability. It can only make a write
  /// safer: `.normal` changes nothing in a `.full` database, and inside a
  /// running transaction `.full` applies to that one when it commits.
  Future<R> write<R>(FutureOr<R> Function() fn, {Durability? durability}) {
    final full = durability == .full;
    if (_scope case final outer?) {
      outer.full |= full;
      return Future.sync(fn);
    }
    final previous = _writeQueue;
    final done = Completer<void>();
    _writeQueue = done.future;
    return previous.then((_) => _runWrite(fn, full)).whenComplete(done.complete);
  }

  Future<R> _runWrite<R>(FutureOr<R> Function() fn, bool full) async {
    _dropCachedRead();
    final scope = _WriteScope(_native.begin(write: true))..full = full;
    _active = scope;
    final R r;
    final int base, txn;
    try {
      base = scope.txn.txnId;
      r = await runZoned(() => Future.sync(fn), zoneValues: {_zoneKey: scope});
      scope.done = true;
      txn = scope.txn.commit(sync: false);
    } catch (_) {
      scope.done = true;
      scope.txn.abort();
      rethrow;
    } finally {
      _active = null;
    }
    _dropCachedRead();
    // A group-committed fsync.
    try {
      if (durability == .full || scope.full) await _native.writeAsync(Uint8List(0), sync: true);
    } finally {
      // Committed even when the fsync failed.
      _committed(base, txn, scope.changes);
    }
    return r;
  }

  /// Synchronous [write]; [fn] must not be async. A `.full` fsync blocks this
  /// thread.
  R writeSync<R>(R Function() fn, {Durability? durability}) {
    final full = durability == .full;
    if (_scope case final outer?) {
      outer.full |= full;
      return fn();
    }
    _guardNoActiveWrite();
    _dropCachedRead();
    final scope = _WriteScope(_native.begin(write: true))..full = full;
    final R r;
    final int base, txn;
    try {
      base = scope.txn.txnId;
      r = runZoned(fn, zoneValues: {_zoneKey: scope});
      if (r is Future) throw StateError('data_x: writeSync callbacks must be synchronous; use write()');
      scope.done = true;
      txn = scope.txn.commit(sync: scope.full ? true : null);
    } catch (_) {
      scope.done = true;
      scope.txn.abort();
      rethrow;
    }
    _committed(base, txn, scope.changes);
    return r;
  }

  /// Emits [read] (now, when [fireImmediately]) and after every commit matching [test].
  Stream<R> _watch<R>(bool Function(DataXChange c) test, R Function() read, {required bool fireImmediately}) {
    StreamSubscription<DataXChange>? sub;
    late final StreamController<R> out;
    void emit() {
      try {
        out.add(read());
      } catch (e, s) {
        out.addError(e, s);
      }
    }

    out = StreamController<R>(
      onListen: () {
        if (fireImmediately) emit();
        sub = changes.where(test).listen((_) => emit(), onError: out.addError, onDone: out.close);
      },
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  void _emit(_ChangeSet changes) {
    if (_changes.isClosed) return;
    for (final c in changes.changes) {
      _changes.add(c);
    }
  }

  // ------------------------------------------------------------------------------
  // Schema reconciliation
  // ------------------------------------------------------------------------------

  /// Creates the collection, creates/drops/rebuilds indexes to match [schema];
  /// returns index name → engine index id. During an upgrade new unique indexes
  /// are created non-unique (same id) and registered so; reconciling again
  /// after `onUpgrade` finds the difference and rebuilds them as unique.
  Map<String, int> _reconcile<T>(EntitySchema<T> schema) {
    final regKey = 'idx:${schema.name}';
    final meta = box<String, Object?>(metaBox);
    final stored = <String, ({int id, String fingerprint, bool unique})>{
      for (final e in (meta.getSync(regKey) as List<Object?>? ?? const []).cast<List<Object?>>())
        e[0] as String: (id: e[1] as int, fingerprint: e[2] as String, unique: e[3] as bool),
    };
    final info = _readTxn((t) => t.info(schema.name));
    final ids = <String, int>{};
    final batch = OpBatch();
    final rebuild = <String>{};
    final used = {for (final s in stored.values) s.id};
    final deferUnique = _deferredUnique != null;
    final deferred = <String>{};

    if (info == null) batch.openCollection(schema.name, .table);
    for (final MapEntry(key: name, value: s) in stored.entries) {
      if (!schema.indexes.any((i) => i.name == name)) {
        batch.dropIndex(schema.name, s.id);
        used.remove(s.id);
      }
    }
    for (final def in schema.indexes) {
      final s = stored[def.name];
      final intact = s != null && s.fingerprint == def.fingerprint && info?.indexes[s.id] == s.unique;
      if (intact && s.unique == def.unique) {
        ids[def.name] = s.id;
        continue;
      }
      if (deferUnique && def.unique) {
        deferred.add(def.name);
        if (intact) {
          ids[def.name] = s.id; // an index that becomes unique serves as it is until then
          continue;
        }
      }
      final int id;
      if (s != null) {
        batch.dropIndex(schema.name, s.id);
        id = s.id;
      } else {
        id = _freeIndexId(used);
        used.add(id);
      }
      batch.createIndex(schema.name, id, unique: def.unique && !deferred.contains(def.name));
      ids[def.name] = id;
      rebuild.add(def.name);
    }
    if (deferred.isNotEmpty) _deferredUnique!.add(() => _reconcile(schema));
    if (batch.isEmpty) return ids;

    final registry = [
      for (final def in schema.indexes)
        [def.name, ids[def.name], def.fingerprint, def.unique && !deferred.contains(def.name)],
    ];
    writeSync(() {
      final changes = _ChangeSet();
      _writeBatchSync(batch, changes);
      if (rebuild.isNotEmpty && (info?.count ?? 0) > 0) _rebuildIndexes(schema, ids);
      meta.putSync(regKey, registry);
    });
    return ids;
  }

  static int _freeIndexId(Set<int> used) {
    for (var i = 1; i < 256; i++) {
      if (!used.contains(i)) return i;
    }
    throw StateError('data_x: more than 255 indexes in one collection');
  }

  /// Re-puts every record with fresh index keys (inside a write transaction).
  void _rebuildIndexes<T>(EntitySchema<T> schema, Map<String, int> ids) {
    Bound lower = Bound.unbounded;
    while (true) {
      final page = _readTxn((t) => t.scan(schema.name, lower: lower, limit: 512));
      if (page.isEmpty) return;
      final batch = OpBatch();
      for (final (key, value) in page) {
        final entity = schema.decode(schema.idKind.decode(key), RecordReader.of(value));
        batch.put(schema.name, key, (w) => _encodeRecord(schema, entity, w), _indexKeysOf(schema, ids, entity));
      }
      _writeBatchSync(batch, _ChangeSet()..all(schema.name));
      lower = Bound(page.last.$1, inclusive: false);
    }
  }

  // ------------------------------------------------------------------------------
  // Maintenance
  // ------------------------------------------------------------------------------

  DataXStats stats() => _native.stats();

  /// Copies the WAL into the main file and empties the WAL file (the copying also
  /// runs automatically, but keeps the size of the WAL file for the next commits).
  /// Readers in other isolates may still need the WAL, and a write may be running:
  /// with [wait] this waits for them, else it returns false and the engine does it
  /// once they are done. A [write] that is still open in this isolate cannot be
  /// waited for, so that throws a [StateError] unless [wait] is false.
  bool checkpoint({bool wait = true}) {
    if (_scope != null || (wait && _active != null)) {
      throw StateError('data_x: checkpoint inside a write transaction');
    }
    _dropCachedRead();
    return _native.checkpoint(wait: wait);
  }

  /// Shrinks the file to the pages in use (deleted data leaves free pages that
  /// are reused but never returned to the file system). Waits for this
  /// database's pending writes and queues later ones behind it; at the end it
  /// waits until readers of other isolates finish their current snapshot. The
  /// work runs on a helper isolate.
  Future<CompactionReport> compact() {
    _noTransaction('compact');
    final previous = _writeQueue;
    final done = Completer<void>();
    _writeQueue = done.future;
    return previous
        .then((_) async {
          await _native.drain();
          _dropCachedRead();
          return _compactOnIsolate(_native.address);
        })
        .whenComplete(done.complete);
  }

  // Static: the closure sent to the isolate must not capture this DataX.
  static Future<CompactionReport> _compactOnIsolate(int address) =>
      Isolate.run(() => NativeDatabase.compactAt(address));

  /// [compact] on the calling thread (blocks it until done).
  CompactionReport compactSync() {
    _noTransaction('compact');
    _dropCachedRead();
    return _native.compact();
  }

  /// Writes a copy of the database to the file [path], replacing one there: the
  /// state at this moment, with every write called before. Reads and writes go on
  /// meanwhile; the work runs on a helper isolate.
  ///
  /// The backup is an ordinary data_x database, encrypted with the same key.
  /// Every page is checked on the way, so a damaged database throws a
  /// [CorruptionException] and an existing backup stays as it was.
  Future<void> backupTo(String path) async {
    if (_scope != null) throw StateError('data_x: backupTo inside a write transaction');
    final backup = _writeQueue.then((_) => _backupOnIsolate(_native.cloneAddress(), path));
    _backups.add(backup);
    try {
      await backup;
    } finally {
      _backups.remove(backup);
    }
  }

  static Future<void> _backupOnIsolate(int address, String path) =>
      Isolate.run(() => NativeDatabase.backupAndClose(address, path));

  void _noTransaction(String what) {
    if (_scope != null || _active != null) throw StateError('data_x: $what inside a write transaction');
  }

  /// Verifies every page (expensive).
  IntegrityReport checkIntegrity() => _native.checkIntegrity();

  /// Drops cached pages (call on OS memory warnings).
  void releaseMemory() {
    _objects.clear();
    _native.releaseMemory();
  }

  /// Waits for pending writes and backups, then closes.
  Future<void> close() async {
    if (_native.isClosed) return;
    await _writeQueue;
    await Future.wait([for (final b in _backups) b.then((_) {}, onError: (_) {})]);
    _dropCachedRead();
    _objects.clear();
    await _native.close();
    await _changes.close();
  }

  void _closeNow() {
    _dropCachedRead();
    _native.closeSync();
    _changes.close();
  }
}

/// Checks every page of the closed database [path], and that [version] can open
/// it; throws otherwise.
void verifyDatabaseFile(String path, EncryptionKey? key, int version) {
  final db = DataX._(NativeDatabase.open(path, create: false, key: key), path, .normal);
  try {
    if (db._native.takeWalRecovery() case WalRecovery(lostCommits: > 0)) {
      throw CorruptionException(-2, 'the WAL next to the backup is damaged');
    }
    db.checkIntegrity();
    db._storedVersion(version);
  } finally {
    db._closeNow();
  }
}

/// Writes the stored record of [entity].
void _encodeRecord<T>(EntitySchema<T> schema, T entity, BytesWriter w) {
  final rw = RecordWriter(w);
  schema.encode(entity, rw);
  rw.end();
}

/// (index id, key) pairs of [entity] for every index of [schema].
List<(int, Uint8List)> _indexKeysOf<T>(EntitySchema<T> schema, Map<String, int> ids, T entity) {
  if (schema.indexes.isEmpty) return const [];
  final out = <(int, Uint8List)>[];
  for (final def in schema.indexes) {
    final id = ids[def.name]!;
    for (final k in def.keys(entity)) {
      out.add((id, k));
    }
  }
  return out;
}
