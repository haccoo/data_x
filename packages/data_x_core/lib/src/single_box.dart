part of 'data_x.dart';

/// One value without a key, such as the settings of an app or the signed-in
/// user. For many values under their own keys use a [Box].
///
/// Stored as the only entry of a box, so it behaves like one: reads run on the
/// calling isolate, writes inside [DataX.write] / [DataX.writeSync] join that
/// transaction.
final class SingleBox<V extends Object>._(final Box<String, V> _box) {
  /// Part of the file format: changing it would lose stored values.
  static const _key = 'value';

  String get name => _box.name;

  /// The stored value, or null when nothing is stored.
  V? getSync() => _box.getSync(_key);

  Future<V?> get() => _box.get(_key);

  /// Stores [value] in place of the current one.
  void putSync(V value) => _box.putSync(_key, value);

  Future<void> put(V value) => _box.put(_key, value);

  /// Replaces the value with what [change] returns for the current one (null
  /// when nothing is stored) and returns it. Reading and writing are one
  /// transaction, so changes made at the same time do not overwrite each other.
  V updateSync(V Function(V? current) change) => _box.db.writeSync(() => _update(change));

  Future<V> update(V Function(V? current) change) => _box.db.write(() => _update(change));

  V _update(V Function(V? current) change) {
    final value = change(getSync());
    putSync(value);
    return value;
  }

  /// Returns whether a value was stored.
  bool deleteSync() => _box.deleteSync(_key);

  Future<bool> delete() => _box.delete(_key);

  /// Emits the value after every commit that wrote or deleted it.
  Stream<V?> watch({bool fireImmediately = false}) => _box.watchKey(_key, fireImmediately: fireImmediately);

  /// Emits what [select] returns for the value, only when that changed: null
  /// when nothing is stored. Compared with `==`; lists, sets and maps by their
  /// contents.
  Stream<R?> watchField<R>(R Function(V value) select, {bool fireImmediately = false}) {
    var first = true;
    R? last;
    // The value at the time of listening is what later ones are compared with.
    return watch(fireImmediately: true).map((v) => v == null ? null : select(v)).where((field) {
      final emit = first ? fireImmediately : !_sameContents(last, field);
      first = false;
      last = field;
      return emit;
    });
  }

  @override
  String toString() => 'SingleBox<$V>($name)';
}

bool _sameContents(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameContents(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) return a.length == b.length && a.containsAll(b);
  if (a is Map && b is Map) {
    return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _sameContents(a[k], b[k]));
  }
  return a == b;
}
