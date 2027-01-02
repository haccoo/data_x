import 'dart:async';
import 'dart:io';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:data_x_flutter/src/messages.g.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory stand-in for the platform side.
class FakeHost implements DataXHostApi {
  FakeHost(this.root);

  final Directory root;
  final Map<String, Uint8List> keys = {};
  final List<String> protected = [];
  final List<String> excluded = [];
  final List<String> deletedKeys = [];
  int writes = 0;

  @override
  Future<PlatformDirectories> directories() async =>
      PlatformDirectories(support: '${root.path}/support', noBackup: '${root.path}/nobackup');

  @override
  Future<Uint8List?> readKey(String alias) async => keys[alias];

  @override
  Future<void> writeKey(String alias, Uint8List key) async {
    writes++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    keys[alias] = key;
  }

  @override
  Future<void> deleteKey(String alias) async {
    deletedKeys.add(alias);
    keys.remove(alias);
  }

  @override
  Future<bool> excludeFromBackup(String path) async {
    excluded.add(path);
    return true;
  }

  @override
  Future<bool> setFileProtection(String path, FileProtection protection) async {
    protected.add(path);
    return true;
  }

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FakeHost host;

  setUp(() {
    root = Directory.systemTemp.createTempSync('dx_open');
    host = FakeHost(root);
    DataXFlutter.hostApi = host;
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('plain databases go to the backed-up directory', () async {
    final db = await DataXFlutter.open('plain', manageLifecycle: false);
    await db.box<String, int>('b').put('a', 1);
    await db.close();
    expect(File('${root.path}/support/plain.dx').existsSync(), isTrue);
    expect(host.keys, isEmpty);
  });

  test('files get their iOS protection on iOS only', () async {
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final db = await DataXFlutter.open('p_${platform.name}', manageLifecycle: false);
        await db.close();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      final path = '${root.path}/support${Platform.pathSeparator}p_${platform.name}.dx';
      expect(host.protected, platform == .iOS ? contains(path) : isEmpty, reason: platform.name);
      host.protected.clear();
    }
  });

  test('encrypted databases get a stored key and the no-backup directory', () async {
    // Two concurrent first opens must agree on one key.
    final first = DataXFlutter.open('secret', encryption: .managed, manageLifecycle: false);
    final keyRead = DataXFlutter.open('other', encryption: .managed, keyAlias: 'data_x/secret', manageLifecycle: false);
    final dbs = await Future.wait([first, keyRead]);
    expect(host.writes, 1);
    expect(host.keys['data_x/secret'], hasLength(32));
    await dbs[0].box<String, String>('b').put('k', 'v');
    for (final db in dbs) {
      await db.close();
    }
    expect(File('${root.path}/nobackup/secret.dx').existsSync(), isTrue);

    // Reopening reads the same key; a wrong key is rejected.
    final again = await DataXFlutter.open('secret', encryption: .managed, manageLifecycle: false);
    expect(again.box<String, String>('b').getSync('k'), 'v');
    await again.close();
    host.keys['data_x/secret'] = Uint8List(32);
    await expectLater(
      DataXFlutter.open('secret', encryption: .managed, manageLifecycle: false),
      throwsA(isA<WrongKeyException>()),
    );

    await DataXFlutter.delete('secret');
    expect(File('${root.path}/nobackup/secret.dx').existsSync(), isFalse);
    expect(host.keys.containsKey('data_x/secret'), isFalse);
  });

  test('a lost managed key is reported, never replaced', () async {
    final db = _AppDatabase('lost', encryption: .managed);
    await db.open();
    await db.settings.put('k', 'v');
    await db.close();
    final key = host.keys.remove('data_x/lost')!;
    final writes = host.writes;

    for (var i = 0; i < 2; i++) {
      await expectLater(db.open(), throwsA(isA<KeyLostException>()));
      expect(db.isOpen, isFalse);
    }
    expect(host.writes, writes, reason: 'no new key is stored');

    // The key came back (say, the keyring was locked): the data is still there.
    host.keys['data_x/lost'] = key;
    await db.open();
    expect(db.settings.getSync('k'), 'v');
    await db.close();

    // Starting over is the app's decision.
    host.keys.clear();
    await expectLater(db.open(), throwsA(isA<KeyLostException>()));
    await db.deleteDatabase();
    await db.open();
    expect(db.settings.getSync('k'), isNull);
    expect(host.keys['data_x/lost'], hasLength(32));
    await db.close();
  });

  test('deleteDatabase() deletes nothing while the key storage cannot be used', () async {
    final storage = DataXFlutter.useTestStorage(root.path);
    final db = _AppDatabase('kept', encryption: .managed);
    await db.open();
    await db.settings.put('k', 'v');
    await db.close();

    storage.available = false;
    await expectLater(db.deleteDatabase(), throwsA(isA<KeyUnavailableException>()));
    storage.available = true;
    await db.open();
    expect(db.settings.getSync('k'), 'v');
    await db.close();
    await db.deleteDatabase();
    expect(storage.keys, isEmpty);
    expect(File('${root.path}/no_backup/kept.dx').existsSync(), isFalse);
  });

  test('a key that cannot be read right now is not a lost one', () async {
    final storage = DataXFlutter.useTestStorage(root.path);
    final db = _AppDatabase('locked', encryption: .managed);
    await db.open();
    await db.settings.put('k', 'v');
    await db.close();
    final file = File('${root.path}/no_backup/locked.dx');
    final bytes = file.readAsBytesSync();

    storage.available = false;
    await expectLater(db.open(), throwsA(isA<KeyUnavailableException>().having((e) => e.code, 'code', -201)));
    await expectLater(db.repair(), throwsA(isA<KeyUnavailableException>()));
    expect(file.readAsBytesSync(), bytes);
    // Nor is a first open left with a file whose key was not stored.
    await expectLater(_AppDatabase('fresh', encryption: .managed).open(), throwsA(isA<KeyUnavailableException>()));
    expect(File('${root.path}/no_backup/fresh.dx').existsSync(), isFalse);

    storage.available = true;
    await db.open();
    expect(db.settings.getSync('k'), 'v');
    await db.close();
    storage.keys.clear();
    await expectLater(db.open(), throwsA(isA<KeyLostException>()));
  });

  test('without any platform side the error is the one of the channel', () async {
    DataXFlutter.hostApi = DataXHostApi();
    await expectLater(
      DataXFlutter.open('none', encryption: .managed, directory: root.path),
      throwsA(isA<PlatformException>()),
    );
  });

  test('a plain database opened as managed is not reported as a lost key', () async {
    final plain = _AppDatabase('mixed', excludeFromBackup: true);
    await plain.open();
    await plain.close();
    await expectLater(_AppDatabase('mixed', encryption: .managed).open(), throwsA(isA<DataXError>()));
    expect(host.keys, isEmpty);
  });

  test('your own key: nothing stored, backed-up directory, wrong key rejected', () async {
    final key = EncryptionKey.raw(Uint8List.fromList(List.generate(32, (i) => i)));
    var asked = 0;
    final db = _AppDatabase(
      'own',
      encryption: .key(() async {
        asked++;
        return key;
      }),
    );
    await db.open();
    await db.settings.put('k', 'v');
    await db.close();
    expect(asked, 1);
    expect(host.keys, isEmpty, reason: 'your key is never stored');
    expect(File('${root.path}/support/own.dx').existsSync(), isTrue, reason: 'backed up by default');
    expect(String.fromCharCodes(File('${root.path}/support/own.dx').readAsBytesSync()), isNot(contains('settings')));

    await db.open();
    expect(db.settings.getSync('k'), 'v');
    await db.close();
    expect(asked, 2, reason: 'asked on every open');

    final wrong = _AppDatabase('own', encryption: .key(() => EncryptionKey.raw(Uint8List(32))));
    await expectLater(wrong.open(), throwsA(isA<WrongKeyException>()));
    expect(wrong.isOpen, isFalse);
  });

  test('explicit directories are excluded from backup on request', () async {
    final dir = '${root.path}/custom';
    debugDefaultTargetPlatformOverride = .macOS;
    try {
      final db = await DataXFlutter.open('c', directory: dir, excludeFromBackup: true, manageLifecycle: false);
      await db.close();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(host.excluded, containsAll([dir, '$dir${Platform.pathSeparator}c.dx']));
  });

  test('excludeFromBackup moves plain databases; managed ones are always excluded', () async {
    final cache = _AppDatabase('cache', excludeFromBackup: true);
    await cache.open();
    await cache.close();
    expect(File('${root.path}/nobackup/cache.dx').existsSync(), isTrue);
    expect(File('${root.path}/support/cache.dx').existsSync(), isFalse);

    final secret = _AppDatabase('kept_secret', encryption: .managed, excludeFromBackup: false);
    await secret.open();
    await secret.close();
    expect(
      File('${root.path}/nobackup/kept_secret.dx').existsSync(),
      isTrue,
      reason: 'a managed key never leaves the device',
    );

    await cache.deleteDatabase();
    expect(File('${root.path}/nobackup/cache.dx').existsSync(), isFalse);
  });

  test('deleting a database without a managed key leaves the key storage alone', () async {
    final db = _AppDatabase('plain_delete');
    await db.open();
    await db.close();
    await db.deleteDatabase();
    expect(File('${root.path}/support/plain_delete.dx').existsSync(), isFalse);
    expect(host.deletedKeys, isEmpty);
  });

  test('with a directory, opening and deleting a plain database need no platform code', () async {
    DataXFlutter.hostApi = DataXHostApi(); // the real channel: every call fails in a unit test
    final db = _AppDatabase('no_platform', directory: root.path);
    await db.open();
    await db.settings.put('k', 'v');
    await db.close();
    await db.deleteDatabase();
    expect(File('${root.path}/no_platform.dx').existsSync(), isFalse);
  });

  test('deleteDatabase() deletes where the database was opened', () async {
    bool exists(String dir, String name) => File('${root.path}/$dir/$name.dx').existsSync();

    // The same name in the default directory and in the constructor's stays.
    final other = _AppDatabase('moved');
    await other.open();
    await other.close();
    final db = _AppDatabase('moved', directory: '${root.path}/constructor');
    await db.open();
    await db.close();
    await db.open(directory: '${root.path}/given');
    await db.close();
    final deleting = db.deleteDatabase();
    final reopening = db.open(directory: '${root.path}/next');
    await Future.wait([deleting, reopening]);
    await db.close();
    expect(exists('given', 'moved'), isFalse);
    expect([exists('support', 'moved'), exists('constructor', 'moved'), exists('next', 'moved')], everyElement(isTrue));

    // Also after an open that failed: a lost key is where it is needed.
    final secret = _AppDatabase('lost_given', encryption: .managed);
    await secret.open(directory: '${root.path}/given');
    await secret.close();
    host.keys.clear();
    await expectLater(secret.open(directory: '${root.path}/given'), throwsA(isA<KeyLostException>()));
    await secret.deleteDatabase();
    expect(exists('given', 'lost_given'), isFalse);
    await secret.open(directory: '${root.path}/given');
    await secret.close();

    // An object that opened nothing uses the constructor's.
    await _AppDatabase('moved', directory: '${root.path}/constructor').deleteDatabase();
    expect(exists('constructor', 'moved'), isFalse);
    expect(exists('support', 'moved'), isTrue);
  });

  test('deleteDatabase() waits for a running open, and a later open() for it', () async {
    final db = _AppDatabase('race');
    await db.open();
    await db.settings.put('k', 'old');
    await db.close();
    final opening = db.open();
    final deleting = db.deleteDatabase();
    final reopening = db.open();
    await Future.wait([opening, deleting, reopening]);
    expect(db.settings.getSync('k'), isNull);
    await db.settings.put('k', 'new');
    await db.close();
    await db.open();
    expect(db.settings.getSync('k'), 'new');
    await db.close();
  });

  test('a context opens in the app directories with a stored key', () async {
    final plain = _AppDatabase('ctx_plain');
    await plain.open();
    await plain.settings.put('theme', 'dark');
    await plain.close();
    expect(File('${root.path}/support/ctx_plain.dx').existsSync(), isTrue);

    final secret = _AppDatabase('ctx_secret', encryption: .managed);
    await secret.open();
    await secret.settings.put('k', 'v');
    await secret.close();
    expect(File('${root.path}/nobackup/ctx_secret.dx').existsSync(), isTrue);
    expect(host.keys['data_x/ctx_secret'], hasLength(32));

    await secret.open();
    expect(secret.settings.getSync('k'), 'v');
    expect(secret.deleteDatabase, throwsStateError, reason: 'still open');
    await secret.close();
    await secret.deleteDatabase();
    expect(File('${root.path}/nobackup/ctx_secret.dx').existsSync(), isFalse);
    expect(host.keys.containsKey('data_x/ctx_secret'), isFalse);
  });

  test('backup, restore, repair and onCorruption use the app directory and the stored key', () async {
    final backup = '${root.path}/backup.dx';
    for (final (encryption, folder) in [(null, 'support'), (Encryption.managed, 'nobackup')]) {
      final db = _AppDatabase('app', encryption: encryption);
      await db.open();
      await db.settings.put('k', 'backup');
      await db.backupTo(backup);
      await db.settings.put('k', 'later');
      await db.restoreFrom(backup);
      expect(db.settings.getSync('k'), 'backup');
      expect((await db.repair()).isComplete, isTrue);
      expect(db.settings.getSync('k'), 'backup');
      await db.close();

      final file = File('${root.path}/$folder${Platform.pathSeparator}app.dx');
      List<String> names() => [for (final f in file.parent.listSync()) f.uri.pathSegments.last];
      file.writeAsBytesSync(file.readAsBytesSync()..[100] ^= 0xff); // the header
      await expectLater(db.open(), throwsA(isA<CorruptionException>()));
      final repairing = _AppDatabase(
        'app',
        encryption: encryption,
        decide: (damaged) async {
          expect(damaged.path, file.path);
          await damaged.repair();
          return .retry;
        },
      );
      await repairing.open();
      expect(repairing.settings.getSync('k'), 'backup');
      await repairing.close();
      expect(names().where((n) => n.contains('.damaged-') && !n.endsWith('-wal')), hasLength(2));

      // What was kept holds the same data: it goes with the database.
      File('${file.parent.path}/app.dx.mine').writeAsStringSync('not ours');
      await repairing.deleteDatabase();
      expect(names(), ['app.dx.mine']);
      file.parent.deleteSync(recursive: true);
    }
  });

  test('a backup of a managed database needs the stored key', () async {
    final db = _AppDatabase('moved', encryption: .managed);
    await db.open();
    await db.settings.put('k', 'v');
    await db.backupTo('${root.path}/moved.dx');
    await db.close();
    await db.deleteDatabase(); // or: another device
    await expectLater(db.restoreFrom('${root.path}/moved.dx'), throwsA(isA<KeyLostException>()));
    expect(host.keys, isEmpty);
    await db.open();
    await expectLater(db.restoreFrom('${root.path}/moved.dx'), throwsA(isA<WrongKeyException>()));
    await db.settings.put('k', 'still usable');
    await db.close();
  });
}

/// A context without tables (no code generation needed).
class _AppDatabase(
  String name, {
  super.directory,
  super.encryption,
  super.excludeFromBackup,
  final Future<CorruptionAction> Function(DamagedDatabase damaged)? decide,
}) extends DataXContext {
  this : super(name: name, manageLifecycle: false);

  @override
  FutureOr<CorruptionAction> onCorruption(DamagedDatabase damaged) =>
      decide?.call(damaged) ?? super.onCorruption(damaged);

  Box<String, dynamic> get settings => box<String, dynamic>('settings');

  @override
  DataXSchemas get schemas => const DataXSchemas();
}
