import 'dart:async';
import 'dart:io';

import 'codec/codec.dart';
import 'data_x.dart';
import 'native/native.dart';
import 'schema.dart';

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
///   Box<String, dynamic> get settings => box<String, dynamic>('settings');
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

  /// Schema version; when it grows, [onUpgrade] runs once on open.
  final int version = 1,
  final String? directory,
  final Durability durability = .normal,
}) {
  DataX? _db;
  final Map<Type, EntityTable<Object?>> _tables = {};

  /// The generated schemas: `@override DataXSchemas get schemas => _schemas;`.
  DataXSchemas get schemas;

  /// Declares indexes and field renames with `ix.index`, `ix.unique` and
  /// `ix.rename`. Read by `data_x_generator` from the source; never called.
  void configure(Indexes ix) {}

  /// Runs on open when the stored version is lower than [version]; tables and
  /// boxes are usable inside. Opening with a lower version than stored fails.
  FutureOr<void> onUpgrade(int fromVersion, int toVersion) {}

  bool get isOpen => _db?.isClosed == false;

  /// The underlying database (stats, checkpoints, integrity checks, changes).
  DataX get dataX => _db ?? (throw StateError('data_x: $runtimeType is not open; call open() first'));

  /// Opens the database. [directory] overrides the constructor's; [key]
  /// encrypts the database (the same key is needed on every open).
  Future<void> open({String? directory, EncryptionKey? key}) async {
    if (isOpen) throw StateError('data_x: $runtimeType is already open');
    _tables.clear();
    try {
      _db = await openDatabase(
        directory: directory ?? this.directory,
        key: key,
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

  /// Synchronous [open]; [onUpgrade] must complete synchronously.
  void openSync({String? directory, EncryptionKey? key}) {
    if (isOpen) throw StateError('data_x: $runtimeType is already open');
    _tables.clear();
    try {
      _db = DataX.openSync(
        pathIn(_directoryOrThrow(directory ?? this.directory)),
        schemas: [...schemas.tables.values],
        version: version,
        durability: durability,
        key: key,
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
  Future<DataX> openDatabase({required String? directory, required EncryptionKey? key, required Migration onUpgrade}) =>
      DataX.open(
        pathIn(_directoryOrThrow(directory)),
        schemas: [...schemas.tables.values],
        version: version,
        onUpgrade: onUpgrade,
        durability: durability,
        key: key,
      );

  /// Path of the database file in [directory].
  String pathIn(String directory) => '$directory${Platform.pathSeparator}$name.dx';

  String _directoryOrThrow(String? directory) =>
      directory ?? (throw StateError('data_x: pass a directory to $runtimeType or open()'));

  /// The table of entity [T] (declare it as a getter so the generator sees it).
  EntityTable<T> table<T extends Entity<Object>>() {
    if (_tables[T] case final EntityTable<T> t) return t;
    final schema = schemas.tables[T] ??
        (throw StateError('data_x: $T is not a table of $runtimeType; run build_runner after adding its getter'));
    final t = schema.withType(<X>(s) => dataX.table<X>(s)) as EntityTable<T>;
    _tables[T] = t;
    return t;
  }

  /// The box [name] with `int` or `String` keys. Typed values use their
  /// generated codec; `dynamic` and primitive values use [DynamicCodec].
  Box<K, V> box<K extends Object, V>(String name) => dataX.box<K, V>(name, codec: schemas.codecs[V] as DataXCodec<V>?);

  /// Runs [fn] in one write transaction (see [DataX.write]).
  Future<R> write<R>(FutureOr<R> Function() fn) => dataX.write(fn);

  /// Synchronous [write] (see [DataX.writeSync]).
  R writeSync<R>(R Function() fn) => dataX.writeSync(fn);

  /// Waits for pending writes, then closes. [open] may be called again.
  Future<void> close() async {
    final db = _db;
    _db = null;
    _tables.clear();
    await db?.close();
  }
}
