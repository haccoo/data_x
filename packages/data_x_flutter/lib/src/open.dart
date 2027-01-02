import 'dart:io';
import 'dart:math';

import 'package:data_x_core/data_x_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'lifecycle.dart';
import 'messages.g.dart';
import 'test_storage.dart';

/// Opens data_x databases in the app's private storage, with keys kept in the
/// platform's secure storage (Keychain, Android Keystore, libsecret, DPAPI).
abstract final class DataXFlutter {
  static DataXHostApi _host = DataXHostApi();
  static final Map<String, Future<Uint8List>> _pendingKeys = {};

  /// Replaces the platform channel (tests only).
  @visibleForTesting
  static set hostApi(DataXHostApi api) => _host = api;

  /// Replaces the platform for unit tests: databases go below [directory] and keys
  /// stay in memory, so `encryption: .managed` works there too. Call it in `setUp`;
  /// every call starts without keys.
  @visibleForTesting
  static TestStorage useTestStorage(String directory) {
    final storage = TestStorage(directory);
    _host = TestHost(storage);
    return storage;
  }

  /// The app's private directories.
  static Future<PlatformDirectories> directories() => _host.directories();

  /// Opens (or creates) the database `<directory>/<name>.dx`.
  ///
  /// [encryption] says where the key comes from: with [Encryption.managed] a
  /// random 256-bit key is created on first open and kept in secure storage
  /// under [keyAlias] (default `data_x/<name>`); with [Encryption.key] the
  /// callback returns your key. When the file exists but its stored key is
  /// gone, [KeyLostException] is thrown and nothing is changed; when the secure
  /// storage cannot be used right now, [KeyUnavailableException].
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
    final path = await pathOf(name, directory: directory, encryption: encryption, excludeFromBackup: excludeFromBackup);
    final dir = File(path).parent.path;
    await Directory(dir).create(recursive: true);

    final alias = keyAlias ?? 'data_x/$name';
    var keyLost = false;
    final EncryptionKey? dbKey;
    switch (encryption) {
      case null:
        dbKey = null;
      case ManagedEncryption():
        // Never create a key for a file that exists: it could not open it, and
        // storing it would hide that the real one is gone.
        final stored = await _storedKey(alias, create: !File(path).existsSync());
        keyLost = stored == null;
        // Without a key, a random one that is not stored still tells an
        // encrypted file (wrong key) from a plain or damaged one.
        dbKey = EncryptionKey.raw(stored ?? _randomKey());
      case KeyEncryption(:final key):
        dbKey = await key();
    }
    final DataX db;
    try {
      db = await DataX.open(
        path,
        schemas: schemas,
        version: version,
        onUpgrade: onUpgrade,
        durability: durability,
        key: dbKey,
        create: !keyLost,
      );
    } on WrongKeyException {
      if (!keyLost) rethrow;
      throw KeyLostException(-200, 'the key "$alias" of $path is not in secure storage; the data cannot be read');
    }
    // Elsewhere there is nothing to set on single files, so nothing is called.
    final apple = defaultTargetPlatform == .iOS || defaultTargetPlatform == .macOS;
    try {
      for (final p in [
        if (apple) ...[dir, path, '$path-wal'],
      ]) {
        if (FileSystemEntity.typeSync(p) == .notFound) continue;
        if (defaultTargetPlatform == .iOS) await _host.setFileProtection(p, protection);
        if (exclude && directory != null && apple) await _host.excludeFromBackup(p);
      }
    } on Object {
      await db.close();
      rethrow;
    }
    return manageLifecycle ? db.manageLifecycle() : db;
  }

  /// Path of the file [open] uses with these arguments.
  static Future<String> pathOf(
    String name, {
    String? directory,
    Encryption? encryption,
    bool excludeFromBackup = false,
  }) async {
    final dir = directory ?? await _defaultDirectory(exclude: excludeFromBackup || encryption is ManagedEncryption);
    return '$dir${Platform.pathSeparator}$name.dx';
  }

  /// The stored key of a database with [Encryption.managed]; throws a
  /// [KeyLostException] when there is none and a [KeyUnavailableException] when the
  /// secure storage cannot be used right now.
  static Future<EncryptionKey> managedKey(String name, {String? keyAlias}) async {
    final alias = keyAlias ?? 'data_x/$name';
    final key = await _storedKey(alias, create: false);
    if (key == null) throw KeyLostException(-200, 'the key "$alias" is not in secure storage');
    return EncryptionKey.raw(key);
  }

  /// Deletes the stored key of a closed database and its files.
  ///
  /// The key goes first: when the secure storage cannot be used right now, this
  /// throws a [KeyUnavailableException] and nothing is deleted. Without [directory]
  /// both default directories are searched.
  static Future<void> delete(String name, {String? keyAlias, String? directory}) async {
    final alias = keyAlias ?? 'data_x/$name';
    await _available(alias, () => _host.deleteKey(alias));
    await deleteDatabaseFiles(name, directory: directory);
  }

  static Future<String> _defaultDirectory({required bool exclude}) async {
    final dirs = await _host.directories();
    return exclude ? dirs.noBackup : dirs.support;
  }

  /// Reads the key under [alias]. A missing one is created when [create] is
  /// true, else the result is null. Concurrent opens in this isolate share one
  /// creation.
  static Future<Uint8List?> _storedKey(String alias, {required bool create}) async {
    final existing = await (_pendingKeys[alias] ?? _readKey(alias));
    if (existing != null) return existing;
    if (!create) return _pendingKeys[alias];
    return _pendingKeys[alias] ??= () async {
      try {
        // Another open may have created it while this one was reading.
        final existing = await _readKey(alias);
        if (existing != null) return existing;
        final fresh = _randomKey();
        await _available(alias, () => _host.writeKey(alias, fresh));
        return fresh;
      } finally {
        _pendingKeys.remove(alias);
      }
    }();
  }

  static Future<Uint8List?> _readKey(String alias) => _available(alias, () => _host.readKey(alias));

  /// The platform answers null for a key that is gone for good and fails for
  /// anything else, which may be over in a moment.
  static Future<T> _available<T>(String alias, Future<T> Function() use) async {
    try {
      return await use();
    } on PlatformException catch (e) {
      if (e.code == 'channel-error') rethrow; // no platform side at all
      throw KeyUnavailableException(-201, 'secure storage cannot be used for the key "$alias" right now: $e');
    }
  }

  static Uint8List _randomKey() {
    final random = Random.secure();
    return Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
  }
}

/// Deletes the files of a closed database, not its key.
Future<void> deleteDatabaseFiles(String name, {String? directory}) async {
  final dirs = directory == null ? await DataXFlutter.directories() : null;
  final candidates = directory != null ? [directory] : {dirs!.support, dirs.noBackup};
  final leftovers = RegExp('^${RegExp.escape(name)}\\.dx\\.(damaged-|dx-)');
  for (final dir in candidates) {
    if (!Directory(dir).existsSync()) continue;
    await for (final f in Directory(dir).list(followLinks: false)) {
      final file = f.uri.pathSegments.last;
      // Also what repair() and onCorruption kept: it holds the same data.
      if (f is File && (file == '$name.dx' || file == '$name.dx-wal' || file.startsWith(leftovers))) {
        await f.delete();
      }
    }
  }
}
