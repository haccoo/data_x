import 'dart:io';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

/// What an app's unit test looks like: no binding, no platform.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dx_plain');
    DataXFlutter.useTestStorage(dir.path);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  for (final encryption in [null, Encryption.managed]) {
    test('open() works with encryption: $encryption', () async {
      final db = _Database(encryption: encryption);
      await db.open();
      await db.settings.put('k', 'v');
      await db.close();
      await db.open();
      expect(db.settings.getSync('k'), 'v');
      await db.close();
      await db.deleteDatabase();
      await db.open();
      expect(db.settings.getSync('k'), isNull);
      await db.close();
    });
  }

  test('onWalRecovery() is called after damage in the WAL', () async {
    final db = _Database(encryption: .managed);
    await db.open();
    await db.settings.put('k', '0');
    await db.close();
    final file = File('${dir.path}/no_backup/app.dx'), wal = File('${file.path}-wal');
    final main = file.readAsBytesSync();
    await db.open();
    for (var i = 1; i <= 10; i++) {
      await db.settings.put('k', '$i');
    }
    final bytes = wal.readAsBytesSync();
    await db.close();
    file.writeAsBytesSync(main);
    wal.writeAsBytesSync(bytes..fillRange(bytes.length ~/ 2, bytes.length ~/ 2 + 20000, 0));
    expect(db.reports, isEmpty);

    await db.open();
    final report = db.reports.single;
    expect(report.lostCommits, 10 - int.parse(db.settings.getSync('k')!));
    expect((await db.damagedFiles()).single.path, report.original);
    await db.close();
  });
}

class _Database({super.encryption}) extends DataXContext {
  this : super(name: 'app');

  final List<WalRecoveryReport> reports = [];

  Box<String, String> get settings => box<String, String>('settings');

  @override
  void onWalRecovery(WalRecoveryReport report) => reports.add(report);

  @override
  DataXSchemas get schemas => const DataXSchemas();
}
