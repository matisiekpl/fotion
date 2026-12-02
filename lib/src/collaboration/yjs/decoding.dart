import 'dart:convert';
import 'dart:typed_data';

class Decoder {
  final Uint8List bytes;
  int position = 0;

  Decoder(this.bytes);

  bool get hasContent => position != bytes.length;

  int readUint8() {
    if (position >= bytes.length) {
      throw const FormatException('Unexpected end of array');
    }
    return bytes[position++];
  }

  int readVarUint() {
    var number = 0;
    var multiplier = 1;
    while (position < bytes.length) {
      final byte = bytes[position++];
      number = number + (byte & 0x7f) * multiplier;
      multiplier *= 128;
      if (byte < 0x80) {
        return number;
      }
      if (number > 9007199254740991) {
        throw const FormatException('Integer out of range');
      }
    }
    throw const FormatException('Unexpected end of array');
  }

  int readVarInt() {
    var byte = readUint8();
    var number = byte & 0x3f;
    var multiplier = 64;
    final sign = (byte & 0x40) > 0 ? -1 : 1;
    if ((byte & 0x80) == 0) {
      return sign * number;
    }
    while (position < bytes.length) {
      byte = bytes[position++];
      number = number + (byte & 0x7f) * multiplier;
      multiplier *= 128;
      if (byte < 0x80) {
        return sign * number;
      }
      if (number > 9007199254740991) {
        throw const FormatException('Integer out of range');
      }
    }
    throw const FormatException('Unexpected end of array');
  }

  Uint8List readUint8Array(int length) {
    if (position + length > bytes.length) {
      throw const FormatException('Unexpected end of array');
    }
    final result = Uint8List.fromList(bytes.sublist(position, position + length));
    position += length;
    return result;
  }

  Uint8List readVarUint8Array() => readUint8Array(readVarUint());

  Uint8List readTailAsUint8Array() => readUint8Array(bytes.length - position);

  String readVarString() => utf8.decode(readVarUint8Array(), allowMalformed: true);

  double readFloat32() {
    final data = ByteData.sublistView(readUint8Array(4));
    return data.getFloat32(0);
  }

  double readFloat64() {
    final data = ByteData.sublistView(readUint8Array(8));
    return data.getFloat64(0);
  }

  BigInt readBigInt64() {
    final data = ByteData.sublistView(readUint8Array(8));
    return BigInt.from(data.getInt64(0));
  }

  Object? readAny() {
    final type = readUint8();
    switch (type) {
      case 127:
      case 126:
        return null;
      case 125:
        return readVarInt();
      case 124:
        return readFloat32();
      case 123:
        return readFloat64();
      case 122:
        return readBigInt64();
      case 121:
        return false;
      case 120:
        return true;
      case 119:
        return readVarString();
      case 118:
        final length = readVarUint();
        final result = <String, Object?>{};
        for (var index = 0; index < length; index++) {
          final key = readVarString();
          result[key] = readAny();
        }
        return result;
      case 117:
        final length = readVarUint();
        final result = <Object?>[];
        for (var index = 0; index < length; index++) {
          result.add(readAny());
        }
        return result;
      case 116:
        return readVarUint8Array();
      default:
        throw FormatException('Unknown any type $type');
    }
  }
}
