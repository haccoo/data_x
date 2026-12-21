import 'package:data_x_core/data_x_core.dart' as core;
import 'package:data_x_core/data_x_core.dart' hide DataXContext;

import 'messages.g.dart';
import 'open.dart';

/// A database defined as a class (see the `DataXContext` of data_x_core), opened
/// in the app's private storage.
///
/// Plain databases go to the backed-up support directory; with [encrypted] a
/// random 256-bit key is created on first open, kept in the platform's secure
/// storage under `data_x/<name>`, and the file goes to the no-backup directory
/// (the key never leaves the device). [backup] overrides that choice, and
/// `directory` (constructor or `open`) overrides the directory itself.
/// [protection] is the iOS data protection class of the files. With
/// [manageLifecycle] the database checkpoints when the app is backgrounded and
/// trims caches on memory pressure.
abstract class DataXContext({
  required super.name,
  super.version,
  super.directory,
  super.durability,
  final bool encrypted = false,
  final bool? backup,
  final FileProtection protection = .completeUntilFirstUserAuthentication,
  final bool manageLifecycle = true,
}) extends core.DataXContext {
  @override
  Future<DataX> openDatabase({required String? directory, required EncryptionKey? key, required Migration onUpgrade}) =>
      DataXFlutter.open(
        name,
        schemas: [...schemas.tables.values],
        version: version,
        onUpgrade: onUpgrade,
        durability: durability,
        encrypted: encrypted,
        key: key,
        directory: directory,
        backup: backup,
        protection: protection,
        manageLifecycle: manageLifecycle,
      );

  /// Deletes the files of this (closed) database and its stored key.
  Future<void> deleteDatabase() {
    if (isOpen) throw StateError('data_x: close $runtimeType before deleting it');
    return DataXFlutter.delete(name, directory: directory, backup: backup);
  }
}
