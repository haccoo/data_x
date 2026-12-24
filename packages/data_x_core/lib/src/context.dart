import 'dart:async';
import 'dart:io';

import 'codec/codec.dart';
import 'data_x.dart';
import 'native/native.dart';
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
  DataX? _db;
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

  bool get isOpen => _db?.isClosed == false;

  /// The underlying database (stats, checkpoints, integrity checks, changes).
  DataX get dataX => _db ?? (throw StateError('data_x: $runtimeType is not open; call open() first'));

  /// The async open that is running, unless [close] was called after it.
  Future<void>? _opening;

  /// The close that is running (or waits for an open to finish).
  Future<void>? _closing;

  /// Directory of the last open (null = the default one).
  String? _openedIn;

  /// Whether the caller runs inside [write] or [onUpgrade] of this database.
  bool get _inWrite => _db?.inWriteTransaction ?? false;

  /// Opens the database. [directory] overrides the constructor's.
  ///
  /// May be called from several places: calls at the same time share one
  /// opening (and its error), and on an open database it does nothing. After a
  /// failure the next call tries again.
  Future<void> open({String? directory}) async {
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
    _tables.clear();
    try {
      _db = await openDatabase(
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
    _tables.clear();
    try {
      _db = DataX.openSync(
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
  }

  /// Opens the engine. `data_x_flutter` overrides this to pick app directories,
  /// stored keys, file protection and lifecycle handling.
  Future<DataX> openDatabase({required String? directory, required Migration onUpgrade}) async => DataX.open(
    pathIn(_directoryOrThrow(directory)),
    schemas: [...schemas.tables.values],
    version: version,
    onUpgrade: onUpgrade,
    durability: durability,
    key: switch (encryption) {
      null => null,
      final e => await _keyOf(e),
    },
  );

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
    final t = schema.withType(<X>(s) => dataX.table<X>(s)) as EntityTable<T>;
    _tables[T] = t;
    return t;
  }

  /// The box [name] with `int` or `String` keys. Typed values use their
  /// generated codec; `dynamic` and primitive values use [DynamicCodec].
  Box<K, V> box<K extends Object, V>(String name) => dataX.box<K, V>(name, codec: schemas.codecs[V] as DataXCodec<V>?);

  /// The box [name] that holds one value without a key, such as the settings of
  /// the app. The value uses the same codecs as in [box].
  SingleBox<V> singleBox<V extends Object>(String name) =>
      dataX.singleBox<V>(name, codec: schemas.codecs[V] as DataXCodec<V>?);

  /// Runs [fn] in one write transaction (see [DataX.write]).
  Future<R> write<R>(FutureOr<R> Function() fn, {Durability? durability}) => dataX.write(fn, durability: durability);

  /// Synchronous [write] (see [DataX.writeSync]).
  R writeSync<R>(R Function() fn, {Durability? durability}) => dataX.writeSync(fn, durability: durability);

  /// Waits for a running [open] and for pending writes, then closes. [open] may
  /// be called again. Not inside [write] or [onUpgrade].
  Future<void> close() => _closeThen(null);

  Future<void> _closeThen(Future<void> Function()? action) async {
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
