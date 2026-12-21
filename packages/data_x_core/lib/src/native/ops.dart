import 'dart:typed_data';

import '../codec/bytes.dart';
import '../ffi/bindings.g.dart' as dx;

/// Collection kinds as stored by the engine.
enum CollectionKind {
  table(1),
  box(2);

  const CollectionKind(this.code);

  final int code;
}

/// Builds a packed write batch for `dx_write` / `dx_write_async` (format in
/// `native/crates/data_x_ffi/src/ops.rs`). Values are encoded straight into the
/// batch buffer.
final class OpBatch {
  final BytesWriter _w = BytesWriter(1024);
  int _count = 0;
  bool _light = true;

  /// Last collection name and its encoded form (`len u16 | utf8`): a batch
  /// usually writes one collection many times.
  String? _name;
  Uint8List _nameBytes = Uint8List(0);

  int get length => _count;

  /// Whether the batch holds only puts, deletes and id reservations: its cost
  /// grows with its size. Clearing or dropping a collection or index costs
  /// time proportional to the stored data instead.
  bool get isLight => _light;
  bool get isEmpty => _count == 0;
  Uint8List get bytes => _w.view;

  void clear() {
    _w.clear();
    _count = 0;
    _light = true;
  }

  void _op(int op, String collection) {
    _count++;
    if (op == dx.DX_OP_CLEAR || op == dx.DX_OP_DROP_COLLECTION || op == dx.DX_OP_DROP_INDEX) _light = false;
    _w.u8(op);
    if (!identical(collection, _name)) {
      _nameBytes = (BytesWriter(collection.length + 2)..string16(collection)).toBytes();
      _name = collection;
    }
    _w.bytes(_nameBytes);
  }

  void openCollection(String collection, CollectionKind kind) {
    _op(dx.DX_OP_OPEN_COLLECTION, collection);
    _w.u8(kind.code);
  }

  void dropCollection(String collection) => _op(dx.DX_OP_DROP_COLLECTION, collection);

  void createIndex(String collection, int index, {required bool unique}) {
    _op(dx.DX_OP_CREATE_INDEX, collection);
    _w
      ..u8(index)
      ..u8(unique ? 1 : 0);
  }

  void dropIndex(String collection, int index) {
    _op(dx.DX_OP_DROP_INDEX, collection);
    _w.u8(index);
  }

  /// Puts [key] → value written by [value]; [indexKeys] are (index id, key) pairs.
  void put(
    String collection,
    Uint8List key,
    void Function(BytesWriter w) value, [
    List<(int, Uint8List)> indexKeys = const [],
  ]) {
    _op(dx.DX_OP_PUT, collection);
    _w
      ..u32(key.length)
      ..bytes(key);
    _value(value);
    _indexKeys(indexKeys);
  }

  /// Puts [item] under [key], or under the collection's next id when [key] is
  /// null (the op result is then the id). [encode] writes the value and
  /// [indexKeys] writes `(id u8 | len u16 | key)` entries, returning how many.
  /// Built for bulk writes: no per-item closures or key lists.
  void putWith<E>(
    String collection,
    Uint8List? key,
    E item,
    void Function(E item, BytesWriter w) encode,
    int Function(E item, BytesWriter w) indexKeys,
  ) {
    if (key == null) {
      _op(dx.DX_OP_PUT_AUTO, collection);
    } else {
      _op(dx.DX_OP_PUT, collection);
      _w
        ..u32(key.length)
        ..bytes(key);
    }
    final at = _w.reserve(4);
    final start = _w.length;
    encode(item, _w);
    _w.patchU32(at, _w.length - start);
    final countAt = _w.reserve(2);
    _w.patchU16(countAt, indexKeys(item, _w));
  }

  /// [putWith] under a table's int [id] (stored as u64 big-endian).
  void putIntWith<E>(
    String collection,
    int id,
    E item,
    void Function(E item, BytesWriter w) encode,
    int Function(E item, BytesWriter w) indexKeys,
  ) {
    _op(dx.DX_OP_PUT, collection);
    _w
      ..u32(8)
      ..u64be(id);
    final at = _w.reserve(4);
    final start = _w.length;
    encode(item, _w);
    _w.patchU32(at, _w.length - start);
    final countAt = _w.reserve(2);
    _w.patchU16(countAt, indexKeys(item, _w));
  }

  /// Puts under the collection's next id (tables); the op result is the id.
  void putAuto(String collection, void Function(BytesWriter w) value, [List<(int, Uint8List)> indexKeys = const []]) {
    _op(dx.DX_OP_PUT_AUTO, collection);
    _value(value);
    _indexKeys(indexKeys);
  }

  void delete(String collection, Uint8List key) {
    _op(dx.DX_OP_DELETE, collection);
    _w
      ..u32(key.length)
      ..bytes(key);
  }

  void clearCollection(String collection) => _op(dx.DX_OP_CLEAR, collection);

  /// Reserves [n] ids; the op result is the first one.
  void nextIds(String collection, int n) {
    _op(dx.DX_OP_NEXT_IDS, collection);
    _w.u64(n);
  }

  void _value(void Function(BytesWriter w) value) {
    final at = _w.reserve(4);
    final start = _w.length;
    value(_w);
    _w.patchU32(at, _w.length - start);
  }

  void _indexKeys(List<(int, Uint8List)> keys) {
    _w.u16(keys.length);
    for (final (id, k) in keys) {
      _w
        ..u8(id)
        ..u16(k.length)
        ..bytes(k);
    }
  }
}

/// Reads the i-th u64 result of a batch.
int opResult(Uint8List results, int i) => ByteData.sublistView(results).getUint64(i * 8, Endian.little);

extension on BytesWriter {
  /// `len u16 | utf8` (collection names).
  void string16(String s) {
    final at = reserve(2);
    final start = length;
    utf8(s);
    patchU16(at, length - start);
  }
}
