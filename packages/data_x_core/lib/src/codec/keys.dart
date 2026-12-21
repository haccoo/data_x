import 'dart:convert';
import 'dart:typed_data';

import 'bytes.dart';

/// Engine limit for any B+Tree key, minus room for the primary key that
/// non-unique index entries append.
const maxIndexKeyLength = 1000;

final BytesWriter _keyWriter = BytesWriter(64);
bool _keyWriterBusy = false;

bool _isAscii(String s) {
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) >= 0x80) return false;
  }
  return true;
}

const _boxInt = 0x01;
const _boxString = 0x02;
const _signBit = 1 << 63;

/// Table ids: 8 bytes big-endian (ids are positive, so byte order = numeric order).
Uint8List encodeId(int id) => Uint8List(8)..buffer.asByteData().setUint64(0, id, Endian.big);

int decodeId(Uint8List key) {
  if (key.length != 8) throw FormatException('data_x: invalid table key of ${key.length} bytes');
  return ByteData.sublistView(key).getUint64(0, Endian.big);
}

/// Box keys: tagged so `int` and `String` keys never collide; ints keep numeric
/// order (sign bit flipped), strings keep UTF-8 byte order.
Uint8List encodeBoxKey(Object key) {
  switch (key) {
    case int i:
      final b = Uint8List(9);
      b[0] = _boxInt;
      b.buffer.asByteData().setUint64(1, i ^ _signBit, Endian.big);
      return b;
    case String s when _isAscii(s):
      // UTF-8 of ASCII is the code units themselves: same bytes, no encoder.
      final b = Uint8List(s.length + 1)..[0] = _boxString;
      for (var i = 0; i < s.length; i++) {
        b[i + 1] = s.codeUnitAt(i);
      }
      return b;
    case String s:
      final utf = const Utf8Encoder().convert(s);
      return Uint8List(utf.length + 1)
        ..[0] = _boxString
        ..setRange(1, utf.length + 1, utf);
    default:
      throw ArgumentError.value(key, 'key', 'box keys must be int or String');
  }
}

Object decodeBoxKey(Uint8List key) {
  if (key.isEmpty) throw const FormatException('data_x: empty box key');
  return switch (key[0]) {
    _boxInt => ByteData.sublistView(key).getUint64(1, Endian.big) ^ _signBit,
    _boxString => const Utf8Decoder().convert(key, 1),
    final t => throw FormatException('data_x: unknown box key tag $t'),
  };
}

/// Order-preserving, prefix-free encoding of index values. Components can be
/// concatenated (composite keys) and compared bytewise:
/// null < false < true < int < double < string < bytes.
extension IndexKeyWriter on BytesWriter {
  void indexNull() => u8(0x00);

  void indexBool(bool v) => u8(v ? 0x02 : 0x01);

  void indexInt(int v) {
    u8(0x03);
    u64be(v ^ _signBit);
  }

  void indexDouble(double v) {
    u8(0x04);
    final d = v == 0 ? 0.0 : (v.isNaN ? double.nan : v); // one zero, one NaN
    final bits = (ByteData(8)..setFloat64(0, d)).getUint64(0);
    u64be(bits < 0 ? ~bits : bits ^ _signBit);
  }

  void indexString(String v) {
    u8(0x05);
    if (_isAscii(v)) {
      // UTF-8 of ASCII is the code units themselves: same bytes, no encoder.
      for (var i = 0; i < v.length; i++) {
        final x = v.codeUnitAt(i);
        u8(x);
        if (x == 0) u8(0xff);
      }
    } else {
      _escaped(const Utf8Encoder().convert(v));
    }
    u16(0); // terminator 00 00 sorts before any continuation
  }

  void indexBytes(List<int> v) {
    u8(0x06);
    _escaped(v);
    u16(0);
  }

  void indexDateTime(DateTime v) => indexInt(v.microsecondsSinceEpoch);

  void _escaped(List<int> b) {
    for (final x in b) {
      u8(x);
      if (x == 0) u8(0xff);
    }
  }
}

/// Bounds matching every string index value that starts with [prefix].
(Uint8List lower, Uint8List? upper) stringPrefixRange(String prefix) {
  final w = BytesWriter(prefix.length + 4)..u8(0x05);
  for (final x in const Utf8Encoder().convert(prefix)) {
    w.u8(x);
    if (x == 0) w.u8(0xff);
  }
  final lower = w.toBytes();
  return (lower, prefixSuccessor(lower));
}

/// Smallest key greater than every key starting with [p]; null when none exists.
Uint8List? prefixSuccessor(Uint8List p) {
  for (var i = p.length - 1; i >= 0; i--) {
    if (p[i] != 0xff) {
      return Uint8List(i + 1)
        ..setRange(0, i, p)
        ..[i] = p[i] + 1;
    }
  }
  return null;
}

/// Encodes one index key value with [write] and checks the engine size limit.
Uint8List indexKey(void Function(BytesWriter w) write) {
  // One writer is reused per isolate; a nested call (not made by generated
  // code) gets its own.
  final w = _keyWriterBusy ? BytesWriter(32) : (_keyWriter..clear());
  final reused = !_keyWriterBusy;
  _keyWriterBusy = true;
  try {
    write(w);
  } finally {
    if (reused) _keyWriterBusy = false;
  }
  if (w.length > maxIndexKeyLength) {
    throw ArgumentError('data_x: index key of ${w.length} bytes exceeds $maxIndexKeyLength bytes');
  }
  return w.toBytes();
}
