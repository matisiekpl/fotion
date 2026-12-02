import 'dart:typed_data';

import 'decoding.dart';
import 'encoding.dart';
import 'id.dart';
import 'json.dart';

class UpdateEncoder {
  Encoder restEncoder = Encoder();

  Uint8List toBytes() => restEncoder.toBytes();

  void resetDeleteSetCurrentValue() {}

  void writeDeleteSetClock(int clock) {
    restEncoder.writeVarUint(clock);
  }

  void writeDeleteSetLength(int length) {
    restEncoder.writeVarUint(length);
  }

  void writeLeftID(ID id) {
    restEncoder.writeVarUint(id.client);
    restEncoder.writeVarUint(id.clock);
  }

  void writeRightID(ID id) {
    restEncoder.writeVarUint(id.client);
    restEncoder.writeVarUint(id.clock);
  }

  void writeClient(int client) {
    restEncoder.writeVarUint(client);
  }

  void writeInfo(int info) {
    restEncoder.writeUint8(info);
  }

  void writeString(String value) {
    restEncoder.writeVarString(value);
  }

  void writeParentInfo(bool isYKey) {
    restEncoder.writeVarUint(isYKey ? 1 : 0);
  }

  void writeTypeRef(int info) {
    restEncoder.writeVarUint(info);
  }

  void writeLength(int length) {
    restEncoder.writeVarUint(length);
  }

  void writeAny(Object? value) {
    restEncoder.writeAny(value);
  }

  void writeBuffer(Uint8List value) {
    restEncoder.writeVarUint8Array(value);
  }

  void writeJson(Object? value) {
    restEncoder.writeVarString(YJson.stringify(value));
  }

  void writeKey(String key) {
    restEncoder.writeVarString(key);
  }
}

class UpdateDecoder {
  final Decoder restDecoder;

  UpdateDecoder(this.restDecoder);

  void resetDeleteSetCurrentValue() {}

  int readDeleteSetClock() => restDecoder.readVarUint();

  int readDeleteSetLength() => restDecoder.readVarUint();

  ID readLeftID() => ID(restDecoder.readVarUint(), restDecoder.readVarUint());

  ID readRightID() => ID(restDecoder.readVarUint(), restDecoder.readVarUint());

  int readClient() => restDecoder.readVarUint();

  int readInfo() => restDecoder.readUint8();

  String readString() => restDecoder.readVarString();

  bool readParentInfo() => restDecoder.readVarUint() == 1;

  int readTypeRef() => restDecoder.readVarUint();

  int readLength() => restDecoder.readVarUint();

  Object? readAny() => restDecoder.readAny();

  Uint8List readBuffer() => restDecoder.readVarUint8Array();

  Object? readJson() => YJson.parse(restDecoder.readVarString());

  String readKey() => restDecoder.readVarString();
}
