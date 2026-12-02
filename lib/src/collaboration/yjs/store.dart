import 'dart:typed_data';

import 'id.dart';
import 'item.dart';
import 'struct.dart';
import 'transaction.dart';

class PendingStructs {
  final Map<int, int> missing;
  Uint8List update;

  PendingStructs(this.missing, this.update);
}

class StructStore {
  final Map<int, List<AbstractStruct>> clients = {};
  PendingStructs? pendingStructs;
  Uint8List? pendingDeleteSet;

  Map<int, int> getStateVector() {
    final stateVector = <int, int>{};
    clients.forEach((client, structs) {
      final struct = structs.last;
      stateVector[client] = struct.id.clock + struct.length;
    });
    return stateVector;
  }

  int getState(int client) {
    final structs = clients[client];
    if (structs == null) {
      return 0;
    }
    final lastStruct = structs.last;
    return lastStruct.id.clock + lastStruct.length;
  }

  void integrityCheck() {
    clients.forEach((client, structs) {
      for (var index = 1; index < structs.length; index++) {
        final left = structs[index - 1];
        final right = structs[index];
        if (left.id.clock + left.length != right.id.clock) {
          throw StateError('StructStore failed integrity check');
        }
      }
    });
  }

  void addStruct(AbstractStruct struct) {
    final structs = clients[struct.id.client];
    if (structs == null) {
      clients[struct.id.client] = [struct];
      return;
    }
    final lastStruct = structs.last;
    if (lastStruct.id.clock + lastStruct.length != struct.id.clock) {
      throw StateError('Unexpected case');
    }
    structs.add(struct);
  }

  static int findIndex(List<AbstractStruct> structs, int clock) {
    var left = 0;
    var right = structs.length - 1;
    var middle = structs[right];
    var middleClock = middle.id.clock;
    if (middleClock == clock) {
      return right;
    }
    final denominator = middleClock + middle.length - 1;
    var middleIndex = denominator <= 0 ? 0 : (clock * right) ~/ denominator;
    if (middleIndex > right) {
      middleIndex = right;
    }
    if (middleIndex < 0) {
      middleIndex = 0;
    }
    while (left <= right) {
      middle = structs[middleIndex];
      middleClock = middle.id.clock;
      if (middleClock <= clock) {
        if (clock < middleClock + middle.length) {
          return middleIndex;
        }
        left = middleIndex + 1;
      } else {
        right = middleIndex - 1;
      }
      middleIndex = (left + right) ~/ 2;
    }
    throw StateError('Unexpected case');
  }

  AbstractStruct find(ID id) {
    final structs = clients[id.client]!;
    return structs[findIndex(structs, id.clock)];
  }

  static int findIndexCleanStart(Transaction transaction, List<AbstractStruct> structs, int clock) {
    final index = findIndex(structs, clock);
    final struct = structs[index];
    if (struct.id.clock < clock && struct is Item) {
      structs.insert(index + 1, struct.split(transaction, clock - struct.id.clock));
      return index + 1;
    }
    return index;
  }

  AbstractStruct getItemCleanStart(Transaction transaction, ID id) {
    final structs = clients[id.client]!;
    return structs[findIndexCleanStart(transaction, structs, id.clock)];
  }

  AbstractStruct getItemCleanEnd(Transaction transaction, ID id) {
    final structs = clients[id.client]!;
    final index = findIndex(structs, id.clock);
    final struct = structs[index];
    if (id.clock != struct.id.clock + struct.length - 1 && struct is Item) {
      structs.insert(index + 1, struct.split(transaction, id.clock - struct.id.clock + 1));
    }
    return struct;
  }

  void replaceStruct(AbstractStruct struct, AbstractStruct newStruct) {
    final structs = clients[struct.id.client]!;
    structs[findIndex(structs, struct.id.clock)] = newStruct;
  }

  static void iterateStructs(
    Transaction transaction,
    List<AbstractStruct> structs,
    int clockStart,
    int length,
    void Function(AbstractStruct struct) callback,
  ) {
    if (length == 0) {
      return;
    }
    final clockEnd = clockStart + length;
    var index = findIndexCleanStart(transaction, structs, clockStart);
    AbstractStruct struct;
    do {
      struct = structs[index++];
      if (clockEnd < struct.id.clock + struct.length) {
        findIndexCleanStart(transaction, structs, clockEnd);
      }
      callback(struct);
    } while (index < structs.length && structs[index].id.clock < clockEnd);
  }
}
