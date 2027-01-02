import 'dart:io';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

import 'support/database.dart';

/// `open()` and `close()` called several times or at the same time.
void main() {
  late Directory dir;
  late TestDatabase db;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dx_open');
    db = TestDatabase(dir.path);
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  void deleteFiles() {
    for (final f in dir.listSync().whereType<File>()) {
      f.deleteSync();
    }
  }

  test('opens at the same time share one connection, and close() really closes it', () async {
    final first = db.open(), second = db.open();
    await first;
    final opened = $dxOf(db);
    await second;
    expect(identical($dxOf(db), opened), isTrue);
    db.settings.putSync('k', 'old');
    await db.close();
    expect(opened.isClosed, isTrue);

    // A connection left open would keep serving the deleted file.
    deleteFiles();
    await db.open();
    expect(db.settings.getSync('k'), isNull);
    db.settings.putSync('k', 'new');
    await db.close();
    expect(File(db.pathIn(dir.path)).existsSync(), isTrue);
    await db.open();
    expect(db.settings.getSync('k'), 'new');
  });

  test('opening an open database does nothing', () async {
    await db.open();
    final opened = $dxOf(db);
    await db.open();
    await db.open(directory: dir.path);
    db.openSync();
    expect(identical($dxOf(db), opened), isTrue);
    await expectLater(db.open(directory: '${dir.path}/other'), throwsStateError);
    expect(() => db.openSync(directory: '${dir.path}/other'), throwsStateError);
    expect(identical($dxOf(db), opened), isTrue);
  });

  test('maintenance stays valid when the database is opened again', () async {
    final maintenance = db.maintenance;
    expect(maintenance.stats, throwsStateError, reason: 'not open yet');
    await db.open();
    await db.settings.putAll({for (var i = 0; i < 2000; i++) 'k$i': 'x' * 500});
    await db.settings.deleteAll();
    expect(maintenance.path, db.pathIn(dir.path));
    expect(maintenance.stats().walFrames, greaterThan(0));
    expect(maintenance.checkpoint(), isTrue);
    expect(maintenance.stats().walFrames, 0);
    await db.close();
    expect(maintenance.checkIntegrity, throwsStateError);
    await db.open();
    expect((await maintenance.compact()).bytesFreed, greaterThan(500000));
    expect(maintenance.compactSync().bytesFreed, 0);
    maintenance.releaseMemory();
    expect(maintenance.checkIntegrity().pages, greaterThan(0));
  });

  test('a failed open fails for everyone who waited, and the next one tries again', () async {
    final sub = Directory('${dir.path}/later');
    final late = TestDatabase(sub.path);
    final opens = [late.open(), late.open()];
    for (final o in opens) {
      await expectLater(o, throwsA(isA<DataXException>()));
    }
    expect(late.isOpen, isFalse);
    sub.createSync();
    await late.open();
    expect(late.isOpen, isTrue);
    await late.close();
  });

  test('close() waits for a running open', () async {
    final opening = db.open();
    final closing = db.close();
    expect(db.openSync, throwsStateError, reason: 'neither open nor closed yet');
    await closing;
    await opening;
    expect(db.isOpen, isFalse);
    expect(() => db.settings, throwsStateError);
    db.openSync();
    expect(db.isOpen, isTrue);
  });

  test('open() after close() opens again, without waiting in between', () async {
    await db.open();
    final before = $dxOf(db);
    db.settings.putSync('k', 1);
    final closing = db.close();
    final opening = db.open();
    final again = db.close(), last = db.open();
    await Future.wait([closing, opening, again, last]);
    expect(before.isClosed, isTrue);
    expect(db.isOpen, isTrue);
    expect(db.settings.getSync('k'), 1);
  });

  test('onUpgrade may call open(), not close()', () async {
    await db.open();
    await db.close();
    Object? closeError;
    db = TestDatabase(
      dir.path,
      schemaVersion: 2,
      upgrade: (db, _, _) async {
        await db.open();
        try {
          await db.close();
        } catch (e) {
          closeError = e;
        }
        await db.settings.put('upgraded', true);
      },
    );
    await db.open().timeout(const Duration(seconds: 10));
    expect(closeError, isStateError);
    expect(db.settings.getSync('upgraded'), isTrue);
  });
}
