import 'dart:convert';
import 'dart:typed_data';

class Encoder {
  final BytesBuilder builder = BytesBuilder();

  int get length => builder.length;

  bool get hasContent => builder.isNotEmpty;

  Uint8List toBytes() => builder.toBytes();

  void writeUint8(int value) {
    builder.addByte(value & 0xff);
  }

  void writeVarUint(int value) {
    var remaining = value;
    while (remaining > 0x7f) {
      builder.addByte(0x80 | (remaining & 0x7f));
      remaining = remaining ~/ 128;
    }
    builder.addByte(remaining & 0x7f);
  }

  void writeVarInt(int value, {bool negativeZero = false}) {
    final isNegative = value < 0 || negativeZero;
    var remaining = value.abs();
    builder.addByte((remaining > 0x3f ? 0x80 : 0) | (isNegative ? 0x40 : 0) | (remaining & 0x3f));
    remaining = remaining ~/ 64;
    while (remaining > 0) {
      builder.addByte((remaining > 0x7f ? 0x80 : 0) | (remaining & 0x7f));
      remaining = remaining ~/ 128;
    }
  }

  void writeVarString(String value) {
    writeVarUint8Array(utf8.encode(value));
  }

  void writeUint8Array(List<int> bytes) {
    builder.add(bytes);
  }

  void writeVarUint8Array(List<int> bytes) {
    writeVarUint(bytes.length);
    builder.add(bytes);
  }

  void writeFloat32(double value) {
    final data = ByteData(4)..setFloat32(0, value);
    builder.add(data.buffer.asUint8List());
  }

  void writeFloat64(double value) {
    final data = ByteData(8)..setFloat64(0, value);
    builder.add(data.buffer.asUint8List());
  }

  void writeBigInt64(BigInt value) {
    final data = ByteData(8)..setInt64(0, value.toSigned(64).toInt());
    builder.add(data.buffer.asUint8List());
  }

  static bool isFloat32(double value) {
    final list = Float32List(1);
    list[0] = value;
    return list[0] == value || (value.isNaN && list[0].isNaN);
  }

  void writeNumber(num value) {
    final isIntegral = value is int || (value.isFinite && value == value.truncateToDouble());
    if (isIntegral && value.abs() <= 0x7fffffff) {
      writeUint8(125);
      writeVarInt(value.toInt(), negativeZero: value is double && value == 0 && value.isNegative);
    } else if (isFloat32(value.toDouble())) {
      writeUint8(124);
      writeFloat32(value.toDouble());
    } else {
      writeUint8(123);
      writeFloat64(value.toDouble());
    }
  }

  void writeAny(Object? data) {
    if (data is String) {
      writeUint8(119);
      writeVarString(data);
    } else if (data is num) {
      writeNumber(data);
    } else if (data is BigInt) {
      writeUint8(122);
      writeBigInt64(data);
    } else if (data == null) {
      writeUint8(126);
    } else if (data is Uint8List) {
      writeUint8(116);
      writeVarUint8Array(data);
    } else if (data is List) {
      writeUint8(117);
      writeVarUint(data.length);
      for (final element in data) {
        writeAny(element);
      }
    } else if (data is Map) {
      writeUint8(118);
      writeVarUint(data.length);
      data.forEach((key, value) {
        writeVarString(key.toString());
        writeAny(value);
      });
    } else if (data is bool) {
      writeUint8(data ? 120 : 121);
    } else {
      writeUint8(127);
    }
  }
}
