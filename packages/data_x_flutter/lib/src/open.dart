import 'dart:io';
import 'dart:math';

import 'package:data_x_core/data_x_core.dart';
import 'package:flutter/foundation.dart';

import 'lifecycle.dart';
import 'messages.g.dart';

/// Opens data_x databases in the app's private storage, with keys kept in the
/// platform's secure storage (Keychain, Android Keystore, libsecret, DPAPI).
abstract final class DataXFlutter {
  static DataXHostApi _host = DataXHostApi();
  static final Map<String, Future<Uint8List>> _pendingKeys = {};

  /// Replaces the platform channel (tests only).
  @visibleForTesting
  static set hostApi(DataXHostApi api) => _host = api;

  /// The app's private directories.
  static Future<PlatformDirectories> directories() => _host.directories();

  /// Opens (or creates) the database `<directory>/<name>.dx`.
  ///
  /// [encryption] says where the key comes from: with [Encryption.managed] a
  /// random 256-bit key is created on first open and kept in secure storage
  /// under [keyAlias] (default `data_x/<name>`); with [Encryption.key] the
  /// callback returns your key.
  ///
  /// The file goes to the app's backed-up support directory unless
  /// [excludeFromBackup] is true (data that can be rebuilt, such as caches).
  /// Databases with a managed key are always excluded: the key never leaves
  /// the device, so a file restored from a backup could not be opened. With
  /// [directory] the files go there, excluded from backups in the same cases.
  ///
  /// [protection] is the iOS data protection class of the files; the default
  /// keeps the database usable in the background after the first unlock.
  static Future<DataX> open(
    String name, {
    List<EntitySchema<Object?>> schemas = const [],
    int version = 1,
    Migration? onUpgrade,
    Durability durability = .normal,
    Encryption? encryption,
    String? keyAlias,
    String? directory,
    bool excludeFromBackup = false,
    FileProtection protection = .completeUntilFirstUserAuthentication,
    bool manageLifecycle = true,
  }) async {
    final exclude = excludeFromBackup || encryption is ManagedEncryption;
    final dir = directory ?? await _defaultDirectory(exclude: exclude);
    await Directory(dir).create(recursive: true);
    final path = '$dir${Platform.pathSeparator}$name.dx';

    final dbKey = switch (encryption) {
      null => null,
      ManagedEncryption() => EncryptionKey.raw(await _storedKey(keyAlias ?? 'data_x/$name')),
      KeyEncryption(:final key) => await key(),
    };
    final db = await DataX.open(
      path,
      schemas: schemas,
      version: version,
      onUpgrade: onUpgrade,
      durability: durability,
      key: dbKey,
    );
    try {
      for (final p in [dir, path, '$path-wal']) {
        if (FileSystemEntity.typeSync(p) == .notFound) continue;
        await _host.setFileProtection(p, protection);
        if (exclude && directory != null) await _host.excludeFromBackup(p);
      }
    } on Object {
      await db.close();
      rethrow;
    }
    return manageLifecycle ? db.manageLifecycle() : db;
  }

  /// Deletes the files of a closed database and its stored key.
  ///
  /// Without [directory] both default directories are searched.
  static Future<void> delete(String name, {String? keyAlias, String? directory}) async {
    final dirs = directory == null ? await directories() : null;
    final candidates = directory != null ? [directory] : {dirs!.support, dirs.noBackup};
    for (final dir in candidates) {
      final path = '$dir${Platform.pathSeparator}$name.dx';
      for (final f in [path, '$path-wal']) {
        final file = File(f);
        if (file.existsSync()) await file.delete();
      }
    }
    await _host.deleteKey(keyAlias ?? 'data_x/$name');
  }

  static Future<String> _defaultDirectory({required bool exclude}) async {
    final dirs = await _host.directories();
    return exclude ? dirs.noBackup : dirs.support;
  }

  /// Reads the key under [alias], creating it on first use. Concurrent opens
  /// in this isolate share one creation.
  static Future<Uint8List> _storedKey(String alias) {
    return _pendingKeys[alias] ??= () async {
      try {
        final existing = await _host.readKey(alias);
        if (existing != null) return existing;
        final random = Random.secure();
        final fresh = Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
        await _host.writeKey(alias, fresh);
        return fresh;
      } finally {
        _pendingKeys.remove(alias);
      }
    }();
  }
}
