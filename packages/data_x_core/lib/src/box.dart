part of 'data_x.dart';

/// Key-value collection with `int` or `String` keys, ordered by key.
///
/// Values are read from the engine on demand, so boxes of any size are "lazy";
/// values that are immutable (scalars, generated value classes without
/// lists, maps or bytes) are also kept in a bounded object cache that always
/// follows the committed data. Sync methods run on the calling isolate; async
/// writes run on the engine's writer thread and share fsyncs (group commit).
/// Inside `write()` / `writeSync()` every method joins that transaction.
final class Box<K extends Object, V>._(final $DataX _db, final String name, final DataXCodec<V> codec) {
  Uint8List _key(K key) => encodeBoxKey(key);

  K _decodeKey(Uint8List k) => decodeBoxKey(k) as K;

  /// Generated codecs and [DynamicCodec] copy what they keep, so they may read
  /// borrowed native memory; any other codec gets a private copy first.
  late final bool _borrows = codec is $DxCodec<V>;

  /// Decodes a value from a borrowed view of native memory.
  V _decode(Uint8List b) => codec.decode(BytesReader(_borrows ? b : Uint8List.fromList(b)));

  /// Codec that can tell shareable values (generated codecs, [DynamicCodec]);
  /// values of other codecs are never cached.
  late final $DxCodec<V>? _shared = codec is $DxCodec<V> ? codec as $DxCodec<V> : null;

  /// Cached values of this box when reads may use them right now, else null.
  _Entries? _cache() => _db._cacheFor(name, immutable: _shared != null);

  /// The value stored under [key] with encoding [b]: the cached instance when
  /// there is one, else decoded (and cached when shareable).
  V _decodeCached(_Entries? cache, K key, Uint8List b) {
    if (cache == null) return _decode(b);
    final hit = cache.lookup(key);
    if (!identical(hit, _miss)) return hit as V;
    return _keep(cache, key, _decode(b));
  }

  V _keep(_Entries? cache, K key, V value) {
    if (cache != null && _shared!.shareable(value)) cache.put(key, value);
    return value;
  }

  /// Key range of this box's key type (int and String keys never mix).
  (Bound, Bound) _range(K? from, K? to, bool fromInclusive, bool toInclusive) {
    final tag = K == int ? 0x01 : 0x02;
    return (
      from == null ? Bound(Uint8List.fromList([tag])) : Bound(_key(from), inclusive: fromInclusive),
      to == null ? Bound(Uint8List.fromList([tag + 1]), inclusive: false) : Bound(_key(to), inclusive: toInclusive),
    );
  }

  // ---- reads ----------------------------------------------------------------------

  V? getSync(K key) {
    final cache = _cache();
    if (cache != null) {
      final hit = cache.lookup(key);
      if (!identical(hit, _miss)) return hit as V;
      // Wrapped: a stored null must be cached apart from a missing key.
      final found = _db._readTxn((t) => t.getWith(name, _key(key), (b) => (_decode(b),)));
      return found == null ? null : _keep(cache, key, found.$1);
    }
    return _db._readTxn((t) => t.getWith(name, _key(key), _decode));
  }

  Future<V?> get(K key) async => getSync(key);

  /// Values of the [keys] that exist, in one native call.
  Map<K, V> getByKeysSync(Iterable<K> keys) {
    final cache = _cache();
    if (cache != null) return _getByKeysCached(cache, keys.toList(growable: false));
    final list = keys.toList(growable: false);
    final encoded = [for (final k in list) _key(k)];
    if (null is! V) {
      final values = _db._readTxn((t) => t.getManyWith(name, encoded, (_, v) => _decode(v)));
      return {for (var i = 0; i < list.length; i++) list[i]: ?values[i]};
    }
    // Values may be null: wrap them so a stored null stays apart from a missing key.
    final values = _db._readTxn((t) => t.getManyWith(name, encoded, (_, v) => (_decode(v),)));
    return {
      for (var i = 0; i < list.length; i++)
        if (values[i] case (final v,)) list[i]: v,
    };
  }

  Map<K, V> _getByKeysCached(_Entries cache, List<K> list) {
    final out = <K, V>{};
    final missing = <K>[];
    for (final k in list) {
      final hit = cache.lookup(k);
      if (identical(hit, _miss)) {
        missing.add(k);
      } else {
        out[k] = hit as V;
      }
    }
    if (missing.isEmpty) return out;
    // Wrapped: a stored null stays apart from a missing key.
    final values = _db._readTxn(
      (t) => t.getManyWith(name, [for (final k in missing) _key(k)], (i, v) => (_keep(cache, missing[i], _decode(v)),)),
    );
    for (var i = 0; i < missing.length; i++) {
      if (values[i] case (final v,)) out[missing[i]] = v;
    }
    // Keep the order of [list] (cached and read values interleave).
    return {
      for (final k in list)
        if (out.containsKey(k)) k: out[k] as V,
    };
  }

  Future<Map<K, V>> getByKeys(Iterable<K> keys) async => getByKeysSync(keys);

  bool containsKeySync(K key) {
    final cache = _cache();
    if (cache != null && !identical(cache.lookup(key), _miss)) return true;
    return _db._readTxn((t) => t.getWith(name, _key(key), (_) => true)) ?? false;
  }

  Future<bool> containsKey(K key) async => containsKeySync(key);

  int get lengthSync => _db._readTxn((t) => t.info(name))?.count ?? 0;

  Future<int> length() async => lengthSync;

  bool get isEmptySync => lengthSync == 0;

  /// Calls [visit] with borrowed views of the entries in range.
  void _scan(
    K? from,
    K? to,
    bool fromInclusive,
    bool toInclusive,
    bool reverse,
    int? limit,
    int skip,
    void Function(Uint8List key, Uint8List value) visit,
  ) {
    final (lower, upper) = _range(from, to, fromInclusive, toInclusive);
    _db._readTxn(
      (t) => t.scanWith(
        name,
        visit,
        lower: lower,
        upper: upper,
        reverse: reverse,
        offset: skip,
        limit: limit ?? 0xffffffff,
      ),
    );
  }

  /// Keys in order, optionally within [from]..[to].
  List<K> keysSync({
    K? from,
    K? to,
    bool fromInclusive = true,
    bool toInclusive = true,
    bool reverse = false,
    int skip = 0,
    int? limit,
  }) {
    final out = <K>[];
    _scan(from, to, fromInclusive, toInclusive, reverse, limit, skip, (k, _) => out.add(_decodeKey(k)));
    return out;
  }

  Future<List<K>> keys({
    K? from,
    K? to,
    bool fromInclusive = true,
    bool toInclusive = true,
    bool reverse = false,
    int skip = 0,
    int? limit,
  }) async => keysSync(
    from: from,
    to: to,
    fromInclusive: fromInclusive,
    toInclusive: toInclusive,
    reverse: reverse,
    skip: skip,
    limit: limit,
  );

  /// Values in key order.
  List<V> valuesSync({
    K? from,
    K? to,
    bool fromInclusive = true,
    bool toInclusive = true,
    bool reverse = false,
    int skip = 0,
    int? limit,
  }) {
    final out = <V>[];
    final cache = _cache();
    _scan(
      from,
      to,
      fromInclusive,
      toInclusive,
      reverse,
      limit,
      skip,
      cache == null ? (_, v) => out.add(_decode(v)) : (k, v) => out.add(_decodeCached(cache, _decodeKey(k), v)),
    );
    return out;
  }

  Future<List<V>> values({
    K? from,
    K? to,
    bool fromInclusive = true,
    bool toInclusive = true,
    bool reverse = false,
    int skip = 0,
    int? limit,
  }) async => valuesSync(
    from: from,
    to: to,
    fromInclusive: fromInclusive,
    toInclusive: toInclusive,
    reverse: reverse,
    skip: skip,
    limit: limit,
  );

  /// Entries in key order.
  List<MapEntry<K, V>> entriesSync({
    K? from,
    K? to,
    bool fromInclusive = true,
    bool toInclusive = true,
    bool reverse = false,
    int skip = 0,
    int? limit,
  }) {
    final out = <MapEntry<K, V>>[];
    final cache = _cache();
    _scan(from, to, fromInclusive, toInclusive, reverse, limit, skip, (k, v) {
      final key = _decodeKey(k);
      out.add(MapEntry(key, _decodeCached(cache, key, v)));
    });
    return out;
  }

  Future<List<MapEntry<K, V>>> entries({
    K? from,
    K? to,
    bool fromInclusive = true,
    bool toInclusive = true,
    bool reverse = false,
    int skip = 0,
    int? limit,
  }) async => entriesSync(
    from: from,
    to: to,
    fromInclusive: fromInclusive,
    toInclusive: toInclusive,
    reverse: reverse,
    skip: skip,
    limit: limit,
  );

  // ---- writes ---------------------------------------------------------------------

  OpBatch _puts(Map<K, V> entries) {
    final b = OpBatch();
    for (final MapEntry(:key, :value) in entries.entries) {
      b.put(name, _key(key), (w) => codec.encode(value, w));
    }
    return b;
  }

  void putSync(K key, V value) => _db._writeBatchSync(_puts({key: value}), _ChangeSet()..add(name, key));

  Future<void> put(K key, V value) => _db._writeBatch(_puts({key: value}), _ChangeSet()..add(name, key));

  /// Puts every entry in one transaction.
  void putAllSync(Map<K, V> entries) {
    if (entries.isEmpty) return;
    _db._writeBatchSync(_puts(entries), _ChangeSet()..addAll(name, entries.keys));
  }

  Future<void> putAll(Map<K, V> entries) async {
    if (entries.isEmpty) return;
    await _db._writeBatch(_puts(entries), _ChangeSet()..addAll(name, entries.keys));
  }

  OpBatch _deletes(List<K> keys) {
    final b = OpBatch();
    for (final k in keys) {
      b.delete(name, _key(k));
    }
    return b;
  }

  /// Returns whether the key existed.
  bool deleteSync(K key) => opResult(_db._writeBatchSync(_deletes([key]), _ChangeSet()..add(name, key)), 0) != 0;

  Future<bool> delete(K key) async =>
      opResult(await _db._writeBatch(_deletes([key]), _ChangeSet()..add(name, key)), 0) != 0;

  /// Deletes [keys] in one transaction, or every entry when [keys] is null;
  /// returns how many entries were deleted.
  int deleteAllSync([Iterable<K>? keys]) {
    if (keys == null) {
      return opResult(_db._writeBatchSync(OpBatch()..clearCollection(name), _ChangeSet()..all(name)), 0);
    }
    final list = keys.toList(growable: false);
    if (list.isEmpty) return 0;
    final r = _db._writeBatchSync(_deletes(list), _ChangeSet()..addAll(name, list));
    return _sumResults(r, list.length);
  }

  Future<int> deleteAll([Iterable<K>? keys]) async {
    if (keys == null) {
      return opResult(await _db._writeBatch(OpBatch()..clearCollection(name), _ChangeSet()..all(name)), 0);
    }
    final list = keys.toList(growable: false);
    if (list.isEmpty) return 0;
    final r = await _db._writeBatch(_deletes(list), _ChangeSet()..addAll(name, list));
    return _sumResults(r, list.length);
  }

  // ---- watch ----------------------------------------------------------------------

  /// Emits after every commit that changed this box.
  Stream<void> watch() => _db.changes.where((c) => c.collection == name);

  /// Emits the value of [key] after every commit that may have changed it.
  Stream<V?> watchKey(K key, {bool fireImmediately = false}) => _db._watch(
    (c) => c.collection == name && (c.keys == null || c.keys!.contains(key)),
    () => getSync(key),
    fireImmediately: fireImmediately,
  );

  @override
  String toString() => 'Box<$K, $V>($name)';
}

int _sumResults(Uint8List results, int n) {
  var s = 0;
  for (var i = 0; i < n; i++) {
    s += opResult(results, i);
  }
  return s;
}
