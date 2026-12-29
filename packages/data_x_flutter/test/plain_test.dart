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
}

class _Database({super.encryption}) extends DataXContext {
  this : super(name: 'app');

  Box<String, String> get settings => box<String, String>('settings');

  @override
  DataXSchemas get schemas => const DataXSchemas();
}
