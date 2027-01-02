// backupTo and restoreFrom.
import 'dart:io';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/boxes_only.dart';
import 'support/database.dart';

void main() {
  late Directory dir;
  late String backup;
  late TestDatabase db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_backup');
    backup = '${dir.path}/backup.dx';
    db = TestDatabase('${dir.path}/app');
    Directory(db.dir).createSync();
    await db.open();
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  User user(int i) => User(email: 'u$i@x.io', name: 'user $i', age: i % 10);

  List<String> files() => [for (final f in Directory(db.dir).listSync()) f.uri.pathSegments.last]..sort();

  test('a backup holds every write called before it and none after', () async {
    await db.users.putAll([for (var i = 1; i <= 3000; i++) user(i)]);
    final batch = db.users.putAll([for (var i = 3001; i <= 6000; i++) user(i)]);
    final transaction = db.write(() => db.settings.put('in', 'transaction'));
    final backingUp = db.backupTo(backup);
    final after = [for (var i = 6001; i <= 6050; i++) db.users.put(user(i))];
    await backingUp;
    await Future.wait([batch, transaction, ...after]);
    expect(db.users.query().countSync(), 6050);
    expect(File('$backup-wal').existsSync(), isFalse, reason: 'one file');

    // An ordinary database.
    Directory('${dir.path}/copy').createSync();
    File(backup).copySync('${dir.path}/copy/test.dx');
    final copy = TestDatabase('${dir.path}/copy');
    await copy.open();
    copy.maintenance.checkIntegrity();
    expect(copy.settings.getSync('in'), 'transaction');
    expect(copy.users.query().countSync(), inInclusiveRange(6000, 6050));
    expect(copy.users.query().emailEqualTo('u6000@x.io').countSync(), 1);
    await copy.close();
  });

  test('close() waits for a backup', () async {
    await db.users.putAll([for (var i = 1; i <= 5000; i++) user(i)]);
    var done = false;
    final backingUp = db.backupTo(backup).then((_) => done = true);
    await db.close();
    expect(done, isTrue);
    await backingUp;
    expect(File(backup).existsSync(), isTrue);
  });

  test('backupTo refuses a write transaction, the database itself and a missing folder', () async {
    await db.write(() async => expectLater(db.backupTo(backup), throwsStateError));
    await expectLater(db.backupTo(db.pathIn(db.dir)), throwsA(isA<DatabaseLockedException>()));
    await expectLater(db.backupTo('${dir.path}/none/b.dx'), throwsA(isA<DataXException>()));
    expect(await db.settings.put('still', 'works').then((_) => db.settings.get('still')), 'works');
  });

  test('restoreFrom replaces everything and reopens', () async {
    await db.users.putAll([for (var i = 1; i <= 100; i++) user(i)]);
    await db.backupTo(backup);
    await db.users.deleteAll([for (var i = 1; i <= 50; i++) i]);
    await db.settings.put('later', true);
    final watched = db.users.query().watch().map((l) => l.length).toList();

    await db.restoreFrom(backup);
    expect(await watched, [50], reason: 'streams end');
    expect(db.isOpen, isTrue);
    expect(db.users.query().countSync(), 100);
    expect(db.settings.getSync('later'), isNull);
    expect(db.users.query().emailEqualTo('u7@x.io').getFirstSync()!.id, 7);
    expect(files().where((f) => !f.startsWith('test.dx-')), ['test.dx']);

    // Again, from closed; the backup is still there.
    await db.users.deleteAll();
    await db.close();
    await db.restoreFrom(backup);
    expect(db.users.query().countSync(), 100);
  });

  test('a backup that cannot be used leaves the current data alone', () async {
    await db.users.put(user(1));
    await db.backupTo(backup);
    await db.settings.put('current', true);

    final good = File(backup).readAsBytesSync();
    final damaged = Uint8List.fromList(good)..[good.length - 5000] ^= 0xff;
    final secret = TestDatabase('${dir.path}/secret', encryption: .key(() => EncryptionKey.raw(Uint8List(32))));
    Directory(secret.dir).createSync();
    await secret.open();
    await secret.backupTo('${dir.path}/secret.dx');
    await secret.close();
    final newer = TestDatabase('${dir.path}/newer', schemaVersion: 2);
    Directory(newer.dir).createSync();
    await newer.open();
    await newer.backupTo('${dir.path}/newer.dx');
    await newer.close();
    File('${dir.path}/damaged.dx').writeAsBytesSync(damaged);

    final opened = $dxOf(db);
    for (final (from, error) in [
      ('damaged.dx', isA<CorruptionException>()),
      ('secret.dx', isA<KeyRequiredException>()),
      ('newer.dx', isA<UnsupportedVersionException>()),
      ('none.dx', isA<FileSystemException>()),
      ('app/test.dx', isArgumentError),
    ]) {
      await expectLater(db.restoreFrom('${dir.path}/$from'), throwsA(error), reason: from);
      expect(identical($dxOf(db), opened), isTrue, reason: 'not even closed');
      expect(db.settings.getSync('current'), isTrue);
    }
    await db.write(() async => expectLater(db.restoreFrom(backup), throwsStateError));
    expect(files().where((f) => !f.startsWith('test.dx-')), ['test.dx']);
  });

  test('a database that is open elsewhere is not replaced', () async {
    await db.settings.put('k', 'current');
    await db.backupTo(backup);
    final other = TestDatabase(db.dir);
    await other.open();
    await expectLater(db.restoreFrom(backup), throwsA(isA<DatabaseLockedException>()));
    expect(db.isOpen, isTrue, reason: 'open again');
    await db.settings.put('k', 'newer');
    expect(other.settings.getSync('k'), 'newer', reason: 'both use one file');
    await other.close();
    await db.restoreFrom(backup);
    expect(db.settings.getSync('k'), 'current');
  });

  test('a backup of an older version is upgraded', () async {
    await db.settings.put('k', 1);
    await db.backupTo(backup);
    await db.close();
    final newer = TestDatabase(
      db.dir,
      schemaVersion: 3,
      upgrade: (db, from, to) => db.settings.put('upgraded', [from, to]),
    );
    await newer.open();
    await newer.settings.delete('upgraded');
    await newer.restoreFrom(backup);
    expect(newer.settings.getSync('upgraded'), [1, 3]);
    expect(newer.settings.getSync('k'), 1);
    await newer.close();
  });

  test('onCorruption can take the last backup', () async {
    await db.users.put(user(1));
    await db.backupTo(backup);
    await db.close();
    final file = File(db.pathIn(db.dir))..writeAsBytesSync([1, 2, 3]);
    final restoring = _Restoring(db.dir, backup);
    await restoring.open();
    expect(restoring.users.query().countSync(), 1);
    await restoring.close();
    final kept = files().where((f) => f.contains('.damaged-') && !f.endsWith('-wal')).single;
    expect(File('${db.dir}/$kept').readAsBytesSync(), [1, 2, 3]);
    expect(file.lengthSync(), greaterThan(3));
  });

  test('a database of plain boxes only', () async {
    final boxes = BoxesOnly(db.dir);
    await boxes.open();
    await boxes.token.put('abc');
    await boxes.counters.put('opened', 3);
    await boxes.close();
    await boxes.open();
    expect(boxes.token.getSync(), 'abc');
    expect(boxes.counters.getSync('opened'), 3);
    await boxes.close();
  });
}

class _Restoring(super.dir, final String backup) extends TestDatabase {
  @override
  Future<CorruptionAction> onCorruption(DamagedDatabase damaged) async {
    await restoreFrom(backup);
    return .retry;
  }
}
