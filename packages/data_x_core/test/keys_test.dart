import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';
// ignore: implementation_imports
import 'package:data_x_core/src/codec/keys.dart' show decodeBoxKey, encodeBoxKey;
import 'package:test/test.dart';

/// The index string encoding as specified (CLAUDE.md §6): tag 05, UTF-8 with
/// 00 escaped as 00 FF, terminator 00 00. The fast path must match it exactly.
Uint8List referenceIndexString(String v) {
  final out = <int>[0x05];
  for (final b in utf8.encode(v)) {
    out.add(b);
    if (b == 0) out.add(0xff);
  }
  return Uint8List.fromList([...out, 0, 0]);
}

Uint8List encodeBoxKeyForTest(String s) => encodeBoxKey(s);
Object decodeBoxKeyForTest(Uint8List k) => decodeBoxKey(k);

void main() {
  test('index string keys are byte-identical to the specified encoding', () {
    final random = Random(7);
    const alphabet = ['a', 'Z', '0', ' ', '\u0000', '\u007f', 'é', 'ğ', '€', '漢', '😀', '\u0080', '\uffff'];
    final samples = <String>[
      '',
      'ascii only',
      '\u0000',
      'a\u0000b',
      'İstanbul',
      for (var i = 0; i < 5000; i++)
        [for (var j = random.nextInt(24); j > 0; j--) alphabet[random.nextInt(alphabet.length)]].join(),
    ];
    for (final s in samples) {
      expect(indexKey((w) => w.indexString(s)), referenceIndexString(s), reason: jsonEncode(s));
    }
  });

  test('box String keys are tag 02 + UTF-8, ASCII fast path included', () {
    final random = Random(11);
    const alphabet = ['a', 'Z', '0', '\u0000', '\u007f', 'é', '漢', '😀', '\u0080'];
    for (var i = 0; i < 5000; i++) {
      final s = [for (var j = random.nextInt(20); j > 0; j--) alphabet[random.nextInt(alphabet.length)]].join();
      final key = encodeBoxKeyForTest(s);
      expect(key, [0x02, ...utf8.encode(s)], reason: jsonEncode(s));
      expect(decodeBoxKeyForTest(key), s);
    }
  });

  test('index keys stay independent when nested or kept', () {
    final a = indexKey((w) {
      w.indexInt(1);
      // A nested call must not clobber the outer key.
      expect(indexKey((x) => x.indexString('inner')), referenceIndexString('inner'));
      w.indexString('outer');
    });
    final b = indexKey((w) => w.indexString('second'));
    expect(a, [...(BytesWriter()..indexInt(1)).view, ...referenceIndexString('outer')]);
    expect(b, referenceIndexString('second'));
    expect(() => indexKey((w) => w.indexString('x' * 1200)), throwsArgumentError);
    expect(indexKey((w) => w.indexString('after error')), referenceIndexString('after error'));
  });
}
