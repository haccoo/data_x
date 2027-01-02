import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'messages.g.dart';
import 'open.dart';

/// Helpers for the unit tests of an app.
abstract final class DataXFlutter {
  /// Replaces the platform for unit tests: databases go below [directory] and keys
  /// stay in memory, so `encryption: .managed` works there too. Call it in `setUp`;
  /// every call starts without keys.
  @visibleForTesting
  static TestStorage useTestStorage(String directory) {
    final storage = TestStorage(directory);
    AppStorage.hostApi = TestHost(storage);
    return storage;
  }
}

/// Stand-in for the platform in unit tests, made by `DataXFlutter.useTestStorage`:
/// app directories inside [directory], and keys that are only kept in memory.
///
/// ```dart
/// storage.keys.clear();      // the next open() throws a KeyLostException
/// storage.available = false; // ... a KeyUnavailableException
/// ```
final class TestStorage(final String directory) {
  /// The stored keys by alias (`data_x/<name>`).
  final Map<String, Uint8List> keys = {};

  /// Whether the key storage can be used right now.
  bool available = true;
}

final class TestHost(final TestStorage storage) implements DataXHostApi {
  Map<String, Uint8List> get _keys =>
      storage.available ? storage.keys : throw PlatformException(code: 'keystore', message: 'not available');

  @override
  Future<PlatformDirectories> directories() async =>
      PlatformDirectories(support: '${storage.directory}/support', noBackup: '${storage.directory}/no_backup');

  @override
  Future<Uint8List?> readKey(String alias) async => _keys[alias];

  @override
  Future<void> writeKey(String alias, Uint8List key) async => _keys[alias] = key;

  @override
  Future<void> deleteKey(String alias) async => _keys.remove(alias);

  @override
  Future<bool> excludeFromBackup(String path) async => true;

  @override
  Future<bool> setFileProtection(String path, FileProtection protection) async => true;

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';
}
