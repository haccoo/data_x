// A disk that stops syncing: the WAL's descriptor is pointed at /dev/null, where
// writes succeed and fsync fails.
@TestOn('mac-os || linux')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:data_x_core/data_x_core.dart';
import 'package:data_x_core/src/data_x.dart' show DataXChange;
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

import 'support/database.dart';

final _process = DynamicLibrary.process();
final _open = _process.lookupFunction<Int32 Function(Pointer<Utf8>, Int32), int Function(Pointer<Utf8>, int)>('open');
final _dup2 = _process.lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>('dup2');

int _walDescriptor(String path) {
  if (Platform.isLinux) {
    return Directory('/proc/self/fd')
        .listSync(followLinks: false)
        .whereType<Link>()
        .where((l) {
          try {
            return l.targetSync().endsWith(path);
          } on FileSystemException {
            return false;
          }
        })
        .map((l) => int.parse(l.uri.pathSegments.last))
        .single;
  }
  final lines = (Process.runSync('lsof', ['-p', '$pid', '-Ffn']).stdout as String).split('\n');
  return int.parse(lines[lines.indexWhere((l) => l.startsWith('n') && l.endsWith(path)) - 1].substring(1));
}

void main() {
  for (final full in [true, false]) {
    test(
      'a failed fsync is reported, and what was committed is announced (${full ? '' : 'one write '}.full)',
      () async {
        final dir = Directory.systemTemp.createTempSync('dx_sync');
        final db = TestDatabase(dir.path, durability: full ? .full : .normal);
        await db.open();
        final changes = <DataXChange>[];
        $dxOf(db).changes.listen(changes.add);
        final counts = <int>[];
        db.users.query().watch().listen((l) => counts.add(l.length));
        const user = User(email: 'a@x.io', name: 'a');

        final wal = _walDescriptor('${dir.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}/test.dx-wal');
        using((arena) => expect(_dup2(_open('/dev/null'.toNativeUtf8(allocator: arena), 2), wal), wal));
        await expectLater(
          full ? db.users.put(user) : db.write(() => db.users.put(user), durability: .full),
          throwsA(isA<DataXError>()),
        );
        await pumpEventQueue();
        expect(db.users.query().countSync(), 1, reason: 'committed, only not durable');
        expect(changes.map((c) => c.collection), ['User']);
        expect(counts.last, 1);

        // Not called damage: nothing is wrong with the file.
        await expectLater(
          db.users.put(const User(email: 'b@x.io', name: 'b')),
          throwsA(isA<DataXError>().having((e) => e.message, 'message', contains('close and reopen'))),
        );
        await db.close();
        dir.deleteSync(recursive: true);
      },
    );
  }
}
