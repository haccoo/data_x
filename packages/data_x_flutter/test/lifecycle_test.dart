import 'dart:async';
import 'dart:io';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('lifecycle events checkpoint and trim managed databases', () async {
    final dir = Directory.systemTemp.createTempSync('dx_flutter');
    final db = _Database(dir.path);
    await db.open();
    final box = db.counters;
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

    // A write that is still running: the checkpoint follows it.
    final go = Completer<void>();
    final write = db.write(() async {
      await box.put('a', 100);
      await go.future;
    });
    await pumpEventQueue();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    go.complete();
    await write;
    for (var i = 0; i < 500 && wal.lengthSync() > 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(wal.lengthSync(), lessThan(100), reason: 'not skipped for good');
    expect(box.getSync('a'), 100);

    await db.close();
    dir.deleteSync(recursive: true);
  });
}

class _Database(String directory) extends DataXContext {
  this : super(name: 'f', directory: directory);

  Box<String, int> get counters => box<String, int>('counters');

  @override
  DataXSchemas get schemas => const DataXSchemas();
}
