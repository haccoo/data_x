import 'dart:convert';
import 'dart:typed_data';

/// Growable little-endian byte buffer used by every encoder.
final class BytesWriter([int capacity = 256]) {
  Uint8List _buf = Uint8List(capacity < 16 ? 16 : capacity);
  late ByteData _view = ByteData.sublistView(_buf);
  int _len = 0;

  int get length => _len;

  /// The written bytes (a view; valid until the next write or [clear]).
  Uint8List get view => Uint8List.sublistView(_buf, 0, _len);

  /// A copy of the written bytes.
  Uint8List toBytes() => Uint8List.fromList(view);

  void clear() => _len = 0;

  void _ensure(int extra) {
    final need = _len + extra;
    if (need <= _buf.length) return;
    var cap = _buf.length * 2;
    while (cap < need) {
      cap *= 2;
    }
    final next = Uint8List(cap)..setRange(0, _len, _buf);
    _buf = next;
    _view = ByteData.sublistView(next);
  }

  void u8(int v) {
    _ensure(1);
    _buf[_len++] = v;
  }

  void u16(int v) {
    _ensure(2);
    _view.setUint16(_len, v, Endian.little);
    _len += 2;
  }

  void u32(int v) {
    _ensure(4);
    _view.setUint32(_len, v, Endian.little);
    _len += 4;
  }

  void u64(int v) {
    _ensure(8);
    _view.setUint64(_len, v, Endian.little);
    _len += 8;
  }

  void u64be(int v) {
    _ensure(8);
    _view.setUint64(_len, v, Endian.big);
    _len += 8;
  }

  void f64(double v) {
    _ensure(8);
    _view.setFloat64(_len, v, Endian.little);
    _len += 8;
  }

  /// Unsigned LEB128 of a non-negative int (also used for 64-bit patterns).
  void varint(int v) {
    _ensure(10);
    var x = v;
    while (x & ~0x7f != 0) {
      _buf[_len++] = (x & 0x7f) | 0x80;
      x = x >>> 7;
    }
    _buf[_len++] = x;
  }

  /// Zigzag varint of a signed int.
  void zigzag(int v) => varint((v << 1) ^ (v >> 63));

  void bytes(List<int> b) {
    _ensure(b.length);
    _buf.setRange(_len, _len + b.length, b);
    _len += b.length;
  }

  /// UTF-8 bytes without a length prefix.
  void utf8(String s) {
    final n = s.length;
    _ensure(n);
    // Fast path for ASCII; falls back to the codec at the first other code unit.
    for (var i = 0; i < n; i++) {
      final c = s.codeUnitAt(i);
      if (c >= 0x80) {
        _len -= i;
        bytes(const Utf8Encoder().convert(s));
        return;
      }
      _buf[_len++] = c;
    }
  }

  /// Varint length + UTF-8.
  void string(String s) {
    // Reserve the worst-case 5-byte prefix only for long strings.
    if (s.length < 0x80 && _isAscii(s)) {
      u8(s.length);
      utf8(s);
      return;
    }
    final encoded = const Utf8Encoder().convert(s);
    varint(encoded.length);
    bytes(encoded);
  }

  /// Reserves [n] bytes for a value written later with [patchU16]/[patchU32].
  int reserve(int n) {
    _ensure(n);
    final at = _len;
    _len += n;
    return at;
  }

  void patchU16(int at, int v) => _view.setUint16(at, v, Endian.little);

  void patchU32(int at, int v) => _view.setUint32(at, v, Endian.little);
}

bool _isAscii(String s) {
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) >= 0x80) return false;
  }
  return true;
}

/// Little-endian reader over a byte list.
final class BytesReader(final Uint8List data, [int start = 0, int? end]) {
  late final ByteData _view = ByteData.sublistView(data);
  int offset = start;
  final int limit = end ?? data.length;

  bool get isAtEnd => offset >= limit;
  int get remaining => limit - offset;

  void _need(int n) {
    if (offset + n > limit) throw const FormatException('data_x: truncated value');
  }

  int u8() {
    _need(1);
    return data[offset++];
  }

  int peek() {
    _need(1);
    return data[offset];
  }

  int u16() {
    _need(2);
    final v = _view.getUint16(offset, Endian.little);
    offset += 2;
    return v;
  }

  int u32() {
    _need(4);
    final v = _view.getUint32(offset, Endian.little);
    offset += 4;
    return v;
  }

  int u64() {
    _need(8);
    final v = _view.getUint64(offset, Endian.little);
    offset += 8;
    return v;
  }

  int u64be() {
    _need(8);
    final v = _view.getUint64(offset, Endian.big);
    offset += 8;
    return v;
  }

  double f64() {
    _need(8);
    final v = _view.getFloat64(offset, Endian.little);
    offset += 8;
    return v;
  }

  int varint() {
    var result = 0;
    var shift = 0;
    while (true) {
      final b = u8();
      result |= (b & 0x7f) << shift;
      if (b & 0x80 == 0) return result;
      shift += 7;
      if (shift > 63) throw const FormatException('data_x: varint too long');
    }
  }

  int zigzag() {
    final v = varint();
    return (v >>> 1) ^ -(v & 1);
  }

  /// A view of the next [n] bytes.
  Uint8List view(int n) {
    _need(n);
    final v = Uint8List.sublistView(data, offset, offset + n);
    offset += n;
    return v;
  }

  void skip(int n) {
    _need(n);
    offset += n;
  }

  String utf8(int n) {
    _need(n);
    final start = offset;
    offset += n;
    for (var i = start; i < offset; i++) {
      if (data[i] >= 0x80) return const Utf8Decoder().convert(data, start, offset);
    }
    return String.fromCharCodes(data, start, offset);
  }

  String string() => utf8(varint());
}
