import 'dart:io';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:data_x_flutter/src/messages.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory stand-in for the platform side.
class FakeHost implements DataXHostApi {
  FakeHost(this.root);

  final Directory root;
  final Map<String, Uint8List> keys = {};
  final List<String> protected = [];
  final List<String> excluded = [];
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
  Future<void> deleteKey(String alias) async => keys.remove(alias);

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
    expect(host.protected, contains('${root.path}/support${Platform.pathSeparator}plain.dx'));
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
    final db = await DataXFlutter.open('c', directory: dir, excludeFromBackup: true, manageLifecycle: false);
    await db.close();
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
}

/// A context without tables (no code generation needed).
class _AppDatabase(String name, {super.encryption, super.excludeFromBackup}) extends DataXContext {
  this : super(name: name, manageLifecycle: false);

  Box<String, dynamic> get settings => box<String, dynamic>('settings');

  @override
  DataXSchemas get schemas => const DataXSchemas();
}
