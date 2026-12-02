import 'dart:typed_data';

import 'coder.dart';
import 'content.dart';
import 'encoding.dart';
import 'id.dart';
import 'item.dart';
import 'struct.dart';

class LazyStructReader {
  final UpdateDecoder decoder;
  final bool filterSkips;
  AbstractStruct? current;
  int remainingClients = 0;
  int remainingStructs = 0;
  int client = 0;
  int clock = 0;

  LazyStructReader(this.decoder, this.filterSkips) {
    remainingClients = decoder.restDecoder.readVarUint();
    next();
  }

  AbstractStruct? readStruct() {
    while (remainingStructs == 0) {
      if (remainingClients == 0) {
        return null;
      }
      remainingClients--;
      remainingStructs = decoder.restDecoder.readVarUint();
      client = decoder.readClient();
      clock = decoder.restDecoder.readVarUint();
    }
    remainingStructs--;
    final info = decoder.readInfo();
    if (info == 10) {
      final length = decoder.restDecoder.readVarUint();
      final struct = Skip(ID(client, clock), length);
      clock += length;
      return struct;
    }
    if ((0x1f & info) != 0) {
      final cantCopyParentInfo = (info & (0x40 | 0x80)) == 0;
      final origin = (info & 0x80) == 0x80 ? decoder.readLeftID() : null;
      final rightOrigin = (info & 0x40) == 0x40 ? decoder.readRightID() : null;
      final Object? parent = cantCopyParentInfo
          ? (decoder.readParentInfo() ? decoder.readString() : decoder.readLeftID())
          : null;
      final parentSub = cantCopyParentInfo && (info & 0x20) == 0x20 ? decoder.readString() : null;
      final struct = Item(
        ID(client, clock),
        null,
        origin,
        null,
        rightOrigin,
        parent,
        parentSub,
        AbstractContent.read(decoder, info),
      );
      clock += struct.length;
      return struct;
    }
    final length = decoder.readLength();
    final struct = GC(ID(client, clock), length);
    clock += length;
    return struct;
  }

  AbstractStruct? next() {
    do {
      current = readStruct();
    } while (filterSkips && current is Skip);
    return current;
  }
}

class LazyStructWriter {
  int currentClient = 0;
  int startClock = 0;
  int written = 0;
  final UpdateEncoder encoder;
  final List<(int, Uint8List)> clientStructs = [];

  LazyStructWriter(this.encoder);

  static AbstractStruct sliceStruct(AbstractStruct left, int difference) {
    final client = left.id.client;
    final clock = left.id.clock;
    if (left is GC) {
      return GC(ID(client, clock + difference), left.length - difference);
    }
    if (left is Skip) {
      return Skip(ID(client, clock + difference), left.length - difference);
    }
    final leftItem = left as Item;
    return Item(
      ID(client, clock + difference),
      null,
      ID(client, clock + difference - 1),
      null,
      leftItem.rightOrigin,
      leftItem.parent,
      leftItem.parentSub,
      leftItem.content.splice(difference),
    );
  }

  void flush() {
    if (written > 0) {
      clientStructs.add((written, encoder.restEncoder.toBytes()));
      encoder.restEncoder = Encoder();
      written = 0;
    }
  }

  void writeStruct(AbstractStruct struct, int offset) {
    if (written > 0 && currentClient != struct.id.client) {
      flush();
    }
    if (written == 0) {
      currentClient = struct.id.client;
      encoder.writeClient(struct.id.client);
      encoder.restEncoder.writeVarUint(struct.id.clock + offset);
    }
    struct.write(encoder, offset);
    written++;
  }

  void finish() {
    flush();
    final restEncoder = encoder.restEncoder;
    restEncoder.writeVarUint(clientStructs.length);
    for (final (count, bytes) in clientStructs) {
      restEncoder.writeVarUint(count);
      restEncoder.writeUint8Array(bytes);
    }
  }
}
