import 'dart:math' as math;
import 'dart:typed_data';

import 'coder.dart';
import 'content.dart';
import 'decoding.dart';
import 'delete_set.dart';
import 'doc.dart';
import 'encoding.dart';
import 'id.dart';
import 'item.dart';
import 'lazy.dart';
import 'store.dart';
import 'struct.dart';
import 'transaction.dart';

class ClientStructRefs {
  int index = 0;
  List<AbstractStruct> refs;

  ClientStructRefs(this.refs);
}

class YUpdate {
  static void writeStructs(UpdateEncoder encoder, List<AbstractStruct> structs, int client, int clock) {
    final startClock = math.max(clock, structs[0].id.clock);
    final startNewStructs = StructStore.findIndex(structs, startClock);
    encoder.restEncoder.writeVarUint(structs.length - startNewStructs);
    encoder.writeClient(client);
    encoder.restEncoder.writeVarUint(startClock);
    final firstStruct = structs[startNewStructs];
    firstStruct.write(encoder, startClock - firstStruct.id.clock);
    for (var index = startNewStructs + 1; index < structs.length; index++) {
      structs[index].write(encoder, 0);
    }
  }

  static void writeClientsStructs(UpdateEncoder encoder, StructStore store, Map<int, int> stateVector) {
    final clocks = <int, int>{};
    stateVector.forEach((client, clock) {
      if (store.getState(client) > clock) {
        clocks[client] = clock;
      }
    });
    store.getStateVector().forEach((client, clock) {
      if (!stateVector.containsKey(client)) {
        clocks[client] = 0;
      }
    });
    encoder.restEncoder.writeVarUint(clocks.length);
    final entries = clocks.entries.toList()..sort((first, second) => second.key - first.key);
    for (final entry in entries) {
      writeStructs(encoder, store.clients[entry.key]!, entry.key, entry.value);
    }
  }

  static Map<int, ClientStructRefs> readClientsStructRefs(UpdateDecoder decoder, Doc document) {
    final clientRefs = <int, ClientStructRefs>{};
    final numberOfStateUpdates = decoder.restDecoder.readVarUint();
    for (var updateIndex = 0; updateIndex < numberOfStateUpdates; updateIndex++) {
      final numberOfStructs = decoder.restDecoder.readVarUint();
      final refs = <AbstractStruct>[];
      final client = decoder.readClient();
      var clock = decoder.restDecoder.readVarUint();
      clientRefs[client] = ClientStructRefs(refs);
      for (var structIndex = 0; structIndex < numberOfStructs; structIndex++) {
        final info = decoder.readInfo();
        switch (0x1f & info) {
          case 0:
            final length = decoder.readLength();
            refs.add(GC(ID(client, clock), length));
            clock += length;
          case 10:
            final length = decoder.restDecoder.readVarUint();
            refs.add(Skip(ID(client, clock), length));
            clock += length;
          default:
            final cantCopyParentInfo = (info & (0x40 | 0x80)) == 0;
            final origin = (info & 0x80) == 0x80 ? decoder.readLeftID() : null;
            final rightOrigin = (info & 0x40) == 0x40 ? decoder.readRightID() : null;
            final Object? parent = cantCopyParentInfo
                ? (decoder.readParentInfo() ? document.getType(decoder.readString()) : decoder.readLeftID())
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
            refs.add(struct);
            clock += struct.length;
        }
      }
    }
    return clientRefs;
  }

  static PendingStructs? integrateStructs(
    Transaction transaction,
    StructStore store,
    Map<int, ClientStructRefs> clientsStructRefs,
  ) {
    final stack = <AbstractStruct>[];
    var clientsStructRefsIds = clientsStructRefs.keys.toList()..sort();
    if (clientsStructRefsIds.isEmpty) {
      return null;
    }
    ClientStructRefs? getNextStructTarget() {
      if (clientsStructRefsIds.isEmpty) {
        return null;
      }
      var nextStructsTarget = clientsStructRefs[clientsStructRefsIds.last]!;
      while (nextStructsTarget.refs.length == nextStructsTarget.index) {
        clientsStructRefsIds.removeLast();
        if (clientsStructRefsIds.isNotEmpty) {
          nextStructsTarget = clientsStructRefs[clientsStructRefsIds.last]!;
        } else {
          return null;
        }
      }
      return nextStructsTarget;
    }

    var currentStructsTarget = getNextStructTarget();
    if (currentStructsTarget == null) {
      return null;
    }
    final restStructs = StructStore();
    final missingStateVector = <int, int>{};
    void updateMissingStateVector(int client, int clock) {
      final missingClock = missingStateVector[client];
      if (missingClock == null || missingClock > clock) {
        missingStateVector[client] = clock;
      }
    }

    var stackHead = currentStructsTarget.refs[currentStructsTarget.index++];
    final state = <int, int>{};
    void addStackToRestStructs() {
      for (final item in stack) {
        final client = item.id.client;
        final inapplicableItems = clientsStructRefs[client];
        if (inapplicableItems != null) {
          inapplicableItems.index--;
          restStructs.clients[client] = inapplicableItems.refs.sublist(inapplicableItems.index);
          clientsStructRefs.remove(client);
          inapplicableItems.index = 0;
          inapplicableItems.refs = [];
        } else {
          restStructs.clients[client] = [item];
        }
        clientsStructRefsIds = clientsStructRefsIds.where((element) => element != client).toList();
      }
      stack.clear();
    }

    while (true) {
      if (stackHead is! Skip) {
        final head = stackHead;
        final localClock = state.putIfAbsent(head.id.client, () => store.getState(head.id.client));
        final offset = localClock - head.id.clock;
        if (offset < 0) {
          stack.add(head);
          updateMissingStateVector(head.id.client, head.id.clock - 1);
          addStackToRestStructs();
        } else {
          final missing = head.getMissing(transaction, store);
          if (missing != null) {
            stack.add(head);
            final structRefs = clientsStructRefs[missing] ?? ClientStructRefs([]);
            if (structRefs.refs.length == structRefs.index) {
              updateMissingStateVector(missing, store.getState(missing));
              addStackToRestStructs();
            } else {
              stackHead = structRefs.refs[structRefs.index++];
              continue;
            }
          } else if (offset == 0 || offset < head.length) {
            head.integrate(transaction, offset);
            state[head.id.client] = head.id.clock + head.length;
          }
        }
      }
      if (stack.isNotEmpty) {
        stackHead = stack.removeLast();
      } else if (currentStructsTarget != null && currentStructsTarget.index < currentStructsTarget.refs.length) {
        stackHead = currentStructsTarget.refs[currentStructsTarget.index++];
      } else {
        currentStructsTarget = getNextStructTarget();
        if (currentStructsTarget == null) {
          break;
        }
        stackHead = currentStructsTarget.refs[currentStructsTarget.index++];
      }
    }
    if (restStructs.clients.isNotEmpty) {
      final encoder = UpdateEncoder();
      writeClientsStructs(encoder, restStructs, {});
      encoder.restEncoder.writeVarUint(0);
      return PendingStructs(missingStateVector, encoder.toBytes());
    }
    return null;
  }

  static void readUpdate(Decoder decoder, Doc document, [Object? transactionOrigin]) {
    final structDecoder = UpdateDecoder(decoder);
    Transaction.transact(document, (transaction) {
      transaction.local = false;
      var retry = false;
      final store = document.store;
      final structRefs = readClientsStructRefs(structDecoder, document);
      final restStructs = integrateStructs(transaction, store, structRefs);
      final pending = store.pendingStructs;
      if (pending != null) {
        for (final entry in pending.missing.entries) {
          if (entry.value < store.getState(entry.key)) {
            retry = true;
            break;
          }
        }
        if (restStructs != null) {
          restStructs.missing.forEach((client, clock) {
            final missingClock = pending.missing[client];
            if (missingClock == null || missingClock > clock) {
              pending.missing[client] = clock;
            }
          });
          pending.update = mergeUpdates([pending.update, restStructs.update]);
        }
      } else {
        store.pendingStructs = restStructs;
      }
      final deleteSetRest = DeleteSet.readAndApply(structDecoder, transaction, store);
      final pendingDeleteSet = store.pendingDeleteSet;
      if (pendingDeleteSet != null) {
        final pendingDeleteSetUpdate = UpdateDecoder(Decoder(pendingDeleteSet));
        pendingDeleteSetUpdate.restDecoder.readVarUint();
        final deleteSetRestSecond = DeleteSet.readAndApply(pendingDeleteSetUpdate, transaction, store);
        if (deleteSetRest != null && deleteSetRestSecond != null) {
          store.pendingDeleteSet = mergeUpdates([deleteSetRest, deleteSetRestSecond]);
        } else {
          store.pendingDeleteSet = deleteSetRest ?? deleteSetRestSecond;
        }
      } else {
        store.pendingDeleteSet = deleteSetRest;
      }
      if (retry) {
        final update = store.pendingStructs!.update;
        store.pendingStructs = null;
        applyUpdate(transaction.document, update);
      }
    }, transactionOrigin, false);
  }

  static void applyUpdate(Doc document, Uint8List update, [Object? transactionOrigin]) {
    readUpdate(Decoder(update), document, transactionOrigin);
  }

  static void writeStateAsUpdate(UpdateEncoder encoder, Doc document, Map<int, int> targetStateVector) {
    writeClientsStructs(encoder, document.store, targetStateVector);
    DeleteSet.fromStructStore(document.store).write(encoder);
  }

  static Uint8List encodeStateAsUpdate(Doc document, [Uint8List? encodedTargetStateVector]) {
    final targetVector = encodedTargetStateVector ?? Uint8List.fromList([0]);
    final encoder = UpdateEncoder();
    writeStateAsUpdate(encoder, document, decodeStateVector(targetVector));
    final updates = <Uint8List>[encoder.toBytes()];
    final pendingDeleteSet = document.store.pendingDeleteSet;
    if (pendingDeleteSet != null) {
      updates.add(pendingDeleteSet);
    }
    final pendingStructs = document.store.pendingStructs;
    if (pendingStructs != null) {
      updates.add(diffUpdate(pendingStructs.update, targetVector));
    }
    return updates.length > 1 ? mergeUpdates(updates) : updates.first;
  }

  static Map<int, int> readStateVector(Decoder decoder) {
    final stateVector = <int, int>{};
    final length = decoder.readVarUint();
    for (var index = 0; index < length; index++) {
      final client = decoder.readVarUint();
      stateVector[client] = decoder.readVarUint();
    }
    return stateVector;
  }

  static Map<int, int> decodeStateVector(Uint8List encodedStateVector) =>
      readStateVector(Decoder(encodedStateVector));

  static void writeStateVector(Encoder encoder, Map<int, int> stateVector) {
    encoder.writeVarUint(stateVector.length);
    final entries = stateVector.entries.toList()..sort((first, second) => second.key - first.key);
    for (final entry in entries) {
      encoder.writeVarUint(entry.key);
      encoder.writeVarUint(entry.value);
    }
  }

  static Uint8List encodeStateVectorFromMap(Map<int, int> stateVector) {
    final encoder = Encoder();
    writeStateVector(encoder, stateVector);
    return encoder.toBytes();
  }

  static Uint8List encodeStateVector(Doc document) => encodeStateVectorFromMap(document.store.getStateVector());

  static Uint8List encodeStateVectorFromUpdate(Uint8List update) {
    final encoder = Encoder();
    final reader = LazyStructReader(UpdateDecoder(Decoder(update)), false);
    var current = reader.current;
    if (current == null) {
      encoder.writeVarUint(0);
      return encoder.toBytes();
    }
    var size = 0;
    final body = Encoder();
    var currentClient = current.id.client;
    var stopCounting = current.id.clock != 0;
    var currentClock = stopCounting ? 0 : current.id.clock + current.length;
    for (; current != null; current = reader.next()) {
      if (currentClient != current.id.client) {
        if (currentClock != 0) {
          size++;
          body.writeVarUint(currentClient);
          body.writeVarUint(currentClock);
        }
        currentClient = current.id.client;
        currentClock = 0;
        stopCounting = current.id.clock != 0;
      }
      if (current is Skip) {
        stopCounting = true;
      }
      if (!stopCounting) {
        currentClock = current.id.clock + current.length;
      }
    }
    if (currentClock != 0) {
      size++;
      body.writeVarUint(currentClient);
      body.writeVarUint(currentClock);
    }
    encoder.writeVarUint(size);
    encoder.writeUint8Array(body.toBytes());
    return encoder.toBytes();
  }

  static Uint8List mergeUpdates(List<Uint8List> updates) {
    if (updates.length == 1) {
      return updates.first;
    }
    final updateDecoders = [for (final update in updates) UpdateDecoder(Decoder(update))];
    var lazyStructDecoders = [for (final decoder in updateDecoders) LazyStructReader(decoder, true)];
    AbstractStruct? currentWrite;
    var currentWriteOffset = 0;
    final updateEncoder = UpdateEncoder();
    final lazyStructEncoder = LazyStructWriter(updateEncoder);
    while (true) {
      lazyStructDecoders = lazyStructDecoders.where((decoder) => decoder.current != null).toList();
      lazyStructDecoders.sort((first, second) {
        final firstCurrent = first.current!;
        final secondCurrent = second.current!;
        if (firstCurrent.id.client == secondCurrent.id.client) {
          final clockDifference = firstCurrent.id.clock - secondCurrent.id.clock;
          if (clockDifference == 0) {
            return firstCurrent.runtimeType == secondCurrent.runtimeType ? 0 : (firstCurrent is Skip ? 1 : -1);
          }
          return clockDifference;
        }
        return secondCurrent.id.client - firstCurrent.id.client;
      });
      if (lazyStructDecoders.isEmpty) {
        break;
      }
      final currentDecoder = lazyStructDecoders.first;
      final firstClient = currentDecoder.current!.id.client;
      if (currentWrite != null) {
        var current = currentDecoder.current;
        var iterated = false;
        while (current != null &&
            current.id.clock + current.length <= currentWrite.id.clock + currentWrite.length &&
            current.id.client >= currentWrite.id.client) {
          current = currentDecoder.next();
          iterated = true;
        }
        if (current == null ||
            current.id.client != firstClient ||
            (iterated && current.id.clock > currentWrite.id.clock + currentWrite.length)) {
          continue;
        }
        if (firstClient != currentWrite.id.client) {
          lazyStructEncoder.writeStruct(currentWrite, currentWriteOffset);
          currentWrite = current;
          currentWriteOffset = 0;
          currentDecoder.next();
        } else {
          if (currentWrite.id.clock + currentWrite.length < current.id.clock) {
            if (currentWrite is Skip) {
              currentWrite.length = current.id.clock + current.length - currentWrite.id.clock;
            } else {
              lazyStructEncoder.writeStruct(currentWrite, currentWriteOffset);
              final difference = current.id.clock - currentWrite.id.clock - currentWrite.length;
              currentWrite = Skip(ID(firstClient, currentWrite.id.clock + currentWrite.length), difference);
              currentWriteOffset = 0;
            }
          } else {
            final difference = currentWrite.id.clock + currentWrite.length - current.id.clock;
            if (difference > 0) {
              if (currentWrite is Skip) {
                currentWrite.length -= difference;
              } else {
                current = LazyStructWriter.sliceStruct(current, difference);
              }
            }
            if (!currentWrite.mergeWith(current)) {
              lazyStructEncoder.writeStruct(currentWrite, currentWriteOffset);
              currentWrite = current;
              currentWriteOffset = 0;
              currentDecoder.next();
            }
          }
        }
      } else {
        currentWrite = currentDecoder.current!;
        currentWriteOffset = 0;
        currentDecoder.next();
      }
      for (var next = currentDecoder.current;
          next != null &&
              next.id.client == firstClient &&
              next.id.clock == currentWrite!.id.clock + currentWrite.length &&
              next is! Skip;
          next = currentDecoder.next()) {
        lazyStructEncoder.writeStruct(currentWrite, currentWriteOffset);
        currentWrite = next;
        currentWriteOffset = 0;
      }
    }
    if (currentWrite != null) {
      lazyStructEncoder.writeStruct(currentWrite, currentWriteOffset);
    }
    lazyStructEncoder.finish();
    final deleteSets = [for (final decoder in updateDecoders) DeleteSet.read(decoder)];
    DeleteSet.merge(deleteSets).write(updateEncoder);
    return updateEncoder.toBytes();
  }

  static Uint8List diffUpdate(Uint8List update, Uint8List encodedStateVector) {
    final state = decodeStateVector(encodedStateVector);
    final encoder = UpdateEncoder();
    final lazyStructWriter = LazyStructWriter(encoder);
    final decoder = UpdateDecoder(Decoder(update));
    final reader = LazyStructReader(decoder, false);
    while (reader.current != null) {
      final current = reader.current!;
      final currentClient = current.id.client;
      final stateClock = state[currentClient] ?? 0;
      if (current is Skip) {
        reader.next();
        continue;
      }
      if (current.id.clock + current.length > stateClock) {
        lazyStructWriter.writeStruct(current, math.max(stateClock - current.id.clock, 0));
        reader.next();
        while (reader.current != null && reader.current!.id.client == currentClient) {
          lazyStructWriter.writeStruct(reader.current!, 0);
          reader.next();
        }
      } else {
        while (reader.current != null &&
            reader.current!.id.client == currentClient &&
            reader.current!.id.clock + reader.current!.length <= stateClock) {
          reader.next();
        }
      }
    }
    lazyStructWriter.finish();
    DeleteSet.read(decoder).write(encoder);
    return encoder.toBytes();
  }
}
