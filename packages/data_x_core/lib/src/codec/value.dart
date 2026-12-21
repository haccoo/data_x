import 'dart:typed_data';

import 'bytes.dart';

/// Wire tags of self-describing values. Readers are lenient: a value of an
/// unexpected type reads as `null` (and is skipped), so schemas can evolve.
abstract final class Tag {
  static const nil = 0;
  static const falseValue = 1;
  static const trueValue = 2;
  static const int_ = 3;
  static const double_ = 4;
  static const string = 5;
  static const bytes = 6;
  static const list = 7;
  static const map = 8;
  static const dateTimeUtc = 9;
  static const dateTimeLocal = 10;
  static const object = 11;
  static const duration = 12;
}

/// Encoders for tagged values.
extension ValueWriter on BytesWriter {
  void writeNull() => u8(Tag.nil);

  void writeBool(bool v) => u8(v ? Tag.trueValue : Tag.falseValue);

  void writeInt(int v) {
    u8(Tag.int_);
    zigzag(v);
  }

  void writeDouble(double v) {
    u8(Tag.double_);
    f64(v);
  }

  void writeString(String v) {
    u8(Tag.string);
    string(v);
  }

  void writeBytes(List<int> v) {
    u8(Tag.bytes);
    varint(v.length);
    bytes(v);
  }

  void writeDateTime(DateTime v) {
    u8(v.isUtc ? Tag.dateTimeUtc : Tag.dateTimeLocal);
    zigzag(v.microsecondsSinceEpoch);
  }

  void writeDuration(Duration v) {
    u8(Tag.duration);
    zigzag(v.inMicroseconds);
  }

  /// Starts a list of [length] values; write the elements next.
  void writeListHeader(int length) {
    u8(Tag.list);
    varint(length);
  }

  /// Starts a map of [length] entries; write key, value pairs next.
  void writeMapHeader(int length) {
    u8(Tag.map);
    varint(length);
  }

  void writeList<E>(Iterable<E> values, void Function(BytesWriter w, E value) element) {
    final list = values is List<E> ? values : values.toList(growable: false);
    writeListHeader(list.length);
    for (final v in list) {
      element(this, v);
    }
  }

  void writeMap<K, V>(
    Map<K, V> map,
    void Function(BytesWriter w, K key) key,
    void Function(BytesWriter w, V value) value,
  ) {
    writeMapHeader(map.length);
    for (final e in map.entries) {
      key(this, e.key);
      value(this, e.value);
    }
  }

  /// A nested record (an `@Embedded` value).
  void writeObject(void Function(RecordWriter w) body) {
    u8(Tag.object);
    final at = reserve(4);
    final start = length;
    final rw = RecordWriter(this);
    body(rw);
    rw.end();
    patchU32(at, length - start);
  }

  /// Any supported Dart value: null, bool, int, double, String, Uint8List,
  /// DateTime, Duration, and Lists/Sets/Maps of those.
  void writeDynamic(Object? v) {
    switch (v) {
      case null:
        writeNull();
      case bool b:
        writeBool(b);
      case int i:
        writeInt(i);
      case double d:
        writeDouble(d);
      case String s:
        writeString(s);
      case Uint8List b:
        writeBytes(b);
      case DateTime t:
        writeDateTime(t);
      case Duration d:
        writeDuration(d);
      case Map<Object?, Object?> m:
        writeMapHeader(m.length);
        for (final e in m.entries) {
          writeDynamic(e.key);
          writeDynamic(e.value);
        }
      case Iterable<Object?> l:
        final list = l.toList(growable: false);
        writeListHeader(list.length);
        for (final e in list) {
          writeDynamic(e);
        }
      default:
        throw ArgumentError.value(v, 'value', 'data_x cannot store ${v.runtimeType} as a dynamic value');
    }
  }
}

/// Lenient decoders for tagged values.
extension ValueReader on BytesReader {
  /// Skips one tagged value.
  void skipValue() {
    final tag = u8();
    switch (tag) {
      case Tag.nil || Tag.falseValue || Tag.trueValue:
        return;
      case Tag.int_ || Tag.dateTimeUtc || Tag.dateTimeLocal || Tag.duration:
        varint();
      case Tag.double_:
        skip(8);
      case Tag.string || Tag.bytes:
        skip(varint());
      case Tag.list:
        for (var n = varint(); n > 0; n--) {
          skipValue();
        }
      case Tag.map:
        for (var n = varint() * 2; n > 0; n--) {
          skipValue();
        }
      case Tag.object:
        skip(u32());
      default:
        throw FormatException('data_x: unknown value tag $tag');
    }
  }

  /// Consumes a null tag; true when the next value was null.
  bool readNull() {
    if (peek() != Tag.nil) return false;
    offset++;
    return true;
  }

  T? _mismatch<T>() {
    skipValue();
    return null;
  }

  bool? readBool() => switch (peek()) {
    Tag.trueValue => _advance(true),
    Tag.falseValue => _advance(false),
    _ => _mismatch(),
  };

  T _advance<T>(T v) {
    offset++;
    return v;
  }

  int? readInt() {
    switch (peek()) {
      case Tag.int_:
        offset++;
        return zigzag();
      case Tag.double_:
        offset++;
        final d = f64();
        return d.isFinite ? d.toInt() : null;
      default:
        return _mismatch();
    }
  }

  double? readDouble() {
    switch (peek()) {
      case Tag.double_:
        offset++;
        return f64();
      case Tag.int_:
        offset++;
        return zigzag().toDouble();
      default:
        return _mismatch();
    }
  }

  num? readNum() => switch (peek()) {
    Tag.int_ => readInt(),
    Tag.double_ => readDouble(),
    _ => _mismatch(),
  };

  String? readString() {
    if (peek() != Tag.string) return _mismatch();
    offset++;
    return string();
  }

  Uint8List? readBytes() {
    if (peek() != Tag.bytes) return _mismatch();
    offset++;
    return Uint8List.fromList(view(varint()));
  }

  DateTime? readDateTime() {
    final tag = peek();
    if (tag != Tag.dateTimeUtc && tag != Tag.dateTimeLocal) return _mismatch();
    offset++;
    return DateTime.fromMicrosecondsSinceEpoch(zigzag(), isUtc: tag == Tag.dateTimeUtc);
  }

  Duration? readDuration() {
    if (peek() != Tag.duration) return _mismatch();
    offset++;
    return Duration(microseconds: zigzag());
  }

  List<E>? readList<E>(E Function(BytesReader r) element) {
    if (peek() != Tag.list) return _mismatch();
    offset++;
    final n = varint();
    return [for (var i = 0; i < n; i++) element(this)];
  }

  Map<K, V>? readMap<K, V>(K Function(BytesReader r) key, V Function(BytesReader r) value) {
    if (peek() != Tag.map) return _mismatch();
    offset++;
    final n = varint();
    final m = <K, V>{};
    for (var i = 0; i < n; i++) {
      final k = key(this);
      m[k] = value(this);
    }
    return m;
  }

  T? readObject<T>(T Function(RecordReader r) decode) {
    if (peek() != Tag.object) return _mismatch();
    offset++;
    final len = u32();
    final end = offset + len;
    final value = decode(RecordReader(BytesReader(data, offset, end)));
    offset = end;
    return value;
  }

  Object? readDynamic() {
    final tag = u8();
    switch (tag) {
      case Tag.nil:
        return null;
      case Tag.falseValue:
        return false;
      case Tag.trueValue:
        return true;
      case Tag.int_:
        return zigzag();
      case Tag.double_:
        return f64();
      case Tag.string:
        return string();
      case Tag.bytes:
        return Uint8List.fromList(view(varint()));
      case Tag.dateTimeUtc || Tag.dateTimeLocal:
        return DateTime.fromMicrosecondsSinceEpoch(zigzag(), isUtc: tag == Tag.dateTimeUtc);
      case Tag.duration:
        return Duration(microseconds: zigzag());
      case Tag.list:
        final n = varint();
        return [for (var i = 0; i < n; i++) readDynamic()];
      case Tag.map:
        final n = varint();
        final m = <Object?, Object?>{};
        for (var i = 0; i < n; i++) {
          final k = readDynamic();
          m[k] = readDynamic();
        }
        return m;
      case Tag.object:
        offset--;
        return readObject(_recordAsMap);
      default:
        throw FormatException('data_x: unknown value tag $tag');
    }
  }
}

/// An embedded record read without its codec: field id → value.
Map<int, Object?> _recordAsMap(RecordReader r) {
  final m = <int, Object?>{};
  while (r.nextField()) {
    m[r.fieldId] = r.input.readDynamic();
  }
  return m;
}

const _recordVersion = 1;

/// Writes a record: `version u8 | count u16 | (field id u16 | tagged value)*`.
/// Null fields are omitted.
final class RecordWriter(final BytesWriter out) {
  int _countAt = 0;
  int _count = 0;

  this {
    out.u8(_recordVersion);
    _countAt = out.reserve(2);
  }

  /// Starts field [id]; write its tagged value next.
  BytesWriter field(int id) {
    out.u16(id);
    _count++;
    return out;
  }

  void end() => out.patchU16(_countAt, _count);
}

/// Iterates the fields of a record. Call [nextField], then read the value from
/// [input] (or call [skip] for fields you do not know).
final class RecordReader(final BytesReader input) {
  int _count = 0;
  int _seen = 0;
  int fieldId = -1;

  this {
    if (input.isAtEnd) return;
    final version = input.u8();
    if (version != _recordVersion) {
      throw FormatException('data_x: unsupported record version $version');
    }
    _count = input.u16();
  }

  static RecordReader of(Uint8List bytes) => RecordReader(BytesReader(bytes));

  /// An empty record: decoding it yields the defaults of every field.
  static RecordReader empty() => RecordReader(BytesReader(Uint8List(0)));

  bool nextField() {
    if (_seen >= _count) return false;
    _seen++;
    fieldId = input.u16();
    return true;
  }

  void skip() => input.skipValue();
}
