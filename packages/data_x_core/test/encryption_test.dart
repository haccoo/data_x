// `encryption:` of a DataXContext in pure Dart.
import 'dart:io';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('dx_enc'));
  tearDown(() => dir.deleteSync(recursive: true));

  final key = EncryptionKey.raw(Uint8List.fromList(List.generate(32, (i) => 255 - i)));

  test('a passphrase opens a DataXContext, again and through an upgrade', () async {
    const passphrase = EncryptionKey.passphrase('correct horse battery staple');
    final db = TestDatabase(dir.path, encryption: .key(() async => passphrase));
    await db.open();
    await db.users.put(const User(email: 'ada@x.io', name: 'Ada'));
    await db.close();
    await Future.wait([db.open(), db.open()]);
    expect(db.users.query().countSync(), 1);
    await db.close();

    var upgraded = 0;
    final newer = TestDatabase(
      dir.path,
      schemaVersion: 2,
      upgrade: (db, _, _) => upgraded = db.users.query().countSync(),
      encryption: .key(() => passphrase),
    );
    await newer.open();
    expect(upgraded, 1);
    await newer.close();
    final wrong = TestDatabase(dir.path, encryption: .key(() => const EncryptionKey.passphrase('wrong')));
    await expectLater(wrong.open(), throwsA(isA<WrongKeyException>()));
  });

  test('Encryption.key encrypts the file and is asked on every open', () async {
    var asked = 0;
    final db = TestDatabase(
      dir.path,
      encryption: .key(() async {
        asked++;
        return key;
      }),
    );
    await db.open();
    await db.users.put(const User(email: 'ada@x.io', name: 'TOP-SECRET-NAME'));
    await db.close();
    final bytes = [for (final f in dir.listSync().whereType<File>()) ...f.readAsBytesSync()];
    expect(String.fromCharCodes(bytes), isNot(contains('TOP-SECRET-NAME')));

    await db.open();
    expect((await db.users.query().getFirst())!.name, 'TOP-SECRET-NAME');
    await db.close();
    expect(asked, 2);

    final plain = TestDatabase(dir.path);
    await expectLater(plain.open(), throwsA(isA<KeyRequiredException>()));
    final wrong = TestDatabase(dir.path, encryption: .key(() => EncryptionKey.raw(Uint8List(32))));
    await expectLater(wrong.open(), throwsA(isA<WrongKeyException>()));
    expect(wrong.isOpen, isFalse);
  });

  test('openSync takes a synchronous key and refuses an asynchronous one', () async {
    final db = TestDatabase(dir.path, encryption: .key(() => key))..openSync();
    db.settings.putSync('k', 'v');
    await db.close();
    final async = TestDatabase(dir.path, encryption: .key(() async => key));
    expect(async.openSync, throwsStateError);
    expect(async.isOpen, isFalse);
  });

  test('Encryption.managed needs data_x_flutter', () async {
    final db = TestDatabase(dir.path, encryption: .managed);
    await expectLater(db.open(), throwsUnsupportedError);
    expect(db.openSync, throwsUnsupportedError);
    expect(db.isOpen, isFalse);
  });
}
