import 'package:data_x_core/data_x_core.dart' as core;
import 'package:data_x_core/data_x_core.dart' hide DataXContext;

import 'messages.g.dart';
import 'open.dart';

/// A database defined as a class (see the `DataXContext` of data_x_core), opened
/// in the app's private storage.
///
/// With `encryption: .managed` a random 256-bit key is created on first open,
/// kept in the platform's secure storage under `data_x/<name>`, and the file
/// goes to the no-backup directory (the key never leaves the device, so a
/// restored file could not be opened). Plain databases and those with
/// `encryption: .key(...)` go to the backed-up support directory unless
/// [excludeFromBackup] is true. `directory` (constructor or `open`) overrides
/// the directory itself.
/// [protection] is the iOS data protection class of the files. With
/// [manageLifecycle] the database checkpoints when the app is backgrounded and
/// trims caches on memory pressure.
abstract class DataXContext({
  required super.name,
  super.version,
  super.directory,
  super.durability,
  super.encryption,
  final bool excludeFromBackup = false,
  final FileProtection protection = .completeUntilFirstUserAuthentication,
  final bool manageLifecycle = true,
}) extends core.DataXContext {
  @override
  Future<DataX> openDatabase({required String? directory, required Migration onUpgrade}) => DataXFlutter.open(
    name,
    schemas: [...schemas.tables.values],
    version: version,
    onUpgrade: onUpgrade,
    durability: durability,
    encryption: encryption,
    directory: directory,
    excludeFromBackup: excludeFromBackup,
    protection: protection,
    manageLifecycle: manageLifecycle,
  );

  @override
  Future<String> databasePath(String? directory) =>
      DataXFlutter.pathOf(name, directory: directory, encryption: encryption, excludeFromBackup: excludeFromBackup);

  @override
  Future<EncryptionKey?> databaseKey() async =>
      encryption is ManagedEncryption ? await DataXFlutter.managedKey(name) : await super.databaseKey();

  /// Deletes the files of this (closed) database, damaged ones that were kept
  /// included, and, with
  /// `encryption: .managed`, its stored key (a [KeyUnavailableException] when that
  /// cannot be done right now; nothing is deleted then). An [open] that is still running is
  /// closed first; one called meanwhile starts after the deletion.
  ///
  /// The files are looked for where this object opened them last (also when that
  /// failed), else in the constructor's `directory` or the default ones.
  Future<void> deleteDatabase() {
    if (isOpen) throw StateError('data_x: close $runtimeType before deleting it');
    return $dxCloseThen(
      this,
      (directory) => encryption is ManagedEncryption
          ? DataXFlutter.delete(name, directory: directory)
          : deleteDatabaseFiles(name, directory: directory),
    );
  }
}
