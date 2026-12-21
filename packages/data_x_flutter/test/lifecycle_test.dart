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
    await box.put('a', 1);

    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleMemoryPressure();
    expect(box.getSync('a'), 1);

    DataXLifecycle.detach(db);
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
