// Runs on a real device or desktop: the platform's directories and secure key
// storage, end to end. From the example's folder:
//
//   flutter test integration_test/key_storage_test.dart -d macos
import 'dart:io';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final db = _Database();

  setUp(db.deleteDatabase);
  tearDown(() async {
    await db.close();
    await db.deleteDatabase();
  });

  testWidgets('a managed key is stored, read back and deleted', (_) async {
    await db.open();
    await db.values.put('k', 'secret value');
    await db.close();

    // Encrypted on disk, and opened again with the stored key.
    final file = File(await db.databasePath(null));
    expect(file.existsSync(), isTrue);
    expect(String.fromCharCodes(file.readAsBytesSync()), isNot(contains('secret value')));
    await db.open();
    expect(await db.values.get('k'), 'secret value');
    await db.close();

    // The old file cannot be opened once its key is gone.
    final copy = file.readAsBytesSync();
    await db.deleteDatabase();
    expect(file.existsSync(), isFalse);
    file.writeAsBytesSync(copy);
    await expectLater(db.open(), throwsA(isA<DataXException>()));
  });
  testWidgets('a stored key that is damaged for good counts as lost', (_) async {
    // Where the wrapped keys are files of the app; elsewhere the system keeps them.
    if (!Platform.isAndroid && !Platform.isWindows) return;
    await db.open();
    await db.values.put('k', 'v');
    await db.close();
    final noBackup = File(await db.databasePath(null)).parent.path;
    final keys = Directory('$noBackup${Platform.pathSeparator}data_x_keys').listSync().whereType<File>().toList();
    final good = [for (final k in keys) k.readAsBytesSync()];
    void write(List<int> Function(List<int> bytes) change) {
      for (final (i, k) in keys.indexed) {
        k.writeAsBytesSync(change([...good[i]]));
      }
    }

    try {
      for (final change in <List<int> Function(List<int>)>[
        (b) => b..[b.length - 5] ^= 0xff,
        (b) => b.sublist(0, 6),
        (b) => [],
      ]) {
        write(change);
        await expectLater(db.open(), throwsA(isA<KeyLostException>()));
      }
    } finally {
      write((b) => b);
    }
    // Nothing was replaced meanwhile.
    await db.open();
    expect(await db.values.get('k'), 'v');
  });
}

class _Database() extends DataXContext {
  this : super(name: 'key_storage_test', encryption: .managed, manageLifecycle: false);

  Box<String, dynamic> get values => box<String, dynamic>('b');

  @override
  DataXSchemas get schemas => const DataXSchemas();
}
