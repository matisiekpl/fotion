import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

void main() {
  final cases = (YjsFixtures.json('primitives.json') as List).cast<Map<String, Object?>>();

  Uint8List encode(Map<String, Object?> entry) {
    final encoder = Encoder();
    final value = entry['value'];
    switch (entry['kind']) {
      case 'varUint':
        encoder.writeVarUint(value as int);
      case 'varInt':
        encoder.writeVarInt(value as int);
      case 'varString':
        encoder.writeVarString(value as String);
      case 'any':
        encoder.writeAny(value);
      case 'anyBytes':
        encoder.writeAny(Uint8List.fromList((value as List).cast<int>()));
      case 'anyBigInt':
        encoder.writeAny(BigInt.parse(value as String));
    }
    return encoder.toBytes();
  }

  Object? decode(Map<String, Object?> entry) {
    final decoder = Decoder(YjsFixtures.fromHex(entry['hex'] as String));
    final result = switch (entry['kind']) {
      'varUint' => decoder.readVarUint(),
      'varInt' => decoder.readVarInt(),
      'varString' => decoder.readVarString(),
      _ => decoder.readAny(),
    };
    expect(decoder.hasContent, isFalse);
    return result;
  }

  group('lib0 primitives', () {
    for (final entry in cases) {
      test('${entry['kind']} ${entry['value']} encodes like lib0', () {
        expect(YjsFixtures.toHex(encode(entry)), entry['hex']);
      });

      test('${entry['kind']} ${entry['value']} decodes like lib0', () {
        final decoded = decode(entry);
        switch (entry['kind']) {
          case 'anyBytes':
            expect(decoded, (entry['value'] as List).cast<int>());
          case 'anyBigInt':
            expect(decoded, BigInt.parse(entry['value'] as String));
          default:
            expect(YjsFixtures.sameJson(decoded, entry['value']), isTrue, reason: '$decoded');
        }
      });
    }

    test('integral doubles encode as integers like JS numbers', () {
      final fromDouble = Encoder()..writeAny(3.0);
      final fromInt = Encoder()..writeAny(3);
      expect(fromDouble.toBytes(), fromInt.toBytes());
    });

    test('JSON stringify mirrors JS number formatting', () {
      expect(YJson.stringify({'a': 1.0, 'b': 2.5, 'c': null, 'd': 'x"y', 'e': [true]}), '{"a":1,"b":2.5,"c":null,"d":"x\\"y","e":[true]}');
    });

    test('decoder throws on truncated input', () {
      expect(() => Decoder(Uint8List.fromList([0x80])).readVarUint(), throwsFormatException);
    });
  });
}
