import 'dart:typed_data';

import 'bytes.dart';
import 'value.dart';

/// Binary codec for values of type [T]. Generated for `@Entity` and `@Embedded`
/// classes; [DynamicCodec] covers primitives, lists and maps.
abstract interface class DataXCodec<T> {
  void encode(T value, BytesWriter w);

  T decode(BytesReader r);
}

/// Codec for dynamic values: null, bool, int, double, String, Uint8List,
/// DateTime, Duration, and Lists/Maps of those. Maps whose keys are all strings
/// decode as `Map<String, Object?>`, other maps as `Map<Object?, Object?>`.
/// Base of codecs whose `decode` copies everything it keeps out of its input
/// (generated codecs and [DynamicCodec]), so data_x may decode them straight
/// from native memory instead of copying each value first. For generated code;
/// a hand-written codec should implement [DataXCodec] directly.
abstract class const $DxCodec<T>() implements DataXCodec<T> {
  /// Whether decoded values are deeply immutable, so reads may share one
  /// instance through the object cache (generated when it holds).
  bool get immutable => false;

  /// Whether [value] in particular may be shared between reads.
  bool shareable(T value) => immutable;
}

final class const DynamicCodec<T>() extends $DxCodec<T> {
  @override
  void encode(T value, BytesWriter w) => w.writeDynamic(value);

  @override
  T decode(BytesReader r) => _stringKeyed(r.readDynamic()) as T;

  /// Scalars only: lists, maps and bytes are mutable.
  @override
  bool shareable(T value) =>
      value == null || value is bool || value is num || value is String || value is DateTime || value is Duration;
}

Object? _stringKeyed(Object? v) {
  switch (v) {
    case Uint8List():
      return v;
    case Map<Object?, Object?> m when m.keys.every((k) => k is String):
      return <String, Object?>{for (final e in m.entries) e.key as String: _stringKeyed(e.value)};
    case Map<Object?, Object?> m:
      return {for (final e in m.entries) e.key: _stringKeyed(e.value)};
    case List<Object?> l:
      return [for (final e in l) _stringKeyed(e)];
    default:
      return v;
  }
}

/// Encodes [value] with [codec] into a fresh byte list.
Uint8List encodeWith<T>(DataXCodec<T> codec, T value) {
  final w = BytesWriter();
  codec.encode(value, w);
  return w.toBytes();
}

T decodeWith<T>(DataXCodec<T> codec, Uint8List bytes) => codec.decode(BytesReader(bytes));
