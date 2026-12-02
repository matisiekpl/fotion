import 'dart:math' as math;
import 'dart:typed_data';

import 'coder.dart';
import 'id.dart';
import 'item.dart';
import 'store.dart';
import 'struct.dart';
import 'transaction.dart';

class DeleteItem {
  final int clock;
  final int length;

  DeleteItem(this.clock, this.length);
}

class DeleteSet {
  final Map<int, List<DeleteItem>> clients = {};

  void iterateDeletedStructs(Transaction transaction, void Function(AbstractStruct struct) callback) {
    clients.forEach((client, deletes) {
      final structs = transaction.document.store.clients[client];
      if (structs == null) {
        return;
      }
      final lastStruct = structs.last;
      final clockState = lastStruct.id.clock + lastStruct.length;
      for (var index = 0; index < deletes.length && deletes[index].clock < clockState; index++) {
        final deleteItem = deletes[index];
        StructStore.iterateStructs(transaction, structs, deleteItem.clock, deleteItem.length, callback);
      }
    });
  }

  static int? findIndex(List<DeleteItem> items, int clock) {
    var left = 0;
    var right = items.length - 1;
    while (left <= right) {
      final middleIndex = (left + right) ~/ 2;
      final middle = items[middleIndex];
      if (middle.clock <= clock) {
        if (clock < middle.clock + middle.length) {
          return middleIndex;
        }
        left = middleIndex + 1;
      } else {
        right = middleIndex - 1;
      }
    }
    return null;
  }

  bool isDeleted(ID id) {
    final items = clients[id.client];
    return items != null && findIndex(items, id.clock) != null;
  }

  void sortAndMerge() {
    clients.forEach((client, deletes) {
      deletes.sort((first, second) => first.clock - second.clock);
      var target = 1;
      for (var index = 1; index < deletes.length; index++) {
        final left = deletes[target - 1];
        final right = deletes[index];
        if (left.clock + left.length >= right.clock) {
          deletes[target - 1] =
              DeleteItem(left.clock, math.max(left.length, right.clock + right.length - left.clock));
        } else {
          if (target < index) {
            deletes[target] = right;
          }
          target++;
        }
      }
      if (deletes.isNotEmpty) {
        deletes.removeRange(target, deletes.length);
      }
    });
  }

  static DeleteSet merge(List<DeleteSet> deleteSets) {
    final merged = DeleteSet();
    for (var setIndex = 0; setIndex < deleteSets.length; setIndex++) {
      deleteSets[setIndex].clients.forEach((client, deletesLeft) {
        if (!merged.clients.containsKey(client)) {
          final deletes = List<DeleteItem>.of(deletesLeft);
          for (var index = setIndex + 1; index < deleteSets.length; index++) {
            deletes.addAll(deleteSets[index].clients[client] ?? const []);
          }
          merged.clients[client] = deletes;
        }
      });
    }
    merged.sortAndMerge();
    return merged;
  }

  void add(int client, int clock, int length) {
    clients.putIfAbsent(client, () => []).add(DeleteItem(clock, length));
  }

  static DeleteSet fromStructStore(StructStore store) {
    final deleteSet = DeleteSet();
    store.clients.forEach((client, structs) {
      final items = <DeleteItem>[];
      for (var index = 0; index < structs.length; index++) {
        final struct = structs[index];
        if (struct.deleted) {
          final clock = struct.id.clock;
          var length = struct.length;
          while (index + 1 < structs.length && structs[index + 1].deleted) {
            index++;
            length += structs[index].length;
          }
          items.add(DeleteItem(clock, length));
        }
      }
      if (items.isNotEmpty) {
        deleteSet.clients[client] = items;
      }
    });
    return deleteSet;
  }

  void write(UpdateEncoder encoder) {
    encoder.restEncoder.writeVarUint(clients.length);
    final entries = clients.entries.toList()..sort((first, second) => second.key - first.key);
    for (final entry in entries) {
      encoder.resetDeleteSetCurrentValue();
      encoder.restEncoder.writeVarUint(entry.key);
      encoder.restEncoder.writeVarUint(entry.value.length);
      for (final item in entry.value) {
        encoder.writeDeleteSetClock(item.clock);
        encoder.writeDeleteSetLength(item.length);
      }
    }
  }

  static DeleteSet read(UpdateDecoder decoder) {
    final deleteSet = DeleteSet();
    final clientCount = decoder.restDecoder.readVarUint();
    for (var clientIndex = 0; clientIndex < clientCount; clientIndex++) {
      decoder.resetDeleteSetCurrentValue();
      final client = decoder.restDecoder.readVarUint();
      final deleteCount = decoder.restDecoder.readVarUint();
      if (deleteCount > 0) {
        final items = deleteSet.clients.putIfAbsent(client, () => []);
        for (var index = 0; index < deleteCount; index++) {
          items.add(DeleteItem(decoder.readDeleteSetClock(), decoder.readDeleteSetLength()));
        }
      }
    }
    return deleteSet;
  }

  static Uint8List? readAndApply(UpdateDecoder decoder, Transaction transaction, StructStore store) {
    final unapplied = DeleteSet();
    final clientCount = decoder.restDecoder.readVarUint();
    for (var clientIndex = 0; clientIndex < clientCount; clientIndex++) {
      decoder.resetDeleteSetCurrentValue();
      final client = decoder.restDecoder.readVarUint();
      final deleteCount = decoder.restDecoder.readVarUint();
      final structs = store.clients[client] ?? <AbstractStruct>[];
      final state = store.getState(client);
      for (var deleteIndex = 0; deleteIndex < deleteCount; deleteIndex++) {
        final clock = decoder.readDeleteSetClock();
        final clockEnd = clock + decoder.readDeleteSetLength();
        if (clock < state) {
          if (state < clockEnd) {
            unapplied.add(client, state, clockEnd - state);
          }
          var index = StructStore.findIndex(structs, clock);
          var struct = structs[index];
          if (!struct.deleted && struct.id.clock < clock) {
            structs.insert(index + 1, (struct as Item).split(transaction, clock - struct.id.clock));
            index++;
          }
          while (index < structs.length) {
            struct = structs[index++];
            if (struct.id.clock < clockEnd) {
              if (!struct.deleted) {
                final item = struct as Item;
                if (clockEnd < item.id.clock + item.length) {
                  structs.insert(index, item.split(transaction, clockEnd - item.id.clock));
                }
                item.delete(transaction);
              }
            } else {
              break;
            }
          }
        } else {
          unapplied.add(client, clock, clockEnd - clock);
        }
      }
    }
    if (unapplied.clients.isNotEmpty) {
      final encoder = UpdateEncoder();
      encoder.restEncoder.writeVarUint(0);
      unapplied.write(encoder);
      return encoder.toBytes();
    }
    return null;
  }

  bool equals(DeleteSet other) {
    if (clients.length != other.clients.length) {
      return false;
    }
    for (final entry in clients.entries) {
      final otherItems = other.clients[entry.key];
      if (otherItems == null || otherItems.length != entry.value.length) {
        return false;
      }
      for (var index = 0; index < otherItems.length; index++) {
        if (entry.value[index].clock != otherItems[index].clock ||
            entry.value[index].length != otherItems[index].length) {
          return false;
        }
      }
    }
    return true;
  }
}
