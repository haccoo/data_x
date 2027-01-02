import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../errors.dart';
import '../ffi/bindings.g.dart' as dx;
import '../version.dart';

/// How committed writes reach stable storage. Both modes write through the WAL
/// and never corrupt the database; they differ only in what a power loss can take.
enum Durability {
  /// Default. The WAL is synced at checkpoints and on close, not on every
  /// commit. An app crash loses nothing; an OS crash or power loss may drop the
  /// newest commits (never corrupts). The usual choice of mobile databases.
  normal,

  /// The WAL is synced on every commit: nothing committed is lost, even on
  /// power loss.
  ///
  /// **Slow for small commits:** each commit waits for the drive to flush its
  /// cache (F_FULLFSYNC on Apple, about 4 ms; fsync elsewhere), so awaiting
  /// commits one by one is about 10× slower than [normal]. Concurrent commits
  /// share one sync (group commit), and batching writes in one `write()` costs
  /// a single sync. Use it only for data that must survive a power cut.
  full,
}

/// Engine statistics.
final class DataXStats(
  final int pageCount,
  final int freePages,
  final int walFrames,
  final int cachedPages,
  final int txnId,
) {
  @override
  String toString() =>
      'DataXStats(pageCount: $pageCount, freePages: $freePages, walFrames: $walFrames, '
      'cachedPages: $cachedPages, txnId: $txnId)';
}

/// See `WalRecoveryReport`.
typedef WalRecovery = ({int lostCommits, String? original});

/// Result of [DataX.compact]: the file's size in 16 KiB pages before and after.
final class CompactionReport(final int pagesBefore, final int pagesAfter) {
  /// Bytes the file shrank by.
  int get bytesFreed => (pagesBefore - pagesAfter) * 16384;

  @override
  String toString() => 'CompactionReport(pagesBefore: $pagesBefore, pagesAfter: $pagesAfter, bytesFreed: $bytesFreed)';
}

/// Result of a full integrity check.
final class IntegrityReport(
  final int pages,
  final int treePages,
  final int overflowPages,
  final int freePages,
  final int collections,
  final int records,
) {
  @override
  String toString() =>
      'IntegrityReport(pages: $pages, treePages: $treePages, overflowPages: $overflowPages, '
      'freePages: $freePages, collections: $collections, records: $records)';
}

String _lastError() {
  final p = dx.dx_last_error();
  return p == nullptr ? 'unknown error' : p.cast<Utf8>().toDartString();
}

/// Throws the matching [DataXException] for a negative status.
int check(int rc) {
  if (rc < 0) throw DataXException.fromCode(rc, _lastError());
  return rc;
}

typedef _DoneNative = Void Function(Int64, Int32, Pointer<Uint8>, Size, Uint64, Uint64);

/// A committed write batch: one little-endian u64 per op, and the transaction
/// ids before and after the commit (equal when nothing changed). With [unsynced]
/// the batch was committed, and readers see it, but its fsync failed: it may not
/// survive a power loss, and [results] is empty.
typedef WriteResult = ({Uint8List results, int baseTxn, int txn, DataXException? unsynced});

final _closeFinalizer = NativeFinalizer(
  Native.addressOf<NativeFunction<Void Function(Pointer<dx.DxDatabase>)>>(dx.dx_close).cast(),
);

/// Key material for [NativeDatabase.open].
sealed class EncryptionKey {
  const EncryptionKey();

  /// 32 random bytes (e.g. from secure key storage).
  const factory EncryptionKey.raw(Uint8List bytes) = _RawKey;

  /// A passphrase stretched with Argon2id (slow by design: open asynchronously).
  const factory EncryptionKey.passphrase(String passphrase) = _Passphrase;

  bool get isPassphrase => this is _Passphrase;
}

final class const _RawKey(final Uint8List bytes) extends EncryptionKey;

final class const _Passphrase(final String passphrase) extends EncryptionKey;

/// One `dx_open` handle, used from the isolate that created the wrapper (the
/// pointer itself is process-wide and may be wrapped again in other isolates).
final class NativeDatabase._(final Pointer<dx.DxDatabase> _handle) implements Finalizable {
  bool _closed = false;

  /// Reused native scratch memory for arguments that cannot be passed zero-copy.
  Pointer<Uint8> _scratch = nullptr;
  int _scratchCap = 0;
  final Pointer<Pointer<Uint8>> _outPtr = calloc<Pointer<Uint8>>();
  final Pointer<Size> _outLen = calloc<Size>();
  final Pointer<Uint64> _count = calloc<Uint64>();
  final Pointer<Uint64> _txnIds = calloc<Uint64>(2);
  final Pointer<dx.DxBound> _bounds = calloc<dx.DxBound>(2);
  final Map<String, (Pointer<Uint8>, int)> _names = {};

  NativeCallable<_DoneNative>? _callable;
  final Map<int, Completer<WriteResult>> _pending = {};
  int _nextRequest = 0;

  this {
    _closeFinalizer.attach(this, _handle.cast(), detach: this);
  }

  /// Opens (or creates) the database at [path]. Blocking; Argon2id key derivation
  /// takes tens of milliseconds, so prefer [openAddress] in a helper isolate.
  static NativeDatabase open(
    String path, {
    bool create = true,
    Durability durability = .normal,
    EncryptionKey? key,
    int cachePages = 0,
    int checkpointFrames = 0,
  }) => NativeDatabase.fromAddress(
    openAddress(
      path,
      create: create,
      durability: durability,
      key: key,
      cachePages: cachePages,
      checkpointFrames: checkpointFrames,
    ),
  );

  /// Engine version (from the loaded native library).
  static String get engineVersion => dx.dx_version().cast<Utf8>().toDartString();

  static bool _versionChecked = false;

  /// The Dart codec and the engine's file format/ABI evolve together: refuse a
  /// mismatched engine instead of corrupting data.
  static void _checkEngineVersion() {
    if (_versionChecked) return;
    final engine = engineVersion;
    if (engine != dataXVersion) {
      throw StateError('data_x engine $engine does not match data_x_core $dataXVersion; rebuild the native assets.');
    }
    _versionChecked = true;
  }

  /// Like [open] but returns the raw handle address (sendable between isolates).
  static int openAddress(
    String path, {
    bool create = true,
    Durability durability = .normal,
    EncryptionKey? key,
    int cachePages = 0,
    int checkpointFrames = 0,
  }) => using((arena) {
    final out = arena<Pointer<dx.DxDatabase>>();
    _withOptions(
      arena,
      key,
      create: create,
      durability: durability,
      cachePages: cachePages,
      checkpointFrames: checkpointFrames,
      (opts) => dx.dx_open(path.toNativeUtf8(allocator: arena).cast(), opts, out),
    );
    return out.value.address;
  });

  /// Checks the status of [call], made with these options in native memory.
  static void _withOptions(
    Arena arena,
    EncryptionKey? key,
    int Function(Pointer<dx.DxOpenOptions> options) call, {
    bool create = false,
    Durability durability = .normal,
    int cachePages = 0,
    int checkpointFrames = 0,
  }) {
    _checkEngineVersion();
    final opts = arena<dx.DxOpenOptions>();
    final keyBytes = switch (key) {
      null => null,
      _RawKey(:final bytes) => bytes,
      _Passphrase(:final passphrase) => const Utf8Encoder().convert(passphrase),
    };
    final keyPtr = keyBytes == null ? nullptr : arena<Uint8>(keyBytes.length);
    if (keyBytes != null) keyPtr.asTypedList(keyBytes.length).setAll(0, keyBytes);
    opts.ref
      ..create = create ? 1 : 0
      ..durability = durability == .full ? 1 : 0
      ..key_kind = switch (key) {
        null => dx.DX_KEY_NONE,
        _RawKey() => dx.DX_KEY_RAW,
        _Passphrase() => dx.DX_KEY_PASSPHRASE,
      }
      ..cache_pages = cachePages
      ..checkpoint_frames = checkpointFrames
      ..key = keyPtr
      ..key_len = keyBytes?.length ?? 0;
    final rc = call(opts);
    if (keyBytes != null) keyPtr.asTypedList(keyBytes.length).fillRange(0, keyBytes.length, 0);
    check(rc);
  }

  /// Puts the closed database [source] in the place of the closed database
  /// [path] in one step; the old one stays as [keep]. Throws a
  /// [DatabaseLockedException] while [path] is open anywhere.
  static void replace(String path, String source, EncryptionKey? key, {String? keep}) => using((arena) {
    Pointer<Char> native(String s) => s.toNativeUtf8(allocator: arena).cast();
    _withOptions(
      arena,
      key,
      (opts) => dx.dx_replace(native(path), native(source), opts, keep == null ? nullptr : native(keep)),
    );
  });

  /// Renames the closed database [path] and its WAL to [target].
  static void setAside(String path, String target) => using((arena) {
    Pointer<Char> native(String s) => s.toNativeUtf8(allocator: arena).cast();
    check(dx.dx_set_aside(native(path), native(target)));
  });

  /// Writes every readable record of the closed database [path] into the new
  /// database [target]; how many of each collection were saved and lost, and
  /// whether collections may be missing.
  static ({Map<String, ({int recovered, int lost})> collections, bool missing}) repair(
    String path,
    String target,
    EncryptionKey? key,
  ) => using((arena) {
    Pointer<Char> native(String s) => s.toNativeUtf8(allocator: arena).cast();
    final out = arena<Pointer<Uint8>>(), len = arena<Size>();
    _withOptions(arena, key, (opts) => dx.dx_repair(native(path), native(target), opts, out, len));
    final bytes = Uint8List.fromList(out.value.asTypedList(len.value));
    dx.dx_free(out.value, len.value);
    final view = ByteData.sublistView(bytes);
    final collections = <String, ({int recovered, int lost})>{};
    var p = 5;
    for (var n = view.getUint32(1, Endian.little); n > 0; n--) {
      final end = p + 21 + view.getUint32(p + 17, Endian.little);
      collections[utf8.decode(Uint8List.sublistView(bytes, p + 21, end))] = (
        recovered: view.getUint64(p + 1, Endian.little),
        lost: view.getUint64(p + 9, Endian.little),
      );
      p = end;
    }
    return (collections: collections, missing: bytes[0] != 0);
  });

  /// What opening had to do about a WAL with damage in it; only the first call (of
  /// all handles) gets it.
  WalRecovery? takeWalRecovery() => using((arena) {
    final out = arena<Pointer<Uint8>>(), len = arena<Size>();
    check(dx.dx_take_wal_recovery(_db, out, len));
    if (len.value == 0) return null;
    final bytes = Uint8List.fromList(out.value.asTypedList(len.value));
    dx.dx_free(out.value, len.value);
    return (
      lostCommits: ByteData.sublistView(bytes).getUint64(0, Endian.little),
      original: bytes.length == 8 ? null : utf8.decode(Uint8List.sublistView(bytes, 8), allowMalformed: true),
    );
  });

  /// Address of another handle to this engine, for [backupAndClose] on another
  /// isolate.
  int cloneAddress() => using((arena) {
    final out = arena<Pointer<dx.DxDatabase>>();
    check(dx.dx_clone(_db, out));
    return out.value.address;
  });

  /// Writes a backup to [path] through the handle at [address] and closes that
  /// handle. Blocks the calling thread.
  static void backupAndClose(int address, String path) => using((arena) {
    final db = Pointer<dx.DxDatabase>.fromAddress(address);
    try {
      check(dx.dx_backup(db, path.toNativeUtf8(allocator: arena).cast()));
    } finally {
      dx.dx_close(db);
    }
  });

  static NativeDatabase fromAddress(int address) => NativeDatabase._(Pointer.fromAddress(address));

  bool get isClosed => _closed;

  Pointer<dx.DxDatabase> get _db {
    if (_closed) throw DatabaseClosedException(-19, 'database is closed');
    return _handle;
  }

  /// UTF-8 collection name in native memory (cached for the handle's lifetime).
  (Pointer<Uint8>, int) name(String collection) => _names[collection] ??= () {
    final utf = collection.toNativeUtf8(allocator: malloc);
    return (utf.cast<Uint8>(), utf.length);
  }();

  Pointer<Uint8> _scratchFor(int n) {
    if (n > _scratchCap) {
      if (_scratch != nullptr) malloc.free(_scratch);
      _scratchCap = n < 4096 ? 4096 : n * 2;
      _scratch = malloc<Uint8>(_scratchCap);
    }
    return _scratch;
  }

  /// Copies [bytes] into scratch memory (valid until the next scratch use).
  Pointer<Uint8> copyIn(Uint8List bytes, [int offset = 0]) {
    final p = _scratchFor(offset + bytes.length);
    (p + offset).asTypedList(bytes.length).setAll(0, bytes);
    return p + offset;
  }

  NativeTxn begin({required bool write}) {
    final out = _outPtr.cast<Pointer<dx.DxTxn>>();
    check(dx.dx_txn_begin(_db, write ? 1 : 0, out));
    return NativeTxn._(this, out.value, write);
  }

  /// Runs a packed write batch as its own transaction on this thread, but only
  /// when that cannot block it (Normal durability, no async batch in flight,
  /// writer slot free; see `dx_write_now`). Null when it would have to wait:
  /// use [writeAsync] then.
  WriteResult? writeNow(Uint8List ops) {
    final rc = check(dx.dx_write_now(_db, copyIn(ops), ops.length, _outPtr, _outLen, _txnIds, _txnIds + 1));
    if (rc == dx.DX_BUSY) return null;
    final len = _outLen.value;
    return (
      results: len == 0 ? Uint8List(0) : Uint8List.fromList(_outPtr.value.asTypedList(len)),
      baseTxn: _txnIds[0],
      txn: _txnIds[1],
      unsynced: null,
    );
  }

  /// Runs a packed write batch as its own transaction on the engine's writer
  /// thread (group commit). Completes once the data is durable; with [sync] it
  /// is fsynced first even with `normal` durability, together with everything
  /// committed before it.
  Future<WriteResult> writeAsync(Uint8List ops, {bool sync = false}) {
    final db = _db;
    final callable = _callable ??= NativeCallable<_DoneNative>.listener(_onDone);
    final id = _nextRequest++;
    final completer = Completer<WriteResult>();
    _pending[id] = completer;
    callable.keepIsolateAlive = true;
    final rc = dx.dx_write_async(db, copyIn(ops), ops.length, sync ? 1 : 0, id, callable.nativeFunction);
    if (rc < 0) {
      _pending.remove(id);
      callable.keepIsolateAlive = _pending.isNotEmpty;
      check(rc);
    }
    return completer.future;
  }

  void _onDone(int id, int status, Pointer<Uint8> ptr, int len, int baseTxn, int txn) {
    final data = len == 0 ? Uint8List(0) : Uint8List.fromList(ptr.asTypedList(len));
    dx.dx_free(ptr, len);
    final completer = _pending.remove(id);
    _callable?.keepIsolateAlive = _pending.isNotEmpty;
    if (completer == null) return;
    if (status == dx.DX_OK) {
      completer.complete((results: data, baseTxn: baseTxn, txn: txn, unsynced: null));
      return;
    }
    final error = DataXException.fromCode(status, utf8.decode(data, allowMalformed: true));
    if (baseTxn != txn) {
      completer.complete((results: Uint8List(0), baseTxn: baseTxn, txn: txn, unsynced: error));
    } else {
      completer.completeError(error);
    }
  }

  /// Number of async batches still in flight.
  int get pendingWrites => _pending.length;

  /// Waits until every async batch issued so far has completed.
  Future<void> drain() async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.values.map((c) => c.future.then((_) {}, onError: (_) {})));
    }
  }

  DataXStats stats() => using((arena) {
    final s = arena<dx.DxStats>();
    check(dx.dx_stats(_db, s));
    final r = s.ref;
    return DataXStats(r.page_count, r.free_pages, r.wal_frames, r.cached_pages, r.txn_id);
  });

  /// Copies the WAL into the main file. Returns false when skipped because
  /// readers were active (only possible with `wait: false`).
  bool checkpoint({bool wait = true}) => using((arena) {
    final done = arena<Uint8>();
    check(dx.dx_checkpoint(_db, wait ? 1 : 0, done));
    return done.value != 0;
  });

  void sync() => check(dx.dx_sync(_db));

  /// How often the WAL was fsynced since opening (tests).
  int get walSyncs {
    check(dx.dx_wal_syncs(_db, _txnIds));
    return _txnIds.value;
  }

  /// Process-wide address of the handle (for [compactAt] on another isolate).
  int get address => _db.address;

  CompactionReport compact() => compactAt(_db.address);

  /// Compacts through a handle created elsewhere (blocks the calling thread).
  static CompactionReport compactAt(int address) => using((arena) {
    final out = arena<dx.DxCompaction>();
    check(dx.dx_compact(Pointer.fromAddress(address), out));
    return CompactionReport(out.ref.pages_before, out.ref.pages_after);
  });

  void releaseMemory() => check(dx.dx_release_memory(_db));

  IntegrityReport checkIntegrity() => using((arena) {
    final r = arena<dx.DxIntegrity>();
    check(dx.dx_check_integrity(_db, r));
    final v = r.ref;
    return IntegrityReport(v.pages, v.tree_pages, v.overflow_pages, v.free_pages, v.collections, v.records);
  });

  /// Releases the handle once pending async writes have completed.
  Future<void> close() async {
    if (_closed) return;
    await drain();
    closeSync();
  }

  /// Releases the handle now. Must not be called with async writes in flight.
  void closeSync() {
    if (_closed) return;
    if (_pending.isNotEmpty) {
      throw StateError('data_x: ${_pending.length} async writes are still pending; use close()');
    }
    _closed = true;
    _closeFinalizer.detach(this);
    dx.dx_close(_handle);
    _callable?.close();
    _callable = null;
    for (final (p, _) in _names.values) {
      malloc.free(p);
    }
    _names.clear();
    if (_scratch != nullptr) malloc.free(_scratch);
    _scratch = nullptr;
    calloc
      ..free(_outPtr)
      ..free(_outLen)
      ..free(_count)
      ..free(_txnIds)
      ..free(_bounds);
  }
}

/// A scan bound: [key] with [inclusive], or unbounded when [key] is null.
final class const Bound(final Uint8List? key, {final bool inclusive = true}) {
  static const unbounded = Bound(null);

  /// Lower bound at the first index key with type tag [tag] (generated code).
  static Bound tagStart(int tag) => Bound(Uint8List.fromList([tag]));

  /// Upper bound after the last index key with type tag [tag] (generated code).
  static Bound tagEnd(int tag) => Bound(Uint8List.fromList([tag + 1]), inclusive: false);
}

/// A native transaction. Read results are copied into Dart memory.
final class NativeTxn._(final NativeDatabase db, final Pointer<dx.DxTxn> _txn, final bool isWrite) {
  bool _done = false;

  Pointer<dx.DxTxn> get _handle {
    if (_done) throw StateError('data_x: transaction already finished');
    return _txn;
  }

  Uint8List _borrowed() {
    final len = db._outLen.value;
    return len == 0 ? Uint8List(0) : Uint8List.fromList(db._outPtr.value.asTypedList(len));
  }

  // Borrowed reads: `read`/`visit` get views of native memory that are valid
  // only during the callback (the next call on this transaction reuses it).
  // Whatever the callback keeps must be copied (decoders copy strings, bytes
  // and lists by construction).

  /// The value stored under [key], or null (a copy).
  Uint8List? get(String collection, Uint8List key) => getWith(collection, key, Uint8List.fromList);

  /// [read] applied to a borrowed view of the value under [key]; null when missing.
  R? getWith<R>(String collection, Uint8List key, R Function(Uint8List value) read) {
    final (name, nameLen) = db.name(collection);
    final rc = check(dx.dx_get(_handle, name, nameLen, key.address, key.length, db._outPtr, db._outLen));
    if (rc == dx.DX_NOT_FOUND) return null;
    final len = db._outLen.value;
    return read(len == 0 ? Uint8List(0) : db._outPtr.value.asTypedList(len));
  }

  /// Values for [keys] (copies; null where missing), in one native call.
  List<Uint8List?> getMany(String collection, List<Uint8List> keys) =>
      getManyWith(collection, keys, (_, v) => Uint8List.fromList(v));

  /// [read] applied to a borrowed view of each value of [keys] (null where
  /// missing), in one native call.
  List<R?> getManyWith<R>(String collection, List<Uint8List> keys, R Function(int i, Uint8List value) read) {
    if (keys.isEmpty) return <R?>[];
    var total = 0;
    for (final k in keys) {
      total += 4 + k.length;
    }
    final packed = Uint8List(total);
    final view = ByteData.sublistView(packed);
    var o = 0;
    for (final k in keys) {
      view.setUint32(o, k.length, Endian.little);
      packed.setAll(o + 4, k);
      o += 4 + k.length;
    }
    final (name, nameLen) = db.name(collection);
    check(dx.dx_get_many(_handle, name, nameLen, packed.address, packed.length, db._outPtr, db._outLen));
    final out = db._outPtr.value.asTypedList(db._outLen.value);
    final outView = ByteData.sublistView(out);
    final count = outView.getUint32(0, Endian.little);
    final result = List<R?>.filled(count, null);
    var p = 4;
    for (var i = 0; i < count; i++) {
      final len = outView.getUint32(p, Endian.little);
      p += 4;
      if (len != 0xffffffff) {
        result[i] = read(i, Uint8List.sublistView(out, p, p + len));
        p += len;
      }
    }
    return result;
  }

  void _setBound(int i, Bound b, int scratchOffset) {
    final key = b.key;
    final ref = (db._bounds + i).ref;
    if (key == null) {
      ref
        ..kind = dx.DX_BOUND_UNBOUNDED
        ..key = nullptr
        ..len = 0;
    } else {
      ref
        ..kind = b.inclusive ? dx.DX_BOUND_INCLUDED : dx.DX_BOUND_EXCLUDED
        ..key = db.copyIn(key, scratchOffset)
        ..len = key.length;
    }
  }

  /// Entries in key order (or reverse), at most [limit] after skipping [offset].
  /// For an index scan ([index] set) the key is the index key and the value the
  /// primary key.
  List<(Uint8List, Uint8List)> scan(
    String collection, {
    int? index,
    Bound lower = Bound.unbounded,
    Bound upper = Bound.unbounded,
    bool reverse = false,
    int offset = 0,
    int limit = 0xffffffff,
  }) {
    final result = <(Uint8List, Uint8List)>[];
    scanWith(
      collection,
      index: index,
      lower: lower,
      upper: upper,
      reverse: reverse,
      offset: offset,
      limit: limit,
      (k, v) => result.add((Uint8List.fromList(k), Uint8List.fromList(v))),
    );
    return result;
  }

  /// Like [scan], but calls [visit] with borrowed views of each entry.
  void scanWith(
    String collection,
    void Function(Uint8List key, Uint8List value) visit, {
    int? index,
    Bound lower = Bound.unbounded,
    Bound upper = Bound.unbounded,
    bool reverse = false,
    int offset = 0,
    int limit = 0xffffffff,
  }) {
    final (name, nameLen) = db.name(collection);
    // Both bound keys live in scratch memory, one after the other.
    db._scratchFor((lower.key?.length ?? 0) + (upper.key?.length ?? 0) + 1);
    _setBound(0, lower, 0);
    _setBound(1, upper, lower.key?.length ?? 0);
    final rc = index == null
        ? dx.dx_scan(
            _handle,
            name,
            nameLen,
            db._bounds,
            db._bounds + 1,
            reverse ? 1 : 0,
            offset,
            limit,
            db._outPtr,
            db._outLen,
          )
        : dx.dx_index_scan(
            _handle,
            name,
            nameLen,
            index,
            db._bounds,
            db._bounds + 1,
            reverse ? 1 : 0,
            offset,
            limit,
            db._outPtr,
            db._outLen,
          );
    check(rc);
    final out = db._outPtr.value.asTypedList(db._outLen.value);
    final view = ByteData.sublistView(out);
    final count = view.getUint32(0, Endian.little);
    var p = 4;
    for (var i = 0; i < count; i++) {
      final kl = view.getUint32(p, Endian.little);
      final k = Uint8List.sublistView(out, p + 4, p + 4 + kl);
      p += 4 + kl;
      final vl = view.getUint32(p, Endian.little);
      final v = Uint8List.sublistView(out, p + 4, p + 4 + vl);
      p += 4 + vl;
      visit(k, v);
    }
  }

  /// How many entries a range holds, without reading them: primary keys, or
  /// index [index]. With [distinct], entries of one record count once
  /// (multi-entry indexes).
  int count(
    String collection, {
    int? index,
    Bound lower = Bound.unbounded,
    Bound upper = Bound.unbounded,
    bool distinct = false,
  }) {
    final (name, nameLen) = db.name(collection);
    db._scratchFor((lower.key?.length ?? 0) + (upper.key?.length ?? 0) + 1);
    _setBound(0, lower, 0);
    _setBound(1, upper, lower.key?.length ?? 0);
    check(dx.dx_count(_handle, name, nameLen, index ?? -1, db._bounds, db._bounds + 1, distinct ? 1 : 0, db._count));
    return db._count.value;
  }

  /// Collection metadata, or null when the collection does not exist.
  CollectionInfo? info(String collection) => using((arena) {
    final (name, nameLen) = db.name(collection);
    final info = arena<dx.DxCollectionInfo>();
    final rc = check(dx.dx_collection_info(_handle, name, nameLen, info, db._outPtr, db._outLen));
    if (rc == dx.DX_NOT_FOUND) return null;
    final idx = _borrowed();
    final r = info.ref;
    return CollectionInfo(r.kind, r.count, r.next_id, {
      for (var i = 0; i + 1 < idx.length; i += 2) idx[i]: idx[i + 1] != 0,
    });
  });

  /// Applies a packed write batch; returns one little-endian u64 per op.
  Uint8List write(Uint8List ops) {
    if (!isWrite) throw StateError('data_x: write in a read transaction');
    check(dx.dx_write(_handle, db.copyIn(ops), ops.length, db._outPtr, db._outLen));
    return _borrowed();
  }

  /// Id of the last committed transaction this snapshot sees (for a write
  /// transaction: the one it started from).
  int get txnId {
    check(dx.dx_txn_id(_handle, db._txnIds));
    return db._txnIds.value;
  }

  /// Commits; returns the id of the committed transaction (the snapshot's id
  /// when nothing changed). [sync]: null = database default, false = defer
  /// fsync, true = fsync now.
  int commit({bool? sync}) {
    final h = _handle;
    _done = true;
    check(
      dx.dx_txn_commit(h, switch (sync) {
        null => -1,
        false => 0,
        true => 1,
      }, db._txnIds),
    );
    return db._txnIds.value;
  }

  void abort() {
    if (_done) return;
    _done = true;
    dx.dx_txn_abort(_txn);
  }
}

/// Engine metadata of a collection.
final class CollectionInfo(
  /// 1 = table, 2 = box.
  final int kind,
  final int count,
  final int nextId,

  /// index id → unique
  final Map<int, bool> indexes,
);
