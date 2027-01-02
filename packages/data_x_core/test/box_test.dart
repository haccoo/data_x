import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late $DataX db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('dx_box');
    db = await $DataX.open('${dir.path}/t.dx');
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('put, get, delete with String keys', () async {
    final box = db.box<String, Object?>('settings');
    await box.put('theme', 'dark');
    box.putSync('volume', 0.5);
    await box.putAll({
      'list': [1, 2, 3],
      'map': {'a': 1},
    });

    expect(await box.get('theme'), 'dark');
    expect(box.getSync('volume'), 0.5);
    expect(box.getSync('list'), [1, 2, 3]);
    expect(box.getSync('map'), {'a': 1});
    expect(box.getSync('missing'), isNull);
    expect(box.lengthSync, 4);
    expect(box.containsKeySync('theme'), isTrue);
    expect(box.keysSync(), ['list', 'map', 'theme', 'volume']);
    expect(box.getByKeysSync(['theme', 'nope', 'volume']), {'theme': 'dark', 'volume': 0.5});

    expect(await box.delete('theme'), isTrue);
    expect(box.deleteSync('theme'), isFalse);
    expect(box.lengthSync, 3);
    box.putSync('extra', 1);
    expect(await box.deleteAll(['list', 'nope']), 1, reason: 'only existing keys count');
    expect(await box.deleteAll(), 3, reason: 'no keys: everything');
    expect(box.isEmptySync, isTrue);
  });

  test('int keys keep numeric order, ranges and paging', () {
    final box = db.box<int, String>('numbers');
    box.putAllSync({for (var i = -50; i <= 50; i++) i: 'n$i'});
    expect(box.keysSync(limit: 3), [-50, -49, -48]);
    expect(box.keysSync(reverse: true, limit: 2), [50, 49]);
    expect(box.keysSync(from: -1, to: 2), [-1, 0, 1, 2]);
    expect(box.keysSync(from: -1, to: 2, fromInclusive: false, toInclusive: false), [0, 1]);
    expect(box.valuesSync(from: 10, skip: 2, limit: 2), ['n12', 'n13']);
    expect(box.entriesSync(from: 49).map((e) => '${e.key}=${e.value}'), ['49=n49', '50=n50']);
    expect(box.deleteAllSync([1, 2, 1000]), 2);
  });

  test('large values go to overflow pages', () {
    final box = db.box<String, Uint8List>('blobs');
    final big = Uint8List.fromList(List.generate(200000, (i) => i % 251));
    box.putSync('big', big);
    expect(box.getSync('big'), big);
    expect(db.checkIntegrity().overflowPages, greaterThan(0));
  });

  test('custom codec', () {
    final box = db.box<int, Point>('points', codec: const PointCodec());
    box.putSync(1, const Point(3, 4));
    expect(box.getSync(1), const Point(3, 4));
  });

  test('stored nulls stay apart from missing keys', () {
    final box = db.box<String, dynamic>('nullable');
    box.putSync('none', null);
    expect(box.containsKeySync('none'), isTrue);
    expect(box.containsKeySync('missing'), isFalse);
    expect(box.getByKeysSync(['none', 'missing']), {'none': null});
  });

  test('values read from native memory stay intact after later reads', () {
    // A hand-written codec that keeps a view of its input gets a private copy.
    final raw = db.box<int, Uint8List>('raw', codec: const _ViewCodec());
    final bytes = db.box<int, Uint8List>('bytes');
    for (var i = 0; i < 50; i++) {
      raw.putSync(i, Uint8List.fromList(List.filled(40, i)));
      bytes.putSync(i, Uint8List.fromList(List.filled(40, i)));
    }
    final kept = [for (var i = 0; i < 50; i++) raw.getSync(i)!];
    final listed = raw.valuesSync();
    final dynamicBytes = bytes.getByKeysSync([for (var i = 0; i < 50; i++) i]);
    // Reuse the native output buffer many times over.
    for (var i = 0; i < 50; i++) {
      raw.getSync(49 - i);
      bytes.valuesSync(reverse: true);
    }
    for (var i = 0; i < 50; i++) {
      expect(kept[i], everyElement(i), reason: 'get $i');
      expect(listed[i], everyElement(i), reason: 'values $i');
      expect(dynamicBytes[i], everyElement(i), reason: 'getByKeys $i');
    }
  });

  test('a box name is bound to one type', () {
    db.box<String, int>('typed');
    expect(() => db.box<String, String>('typed'), throwsStateError);
    expect(() => db.box<double, int>('bad'), throwsArgumentError);
  });

  test('async writes keep program order and group commit', () async {
    final box = db.box<int, int>('order');
    final futures = [for (var i = 0; i < 500; i++) box.put(i % 10, i)];
    box.putSync(0, -1); // issued last: must win over every queued async put of key 0
    await Future.wait(futures);
    expect(box.getSync(0), -1);
    expect(box.getSync(9), 499);
    expect(db.stats().txnId, greaterThan(400));
  });

  test('small async writes commit at once; large or queued ones keep program order', () async {
    final box = db.box<int, int>('inline');
    final txn = db.stats().txnId;
    final f = box.put(1, 1);
    expect(db.stats().txnId, txn + 1, reason: 'committed before the first await');
    expect(box.getSync(1), 1);
    await f;

    // A large batch goes to the writer thread; writes behind it queue up there too.
    final big = box.putAll({for (var i = 0; i < 20000; i++) i: -i});
    final small = box.put(5, 5);
    expect(box.getSync(5), isNot(5), reason: 'queued behind the large batch');
    await Future.wait([big, small]);
    expect(box.getSync(5), 5, reason: 'issued last, applied last');
    expect(box.getSync(6), -6);
  });

  test('a failing inline write fails its future, not the caller', () async {
    final box = db.box<String, int>('fail');
    await db.close();
    final f = box.put('x', 1);
    await expectLater(f, throwsA(isA<DataXException>()));
    db = await $DataX.open('${dir.path}/t.dx');
  });

  test('a write never blocks this thread while another isolate holds the writer', () async {
    final box = db.box<String, int>('busy');
    await box.put('k', 0);
    final ready = ReceivePort();
    final holder = Isolate.run(_holdWriter('${dir.path}/t.dx', ready.sendPort));
    await ready.first; // the other isolate holds the writer slot now

    final sw = Stopwatch()..start();
    final f = box.put('k', 1);
    final syncPart = sw.elapsedMilliseconds;
    expect(syncPart, lessThan(50), reason: 'put() must hand off instead of waiting');
    expect(box.getSync('k'), 0, reason: 'not committed yet');
    await f;
    expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(200), reason: 'it waited off-thread');
    expect(await holder, 7);
    expect(box.getSync('k'), 1);
    expect(box.getSync('other'), 7);
  });

  test('transactions commit together or roll back', () async {
    final a = db.box<String, int>('a');
    final b = db.box<String, int>('b');
    await db.write(() async {
      await a.put('x', 1);
      b.putSync('y', 2);
      expect(a.getSync('x'), 1, reason: 'reads see the transaction');
    });
    expect((a.getSync('x'), b.getSync('y')), (1, 2));

    await expectLater(
      db.write(() async {
        await a.put('x', 100);
        throw StateError('boom');
      }),
      throwsStateError,
    );
    expect(a.getSync('x'), 1);

    expect(() => db.writeSync(() => b.putSync('y', 3)), returnsNormally);
    expect(b.getSync('y'), 3);
    expect(
      () => db.writeSync(() {
        b.putSync('y', 4);
        throw ArgumentError('no');
      }),
      throwsArgumentError,
    );
    expect(b.getSync('y'), 3);
  });

  test('blocking writes during an async transaction are refused, async writes wait', () async {
    final box = db.box<String, int>('guard');
    final started = Completer<void>();
    final release = Completer<void>();
    final txn = db.write(() async {
      box.putSync('in', 1);
      started.complete();
      await release.future;
    });
    await started.future;
    expect(() => box.putSync('out', 1), throwsStateError);
    final later = box.put('later', 2); // queued on the writer thread
    final secondTxn = db.write(() => box.putSync('second', 3)); // queued in Dart
    release.complete();
    await txn;
    await later;
    await secondTxn;
    expect(box.keysSync(), ['in', 'later', 'second']);
  });

  test('reads within one event-loop turn share a snapshot', () async {
    final box = db.box<String, int>('snap');
    box.putSync('k', 1);
    expect(box.getSync('k'), 1);
    box.putSync('k', 2); // own sync writes are visible immediately
    expect(box.getSync('k'), 2);
  });

  test('checkpoint(wait: false) during a write happens after it', () async {
    final wal = File('${dir.path}/t.dx-wal');
    final box = db.box<String, int>('later');
    final go = Completer<void>();
    final write = db.write(() async {
      await box.put('a', 1);
      expect(() => db.checkpoint(wait: false), throwsStateError, reason: 'inside the transaction');
      await go.future;
    });
    await pumpEventQueue();
    expect(db.checkpoint, throwsStateError, reason: 'would wait for ever');
    expect(db.checkpoint(wait: false), isFalse);
    go.complete();
    await write;
    for (var i = 0; i < 500 && wal.lengthSync() > 48; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(wal.lengthSync(), 48);
    expect(box.getSync('a'), 1);
  });

  test('compact shrinks the file and keeps the data', () async {
    final path = '${dir.path}/t.dx';
    final box = db.box<int, Uint8List>('blobs');
    box.putAllSync({for (var i = 0; i < 400; i++) i: Uint8List(3000)..fillRange(0, 3000, i % 251)});
    box.deleteAllSync([
      for (var i = 0; i < 400; i++)
        if (i % 4 != 0) i,
    ]);
    db.checkpoint();
    final before = File(path).lengthSync();

    final queued = box.put(1000, Uint8List.fromList([1, 2, 3]));
    final report = await db.compact();
    await queued;
    expect(report.pagesAfter, lessThan(report.pagesBefore));
    expect(File(path).lengthSync(), report.pagesAfter * 16384);
    expect(File(path).lengthSync(), lessThan(before ~/ 2));
    expect(report.bytesFreed, before - File(path).lengthSync());
    expect(db.stats().freePages, 0);
    expect(db.checkIntegrity().freePages, 0);
    expect('$report', contains('bytesFreed: ${report.bytesFreed}'));
    expect('${db.stats()}', startsWith('DataXStats(pageCount: ${report.pagesAfter}, freePages: 0,'));
    expect('${db.checkIntegrity()}', startsWith('IntegrityReport(pages: ${report.pagesAfter}, '));

    // Writes queued after the compaction run behind it.
    final later = box.put(1001, Uint8List(1));
    expect(db.compactSync().pagesAfter, greaterThanOrEqualTo(report.pagesAfter));
    await later;
    expect(box.lengthSync, 102);
    expect(box.getSync(1000), [1, 2, 3]);
    expect(() => db.writeSync(db.compactSync), throwsStateError);

    await db.close();
    db = await $DataX.open(path);
    final reopened = db.box<int, Uint8List>('blobs');
    expect(reopened.lengthSync, 102);
    for (var i = 0; i < 400; i += 4) {
      expect(reopened.getSync(i)!.every((b) => b == i % 251), isTrue);
    }
  });

  test('watch and watchKey', () async {
    final box = db.box<String, int>('watched');
    final values = <int?>[];
    final sub = box.watchKey('k', fireImmediately: true).listen(values.add);
    var events = 0;
    final sub2 = box.watch().listen((_) => events++);
    await Future<void>.delayed(Duration.zero);
    await box.put('k', 1);
    await box.put('other', 5);
    box.putSync('k', 2);
    await db.write(() => box.putSync('k', 3));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();
    await sub2.cancel();
    expect(values, [null, 1, 2, 3]);
    expect(events, 4);
  });

  test('data survives reopen; isolates share the engine', () async {
    final box = db.box<String, String>('persist');
    await box.put('k', 'v');
    await db.close();
    db = $DataX.openSync('${dir.path}/t.dx');
    expect(db.box<String, String>('persist').getSync('k'), 'v');
  });

  test('encrypted database', () async {
    final path = '${dir.path}/enc.dx';
    final key = Uint8List.fromList(List.generate(32, (i) => i));
    final enc = await $DataX.open(path, key: EncryptionKey.raw(key));
    await enc.box<String, String>('secrets').put('token', 'TOP-SECRET-VALUE');
    await enc.close();
    expect(String.fromCharCodes(File(path).readAsBytesSync()).contains('TOP-SECRET'), isFalse);

    await expectLater($DataX.open(path), throwsA(isA<KeyRequiredException>()));
    await expectLater($DataX.open(path, key: EncryptionKey.raw(Uint8List(32))), throwsA(isA<WrongKeyException>()));
    final again = await $DataX.open(path, key: EncryptionKey.raw(key));
    expect(again.box<String, String>('secrets').getSync('token'), 'TOP-SECRET-VALUE');
    await again.close();

    final pass = await $DataX.open('${dir.path}/pass.dx', key: const EncryptionKey.passphrase('correct horse'));
    await pass.box<int, int>('x').put(1, 1);
    await pass.close();
    await expectLater(
      $DataX.open('${dir.path}/pass.dx', key: const EncryptionKey.passphrase('wrong')),
      throwsA(isA<WrongKeyException>()),
    );
  });
}

final class const Point(final int x, final int y) {
  @override
  bool operator ==(Object other) => other is Point && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

final class const PointCodec() implements DataXCodec<Point> {
  @override
  void encode(Point value, BytesWriter w) => w
    ..zigzag(value.x)
    ..zigzag(value.y);

  @override
  Point decode(BytesReader r) => Point(r.zigzag(), r.zigzag());
}

/// Keeps a view of its input instead of copying it.
final class const _ViewCodec() implements DataXCodec<Uint8List> {
  @override
  void encode(Uint8List value, BytesWriter w) {
    w.u32(value.length);
    w.bytes(value);
  }

  @override
  Uint8List decode(BytesReader r) => r.view(r.u32());
}

/// Opens [path] in another isolate and holds its writer slot for 300 ms.
Future<int> Function() _holdWriter(String path, SendPort ready) => () async {
  final other = await $DataX.open(path);
  final box = other.box<String, int>('busy');
  other.writeSync(() {
    box.putSync('other', 7);
    ready.send(true);
    sleep(const Duration(milliseconds: 300));
  });
  final v = box.getSync('other')!;
  await other.close();
  return v;
};
