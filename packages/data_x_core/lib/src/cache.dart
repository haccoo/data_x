part of 'data_x.dart';

/// Decoded values of one collection, by id or box key. Bounded: past
/// [_ObjectCache.maxPerCollection] entries the oldest one is dropped.
final class _Entries {
  final Map<Object, Object?> _map = {};

  /// The cached value of [key], or [_miss].
  Object? lookup(Object key) {
    final v = _map[key];
    return v != null || _map.containsKey(key) ? v : _miss;
  }

  void put(Object key, Object? value) {
    if (_map.length >= _ObjectCache.maxPerCollection && !_map.containsKey(key)) {
      _map.remove(_map.keys.first);
    }
    _map[key] = value;
  }

  void remove(Object key) => _map.remove(key);
}

/// Marks a cache miss ([_Entries.lookup]); a cached value may itself be null.
const Object _miss = Object();

/// Object cache of a [$DataX] instance: decoded entities and box values shared
/// between reads, so a repeated read skips the engine and the decoder.
///
/// Consistency rule: every entry belongs to one committed state of the
/// database, identified by its transaction id [_txn].
/// - A read snapshot at another state never sees the entries: a newer one
///   (another isolate or handle committed) clears everything first, an older
///   one bypasses the cache.
/// - A commit of this instance moves [_txn] forward only when it started from
///   [_txn] (nothing else committed in between), dropping exactly the keys it
///   changed (ids assigned on insert included); otherwise everything is
///   cleared.
/// - Reads and writes inside a write transaction never touch the cache.
/// - Only deeply immutable values are stored ([EntitySchema.immutable],
///   [$DxCodec.shareable]), so a shared instance cannot be changed by one
///   caller behind another's back.
final class _ObjectCache {
  static const maxPerCollection = 16384;

  final Map<String, _Entries> _collections = {};
  int _txn = -1;

  /// Whether a read snapshot at transaction [txn] may use the cache.
  bool validate(int txn) {
    if (txn == _txn) return true;
    if (txn < _txn) return false;
    clear();
    _txn = txn;
    return true;
  }

  /// Applies a commit of this instance from transaction [baseTxn] to [txn].
  void committed(int baseTxn, int txn, _ChangeSet changes) {
    if (txn == baseTxn || txn <= _txn) return; // nothing changed, or already seen
    if (baseTxn != _txn) {
      clear(); // another commit came in between
    } else {
      changes._invalidate(this);
    }
    _txn = txn;
  }

  _Entries entries(String collection) => _collections[collection] ??= _Entries();

  void dropCollection(String collection) => _collections.remove(collection);

  void dropKeys(String collection, Iterable<Object> keys) {
    final e = _collections[collection];
    if (e == null) return;
    for (final k in keys) {
      e.remove(k);
    }
  }

  void clear() => _collections.clear();
}
