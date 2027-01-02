import 'dart:async';
import 'dart:io';

import 'codec/codec.dart';
import 'data_x.dart';
import 'errors.dart';
import 'native/native.dart';
import 'repair.dart';
import 'schema.dart';

/// Where the encryption key of a [DataXContext] comes from. Leave
/// `encryption` out (null) for a plain database.
///
/// ```dart
/// this : super(name: 'vault', encryption: .managed);                // data_x_flutter keeps the key
/// this : super(name: 'vault', encryption: .key(() => readMyKey()));  // your key, asked on every open
/// ```
sealed class const Encryption() {
  /// A random 256-bit key created on first open and kept in the platform's
  /// secure storage (Keychain, Android Keystore, libsecret, DPAPI) under
  /// `data_x/<name>`. Needs `data_x_flutter`: pure Dart has nowhere to keep
  /// the key, so opening fails there.
  static const Encryption managed = ManagedEncryption();

  /// Your own key, returned by [key] on every open (a raw 32-byte key or a
  /// passphrase). The same key is needed every time; a wrong one is rejected.
  static Encryption key(FutureOr<EncryptionKey> Function() key) => KeyEncryption(key);
}

/// See [Encryption.managed].
final class const ManagedEncryption() extends Encryption;

/// See [Encryption.key].
final class const KeyEncryption(final FutureOr<EncryptionKey> Function() key) extends Encryption;

/// A database defined as a class: tables and boxes are getters, indexes are
/// declared in [configure], and `data_x_generator` writes everything else
/// (codecs, schemas, queries, `copyWith`) into one `<file>.x.dart` part.
///
/// ```dart
/// part 'database.x.dart';
///
/// class Database([final String? path]) extends DataXContext {
///   this : super(name: 'app', version: 1, directory: path);
///
///   EntityTable<Car> get cars => table<Car>();
///   EntityTable<Passenger> get passengers => table<Passenger>();
///   SingleBox<Settings> get settings => singleBox<Settings>('settings');
///   Box<String, dynamic> get cache => box<String, dynamic>('cache');
///
///   @override
///   void configure(Indexes ix) {
///     ix.unique<Car>((x) => x.name);
///     ix.index<Passenger>((x) => x.age);
///   }
///
///   @override
///   DataXSchemas get schemas => _schemas;
/// }
/// ```
///
/// The file is `<directory>/<name>.dx`. In Flutter apps use the `DataXContext`
/// of `data_x_flutter`, which picks the app directories and keeps encryption
/// keys in the platform's secure storage.
abstract class DataXContext({
  required final String name,

  /// Schema version; when it grows, [onUpgrade] runs on the next open.
  final int version = 1,
  final String? directory,
  final Durability durability = .normal,

  /// Where the key comes from: [Encryption.managed], [Encryption.key], or
  /// null for a plain database.
  final Encryption? encryption,
}) {
  $DataX? _db;
  final Map<Type, EntityTable<Object?>> _tables = {};

  /// The generated schemas: `@override DataXSchemas get schemas => _schemas;`.
  DataXSchemas get schemas;

  /// Declares indexes and field renames with `ix.index`, `ix.unique` and
  /// `ix.rename`. Read by `data_x_generator` from the source; never called.
  void configure(Indexes ix) {}

  /// Runs on open when the stored version is lower than [version]; tables and
  /// boxes are usable inside. It is one write transaction: when it throws,
  /// nothing it wrote is kept, open fails, and the next open runs it again.
  /// Opening with a lower version than stored throws [UnsupportedVersionException].
  FutureOr<void> onUpgrade(int fromVersion, int toVersion) {}

  /// Called when [open] finds that the file is damaged; the result says how to go
  /// on. Unless overridden, [open] throws the [CorruptionException].
  ///
  /// ```dart
  /// @override
  /// Future<CorruptionAction> onCorruption(DamagedDatabase damaged) async {
  ///   await sendReport(damaged.error, File(damaged.path)); // the file is yours to inspect
  ///   final report = await damaged.repair();               // saves every readable record
  ///   print('saved ${report.recovered}, lost ${report.lost}');
  ///   return .retry;
  /// }
  /// ```
  ///
  /// [restoreFrom] may be called here too; tables and boxes are not usable yet.
  /// Not called for a wrong or lost key, a newer version or a disk that cannot be
  /// read: the file is not the problem then. Damage that only a query meets later
  /// throws there; [repair] deals with that. With [openSync] this must complete
  /// synchronously, so it cannot repair or restore.
  FutureOr<CorruptionAction> onCorruption(DamagedDatabase damaged) => .fail;

  /// Called once the database is open, when its write-ahead log (WAL) was damaged
  /// and had to be recovered. There is nothing to decide, unlike in [onCorruption]:
  /// this is the place to tell the user, load data again or send the files.
  ///
  /// ```dart
  /// @override
  /// void onWalRecovery(WalRecoveryReport report) {
  ///   if (report.lostCommits > 0) print('the last changes are gone, copy: ${report.original}');
  /// }
  /// ```
  ///
  /// The newest commits are in the WAL until a checkpoint copies them. Usually all
  /// of them are recovered; otherwise the database is as it was before the damage,
  /// and a copy of the files is kept (see [damagedFiles]). With
  /// `durability: .normal` a power loss can lead here too. A crash of the app never
  /// does.
  ///
  /// Called once per recovery. [open] does not wait for it, and an error in it does
  /// not fail the open. Unless overridden, it prints a warning in debug mode.
  void onWalRecovery(WalRecoveryReport report) {
    assert(() {
      // ignore: avoid_print
      print(
        'data_x: the write-ahead log of $name was damaged. '
        '${report.lostCommits == 0 ? 'Everything was recovered.' : 'At least ${report.lostCommits} of the newest '
                  'commits are lost; the files from before are kept as ${report.original}.'} '
        'Override onWalRecovery to handle this.',
      );
      return true;
    }());
  }

  void _tellWalRecovery() {
    final recovery = takeWalRecovery(_dataX.path);
    if (recovery == null) return;
    try {
      onWalRecovery(WalRecoveryReport(lostCommits: recovery.lostCommits, original: recovery.original));
    } catch (e, s) {
      Zone.current.handleUncaughtError(e, s);
    }
  }

  bool get isOpen => _db?.isClosed == false;

  /// Statistics, checkpoints, integrity checks and compaction.
  late final DataXMaintenance maintenance = DataXMaintenance._(this);

  $DataX get _dataX => _db ?? (throw StateError('data_x: $runtimeType is not open; call open() first'));

  /// The async open that is running, unless [close] was called after it.
  Future<void>? _opening;

  /// The close that is running (or waits for an open to finish).
  Future<void>? _closing;

  /// Directory of the last open (null = the default one).
  String? _openedIn;

  /// The damaged database [onCorruption] is dealing with, when the caller is that
  /// call.
  _Damage? get _damage {
    final d = Zone.current[_damageKey];
    return d is _Damage && identical(d.context, this) && d.active ? d : null;
  }

  static final _damageKey = Object();

  /// Whether the caller runs inside [write] or [onUpgrade] of this database.
  bool get _inWrite => _db?.inWriteTransaction ?? false;

  /// Opens the database. [directory] overrides the constructor's.
  ///
  /// May be called from several places: calls at the same time share one
  /// opening (and its error), and on an open database it does nothing. After a
  /// failure the next call tries again.
  Future<void> open({String? directory}) async {
    if (_damage != null) throw StateError('data_x: return .retry from onCorruption instead of calling open()');
    final opening = _opening;
    // Inside onUpgrade the tables are usable already, and waiting for the open
    // that runs it would never end.
    if (_inWrite || (isOpen && opening == null && _closing == null)) return _checkDirectory(directory);
    if (opening != null) {
      _checkDirectory(directory);
      return opening;
    }
    _openedIn = directory ?? this.directory;
    final run = _opening = _open(_openedIn, _closing);
    try {
      await run;
    } finally {
      if (identical(_opening, run)) _opening = null;
    }
  }

  Future<void> _open(String? directory, Future<void>? closing) async {
    await _settled(closing);
    try {
      return await _openOnce(directory);
    } on CorruptionException catch (e, s) {
      final path = await databasePath(directory);
      final damage = _Damage(this, path, databaseKey);
      final action = await damage.ask(() => onCorruption(DamagedDatabase(path, e, damage.repair)));
      if (action == .fail) Error.throwWithStackTrace(e, s);
      if (action == .startEmpty) {
        // Another isolate may have dealt with it while this one was deciding.
        if (!damage.replaced && await _opens(directory)) return;
        try {
          setDamagedAside(path);
        } on DatabaseLockedException {
          Error.throwWithStackTrace(e, s); // in use elsewhere
        }
      }
    }
    await _openOnce(directory);
  }

  Future<bool> _opens(String? directory) async {
    try {
      await _openOnce(directory);
      return true;
    } on CorruptionException {
      return false;
    }
  }

  Future<void> _openOnce(String? directory) async {
    _tables.clear();
    try {
      _db = await $openDatabase(
        directory: directory,
        onUpgrade: (db, from, to) {
          _db = db;
          return onUpgrade(from, to);
        },
      );
    } catch (_) {
      _db = null;
      rethrow;
    }
    _tellWalRecovery();
  }

  void _checkDirectory(String? directory) {
    if (directory != null && directory != _openedIn) {
      throw StateError('data_x: $runtimeType is already open in ${_openedIn ?? 'its default directory'}');
    }
  }

  /// Synchronous [open]; [onUpgrade] and an [Encryption.key] callback must
  /// complete synchronously. Throws while an async [open] or [close] is running.
  void openSync({String? directory}) {
    if (_inWrite) return _checkDirectory(directory);
    if (_opening != null || _closing != null) {
      throw StateError('data_x: $runtimeType is being opened or closed; await that before openSync()');
    }
    if (isOpen) return _checkDirectory(directory);
    _openedIn = directory ?? this.directory;
    try {
      return _openOnceSync();
    } on CorruptionException catch (e, s) {
      final path = pathIn(_directoryOrThrow(_openedIn));
      final damage = _Damage(this, path, databaseKey);
      final action = damage.askSync(() => onCorruption(DamagedDatabase(path, e, damage.repair)));
      if (action == .fail) Error.throwWithStackTrace(e, s);
      if (action == .startEmpty) setDamagedAside(path);
    }
    _openOnceSync();
  }

  void _openOnceSync() {
    _tables.clear();
    try {
      _db = $DataX.openSync(
        pathIn(_directoryOrThrow(_openedIn)),
        schemas: [...schemas.tables.values],
        version: version,
        durability: durability,
        key: switch (encryption) {
          null => null,
          final e => switch (_keyOf(e)) {
            final EncryptionKey k => k,
            Future<EncryptionKey>() => throw StateError(
              'data_x: the Encryption.key callback of $runtimeType returned a Future; use open()',
            ),
          },
        },
        onUpgrade: (db, from, to) {
          _db = db;
          if (onUpgrade(from, to) is Future) {
            throw StateError('data_x: onUpgrade must be synchronous with openSync; use open()');
          }
        },
      );
    } catch (_) {
      _db = null;
      rethrow;
    }
    _tellWalRecovery();
  }

  /// Opens the engine. `data_x_flutter` overrides this to pick app directories,
  /// stored keys, file protection and lifecycle handling.
  Future<$DataX> $openDatabase({required String? directory, required $DxUpgrade onUpgrade}) async => $DataX.open(
    pathIn(_directoryOrThrow(directory)),
    schemas: [...schemas.tables.values],
    version: version,
    onUpgrade: onUpgrade,
    durability: durability,
    key: await databaseKey(),
  );

  /// Path of the file when opened with [directory] (null = the default one).
  /// `data_x_flutter` overrides this to pick the app's directories.
  Future<String> databasePath(String? directory) async => pathIn(_directoryOrThrow(directory));

  /// The key of [encryption], null for a plain database. `data_x_flutter`
  /// overrides this to read stored keys.
  Future<EncryptionKey?> databaseKey() async => switch (encryption) {
    null => null,
    final e => await _keyOf(e),
  };

  FutureOr<EncryptionKey> _keyOf(Encryption e) => switch (e) {
    KeyEncryption(:final key) => key(),
    ManagedEncryption() => throw UnsupportedError(
      'data_x: Encryption.managed needs data_x_flutter (it keeps the key in the platform\'s secure storage); '
      'in pure Dart pass Encryption.key(...)',
    ),
  };

  /// Path of the database file in [directory].
  String pathIn(String directory) => '$directory${Platform.pathSeparator}$name.dx';

  String _directoryOrThrow(String? directory) =>
      directory ?? (throw StateError('data_x: pass a directory to $runtimeType or open()'));

  /// The table of entity [T] (declare it as a getter so the generator sees it).
  EntityTable<T> table<T extends Entity<Object>>() {
    if (_tables[T] case final EntityTable<T> t) return t;
    final schema =
        schemas.tables[T] ??
        (throw StateError('data_x: $T is not a table of $runtimeType; run build_runner after adding its getter'));
    final t = schema.withType(<X>(s) => _dataX.table<X>(s)) as EntityTable<T>;
    _tables[T] = t;
    return t;
  }

  /// The box [name] with `int` or `String` keys. Typed values use their
  /// generated codec; `dynamic` and primitive values use [DynamicCodec].
  Box<K, V> box<K extends Object, V>(String name) => _dataX.box<K, V>(name, codec: schemas.codecs[V] as DataXCodec<V>?);

  /// The box [name] that holds one value without a key, such as the settings of
  /// the app. The value uses the same codecs as in [box].
  SingleBox<V> singleBox<V extends Object>(String name) =>
      _dataX.singleBox<V>(name, codec: schemas.codecs[V] as DataXCodec<V>?);

  /// Runs [fn] in one write transaction: all Box and Table operations of this
  /// database inside it (sync or async variants) see each other and commit
  /// together; an exception rolls everything back. The fsync runs off this thread.
  ///
  /// With [durability] `.full` the result arrives once this transaction, and
  /// every one before it, is on disk: for the few writes a power loss must not
  /// undo in a database with `.normal` durability. It can only make a write
  /// safer: `.normal` changes nothing in a `.full` database, and inside a
  /// running transaction `.full` applies to that one when it commits.
  Future<R> write<R>(FutureOr<R> Function() fn, {Durability? durability}) => _dataX.write(fn, durability: durability);

  /// Synchronous [write].
  R writeSync<R>(R Function() fn, {Durability? durability}) => _dataX.writeSync(fn, durability: durability);

  /// Writes a copy of the open database to the file [path], replacing one there:
  /// the state at this moment, with every write called before. Reads and writes go
  /// on meanwhile; the work runs on a helper isolate. [restoreFrom] takes it back.
  ///
  /// Every page is checked on the way, so a damaged database throws a
  /// [CorruptionException] and an existing backup stays as it was. The copy is an
  /// ordinary data_x database, encrypted with the same key. With
  /// [Encryption.managed] that key never leaves the device, so its backups can only
  /// be restored there.
  Future<void> backupTo(String path) => _dataX.backupTo(path);

  /// Replaces the whole database with the backup at [path] and opens it.
  ///
  /// The backup is checked first, page by page: when it is damaged, has another
  /// key or a newer version, this throws and the current data stays as it is. The
  /// file is then swapped in one step, so a crash leaves the old or the restored
  /// database, never a mix. A backup of an older version runs [onUpgrade].
  ///
  /// Works whether the database is open or not. Streams from `watch` end, as with
  /// [close]: listen again afterwards. Inside [onCorruption] it only swaps the
  /// files, keeping the damaged one as `<name>.dx.damaged-<date>`.
  Future<void> restoreFrom(String path) async {
    final damage = _damage;
    if (damage != null) return damage.restore(path, version);
    if (_inWrite) throw StateError('data_x: restoreFrom inside a write transaction of $runtimeType');
    final file = await databasePath(_openedIn ?? directory), key = await databaseKey();
    await prepareRestore(file, path, key, version);
    await _swap(() => finishRestore(file, key));
  }

  /// Replaces the file with a new database made of every record that can still be
  /// read, and opens it: for damage that a query meets (a [CorruptionException]).
  /// The report says what was lost and where the damaged file was kept.
  ///
  /// Throws, and leaves the file as it is, when nothing can be saved. Streams from
  /// `watch` end, as with [close].
  Future<RepairReport> repair() async {
    final damage = _damage;
    if (damage != null) return damage.repair();
    if (_inWrite) throw StateError('data_x: repair inside a write transaction of $runtimeType');
    final file = await databasePath(_openedIn ?? directory), key = await databaseKey();
    late final RepairReport report;
    await _swap(() async => report = await repairFile(file, key));
    return report;
  }

  /// The damaged files that [repair], [restoreFrom] and [onCorruption] kept for this
  /// database (`<name>.dx.damaged-<date>`), oldest first.
  Future<List<File>> damagedFiles() async => damagedFilesOf(await databasePath(_openedIn ?? directory));

  /// Deletes the [damagedFiles]. The database itself stays as it is.
  Future<void> deleteDamagedFiles() async => deleteDamagedFilesOf(await databasePath(_openedIn ?? directory));

  /// Closes, runs [action] on the files and opens again; after a failure only
  /// when the database was open.
  Future<void> _swap(Future<void> Function() action) async {
    final wasOpen = isOpen, directory = _openedIn;
    try {
      await _closeThen(action);
    } catch (_) {
      if (wasOpen) await _settled(open(directory: directory));
      rethrow;
    }
    await open(directory: directory);
  }

  /// Waits for a running [open] and for pending writes, then closes. [open] may
  /// be called again. Not inside [write] or [onUpgrade].
  Future<void> close() => _closeThen(null);

  Future<void> _closeThen(Future<void> Function()? action) async {
    if (_damage != null) throw StateError('data_x: close() inside onCorruption of $runtimeType');
    if (_inWrite) throw StateError('data_x: close() inside a write transaction of $runtimeType');
    final opening = _opening, closing = _closing;
    if (action == null && opening == null && closing != null) return closing;
    _opening = null; // an open() from now on is a new one, after this close
    final run = _closing = _close(opening ?? closing, action);
    try {
      await run;
    } finally {
      if (identical(_closing, run)) _closing = null;
    }
  }

  Future<void> _close(Future<void>? before, Future<void> Function()? action) async {
    if (before != null) await _settled(before);
    final db = _db;
    _db = null;
    _tables.clear();
    await db?.close();
    await action?.call();
  }
}

/// Looks after the file of an open [DataXContext]: `db.maintenance`.
final class DataXMaintenance._(final DataXContext _context) {
  /// Path of the open file; its WAL is next to it (`$path-wal`).
  String get path => _context._dataX.path;

  /// Pages, free pages, WAL frames and cache of the database.
  DataXStats stats() => _context._dataX.stats();

  /// Copies the WAL into the main file and empties the WAL file (the copying also
  /// runs automatically, but keeps the size of the WAL file for the next commits).
  /// Readers in other isolates may still need the WAL, and a write may be running:
  /// with [wait] this waits for them, else it returns false and the engine does it
  /// once they are done. A `write()` that is still open in this isolate cannot be
  /// waited for, so that throws a [StateError] unless [wait] is false.
  bool checkpoint({bool wait = true}) => _context._dataX.checkpoint(wait: wait);

  /// Verifies every page (expensive).
  IntegrityReport checkIntegrity() => _context._dataX.checkIntegrity();

  /// Empties the page and object caches.
  void releaseMemory() => _context._dataX.releaseMemory();

  /// Shrinks the file to the pages in use (deleted data leaves free pages that
  /// are reused but never returned to the file system). Waits for this
  /// database's pending writes and queues later ones behind it; at the end it
  /// waits until readers of other isolates finish their current snapshot. The
  /// work runs on a helper isolate.
  Future<CompactionReport> compact() => _context._dataX.compact();

  /// [compact] on the calling thread (blocks it until done).
  CompactionReport compactSync() => _context._dataX.compactSync();
}

/// The database behind [context] (internal).
$DataX $dxOf(DataXContext context) => context._dataX;

/// One call of `onCorruption`: what it may do with the files.
final class _Damage(final DataXContext context, final String path, final Future<EncryptionKey?> Function() key) {
  bool active = true;

  /// Whether the damaged file was replaced (and kept under another name).
  bool replaced = false;

  Future<CorruptionAction> ask(FutureOr<CorruptionAction> Function() decide) async {
    try {
      return await runZoned(() => Future.sync(decide), zoneValues: {DataXContext._damageKey: this});
    } finally {
      active = false;
    }
  }

  CorruptionAction askSync(FutureOr<CorruptionAction> Function() decide) {
    try {
      return switch (runZoned(decide, zoneValues: {DataXContext._damageKey: this})) {
        final CorruptionAction action => action,
        Future() => throw StateError('data_x: onCorruption must be synchronous with openSync; use open()'),
      };
    } finally {
      active = false;
    }
  }

  Future<RepairReport> repair() async {
    _check();
    final report = await repairFile(path, await key());
    replaced = true;
    return report;
  }

  Future<void> restore(String backup, int version) async {
    final key = await this.key();
    await prepareRestore(path, backup, key, version);
    await finishRestore(path, key, keepDamaged: !replaced);
    replaced = true;
  }

  void _check() {
    if (!active) throw StateError('data_x: repair() after onCorruption has returned; use the repair() of the database');
  }
}

/// Completes when [future] is done, whether it failed or not.
Future<void> _settled(Future<void>? future) async {
  try {
    await future;
  } on Object catch (_) {
    // Whoever started it gets the error.
  }
}

/// Closes [context] and runs [action] before any later open starts (used by
/// data_x_flutter to delete the files). [action] gets the directory of the last
/// open, even a failed one, or the constructor's (null = the default one).
Future<void> $dxCloseThen(DataXContext context, Future<void> Function(String? directory) action) {
  // Read now: an open() called meanwhile may name another directory.
  final directory = context._openedIn ?? context.directory;
  return context._closeThen(() => action(directory));
}
