// Platform interface of data_x_flutter. After editing, regenerate with
//   dart run pigeon --input pigeon/messages.dart
// (from packages/data_x_flutter). Never edit the generated files.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'data_x_flutter',
    dartOut: 'lib/src/messages.g.dart',
    copyrightHeader: 'pigeon/copyright.txt',
    kotlinOut: 'android/src/main/kotlin/dev/datax/data_x_flutter/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'dev.datax.data_x_flutter'),
    swiftOut: 'darwin/data_x_flutter/Sources/data_x_flutter/Messages.g.swift',
    gobjectHeaderOut: 'linux/messages.g.h',
    gobjectSourceOut: 'linux/messages.g.cc',
    cppHeaderOut: 'windows/messages.g.h',
    cppSourceOut: 'windows/messages.g.cpp',
    cppOptions: CppOptions(namespace: 'data_x_flutter'),
  ),
)
/// iOS data protection class of a file (ignored on other platforms).
enum FileProtection { none, complete, completeUnlessOpen, completeUntilFirstUserAuthentication }

/// App-private directories, created if missing.
class PlatformDirectories {
  PlatformDirectories({required this.support, required this.noBackup});

  /// Persistent app data; included in device backups where the OS has them.
  String support;

  /// Persistent app data that is never backed up (Android `noBackupFilesDir`,
  /// an excluded folder on Apple platforms, the local profile on Windows).
  String noBackup;
}

@HostApi()
abstract class DataXHostApi {
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  PlatformDirectories directories();

  /// Reads the key stored under [alias] in the platform's secure storage
  /// (Keychain, Android Keystore, libsecret, DPAPI), or null.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  Uint8List? readKey(String alias);

  /// Stores [key] under [alias], replacing any previous key.
  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void writeKey(String alias, Uint8List key);

  @TaskQueue(type: TaskQueueType.serialBackgroundThread)
  void deleteKey(String alias);

  /// Excludes [path] (file or directory) from backups. Returns false where the
  /// platform has no per-file exclusion (use [PlatformDirectories.noBackup]).
  bool excludeFromBackup(String path);

  /// Sets the iOS data protection class of [path]; returns false elsewhere.
  bool setFileProtection(String path, FileProtection protection);
}
