import 'dart:io';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('lifecycle events checkpoint and trim managed databases', () async {
    final dir = Directory.systemTemp.createTempSync('dx_flutter');
    final db = (await DataX.open('${dir.path}/f.dx')).manageLifecycle();
    final box = db.box<String, int>('counters');
    for (var i = 0; i < 100; i++) {
      await box.put('a', i);
    }
    final wal = File('${dir.path}/f.dx-wal');
    expect(wal.lengthSync(), greaterThan(1 << 20));

    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleMemoryPressure();
    expect(wal.lengthSync(), lessThan(100), reason: 'device backups count it');
    expect(box.getSync('a'), 99);

    DataXLifecycle.detach(db);
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
