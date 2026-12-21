import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
import 'package:data_x_core/src/codec/keys.dart';
import 'package:test/test.dart';

int compareBytes(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}

void main() {
  group('BytesWriter/Reader', () {
    test('roundtrips integers, varints, strings', () {
      final w = BytesWriter(4)
        ..u8(7)
        ..u16(65535)
        ..u32(0xdeadbeef)
        ..u64(-2)
        ..varint(300)
        ..zigzag(-123456789)
        ..zigzag(1 << 62)
        ..f64(3.5)
        ..string('héllo wörld 👋')
        ..string('ascii');
      final r = BytesReader(w.toBytes());
      expect(r.u8(), 7);
      expect(r.u16(), 65535);
      expect(r.u32(), 0xdeadbeef);
      expect(r.u64(), -2);
      expect(r.varint(), 300);
      expect(r.zigzag(), -123456789);
      expect(r.zigzag(), 1 << 62);
      expect(r.f64(), 3.5);
      expect(r.string(), 'héllo wörld 👋');
      expect(r.string(), 'ascii');
      expect(r.isAtEnd, isTrue);
    });

    test('truncated input throws', () {
      expect(() => BytesReader(Uint8List(3)).u32(), throwsFormatException);
    });
  });

  group('dynamic values', () {
    test('roundtrip', () {
      final value = <String, Object?>{
        'n': null,
        'b': true,
        'i': -42,
        'big': 1 << 60,
        'd': 1.25,
        's': 'text',
        'bytes': Uint8List.fromList([1, 2, 3]),
        'when': DateTime.utc(2026, 12, 18, 10, 30),
        'local': DateTime(2026, 1, 2, 3, 4, 5, 6, 7),
        'dur': const Duration(minutes: 3),
        'list': [1, 'two', 3.0, null],
        'nested': {
          'x': [
            {'y': 1},
          ],
        },
        'intKeys': {1: 'a', 2: 'b'},
      };
      final decoded = decodeWith(const DynamicCodec<Object?>(), encodeWith(const DynamicCodec<Object?>(), value));
      expect(decoded, equals(value));
      expect(decoded, isA<Map<String, Object?>>());
      expect((decoded as Map)['intKeys'], isA<Map<Object?, Object?>>());
    });

    test('unsupported types are rejected', () {
      expect(() => encodeWith(const DynamicCodec<Object?>(), Object()), throwsArgumentError);
    });
  });

  group('records', () {
    test('unknown fields are skipped and types read leniently', () {
      final w = BytesWriter();
      final rw = RecordWriter(w);
      rw.field(1).writeString('kept');
      rw.field(99).writeDynamic({'future': 'field'});
      rw.field(2).writeInt(7);
      rw.field(3).writeString('not a number');
      rw.end();

      final r = RecordReader.of(w.toBytes());
      String? s;
      double? d;
      int? i;
      while (r.nextField()) {
        switch (r.fieldId) {
          case 1:
            s = r.input.readString();
          case 2:
            d = r.input.readDouble(); // int widened to double
          case 3:
            i = r.input.readInt(); // incompatible type: null
          default:
            r.skip();
        }
      }
      expect((s, d, i), ('kept', 7.0, null));
    });

    test('empty record decodes to no fields', () {
      expect(RecordReader.empty().nextField(), isFalse);
    });
  });

  group('order-preserving keys', () {
    test('box keys keep numeric and string order', () {
      final ints = [-1 << 62, -5, -1, 0, 1, 7, 1 << 40];
      final enc = ints.map(encodeBoxKey).toList();
      for (var i = 1; i < enc.length; i++) {
        expect(compareBytes(enc[i - 1], enc[i]), lessThan(0));
      }
      for (final v in [...ints, '', 'a', 'é', 'zz']) {
        expect(decodeBoxKey(encodeBoxKey(v)), v);
      }
      expect(compareBytes(encodeBoxKey(1 << 40), encodeBoxKey('')), lessThan(0));
    });

    test('index values sort like their Dart values and are prefix-free', () {
      final doubles = [double.negativeInfinity, -1e10, -1.5, -0.0, 0.0, 1e-300, 2.5, double.infinity];
      final strings = ['', 'a', 'a\u0000', 'a\u0000b', 'ab', 'b', 'é'];
      Uint8List d(double v) => indexKey((w) => w.indexDouble(v));
      Uint8List s(String v) => indexKey((w) => w.indexString(v));
      for (var i = 1; i < doubles.length; i++) {
        expect(compareBytes(d(doubles[i - 1]), d(doubles[i])), lessThanOrEqualTo(0), reason: '${doubles[i]}');
      }
      for (var i = 1; i < strings.length; i++) {
        final a = s(strings[i - 1]), b = s(strings[i]);
        expect(compareBytes(a, b), lessThan(0), reason: strings[i]);
        // prefix-free: no encoded value is a prefix of another
        expect(b.length >= a.length && compareBytes(a, Uint8List.sublistView(b, 0, a.length)) == 0, isFalse);
      }
      expect(compareBytes(indexKey((w) => w.indexInt(-3)), indexKey((w) => w.indexInt(2))), lessThan(0));
    });

    test('string prefix range covers exactly the prefixed values', () {
      final (lower, upper) = stringPrefixRange('ab');
      bool inRange(String v) {
        final k = indexKey((w) => w.indexString(v));
        return compareBytes(k, lower) >= 0 && (upper == null || compareBytes(k, upper) < 0);
      }

      expect(['ab', 'abc', 'ab\u0000'].every(inRange), isTrue);
      expect(['a', 'aa', 'b', 'ac'].any(inRange), isFalse);
    });

    test('oversized index keys are rejected', () {
      expect(() => indexKey((w) => w.indexString('x' * 2000)), throwsArgumentError);
    });
  });
}
