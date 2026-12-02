import 'dart:math' as math;

import 'coder.dart';
import 'delete_set.dart';
import 'doc.dart';
import 'event.dart';
import 'id.dart';
import 'item.dart';
import 'observable.dart';
import 'store.dart';
import 'struct.dart';
import 'types/abstract.dart';
import 'types/text.dart';
import 'update.dart';

class Transaction {
  final Doc document;
  final DeleteSet deleteSet = DeleteSet();
  final Map<int, int> beforeState;
  Map<int, int> afterState = {};
  final Map<AbstractType, Set<String?>> changed = {};
  final Map<AbstractType, List<YEvent>> changedParentTypes = {};
  final List<AbstractStruct> mergeStructs = [];
  final Object? origin;
  final Map<Object?, Object?> meta = {};
  bool local;
  bool needFormattingCleanup = false;

  Transaction(this.document, this.origin, this.local) : beforeState = document.store.getStateVector();

  ID nextID() => ID(document.clientID, document.store.getState(document.clientID));

  void addChangedType(AbstractType type, String? parentSub) {
    final item = type.item;
    if (item == null || (item.id.clock < (beforeState[item.id.client] ?? 0) && !item.deleted)) {
      changed.putIfAbsent(type, () => <String?>{}).add(parentSub);
    }
  }

  bool writeUpdateMessage(UpdateEncoder encoder) {
    final stateChanged = afterState.entries.any((entry) => beforeState[entry.key] != entry.value);
    if (deleteSet.clients.isEmpty && !stateChanged) {
      return false;
    }
    deleteSet.sortAndMerge();
    YUpdate.writeClientsStructs(encoder, document.store, beforeState);
    deleteSet.write(encoder);
    return true;
  }

  static int tryToMergeWithLefts(List<AbstractStruct> structs, int position) {
    var index = position;
    while (index > 0) {
      final right = structs[index];
      final left = structs[index - 1];
      if (left.deleted == right.deleted && left.runtimeType == right.runtimeType && left.mergeWith(right)) {
        if (right is Item && right.parentSub != null && right.parentType.typeMap[right.parentSub] == right) {
          right.parentType.typeMap[right.parentSub!] = left as Item;
        }
        index--;
        continue;
      }
      break;
    }
    final merged = position - index;
    if (merged > 0) {
      structs.removeRange(position + 1 - merged, position + 1);
    }
    return merged;
  }

  static void tryGcDeleteSet(DeleteSet deleteSet, StructStore store, bool Function(Item item) gcFilter) {
    for (final entry in deleteSet.clients.entries) {
      final structs = store.clients[entry.key]!;
      final deleteItems = entry.value;
      for (var deleteIndex = deleteItems.length - 1; deleteIndex >= 0; deleteIndex--) {
        final deleteItem = deleteItems[deleteIndex];
        final endDeleteItemClock = deleteItem.clock + deleteItem.length;
        for (var structIndex = StructStore.findIndex(structs, deleteItem.clock);
            structIndex < structs.length && structs[structIndex].id.clock < endDeleteItemClock;
            structIndex++) {
          final struct = structs[structIndex];
          if (deleteItem.clock + deleteItem.length <= struct.id.clock) {
            break;
          }
          if (struct is Item && struct.deleted && !struct.keep && gcFilter(struct)) {
            struct.gc(store, false);
          }
        }
      }
    }
  }

  static void tryMergeDeleteSet(DeleteSet deleteSet, StructStore store) {
    deleteSet.clients.forEach((client, deleteItems) {
      final structs = store.clients[client]!;
      for (var deleteIndex = deleteItems.length - 1; deleteIndex >= 0; deleteIndex--) {
        final deleteItem = deleteItems[deleteIndex];
        final mostRightIndexToCheck = math.min(
          structs.length - 1,
          1 + StructStore.findIndex(structs, deleteItem.clock + deleteItem.length - 1),
        );
        for (var structIndex = mostRightIndexToCheck;
            structIndex > 0 && structs[structIndex].id.clock >= deleteItem.clock;) {
          structIndex -= 1 + tryToMergeWithLefts(structs, structIndex);
        }
      }
    });
  }

  static void tryGc(DeleteSet deleteSet, StructStore store, bool Function(Item item) gcFilter) {
    tryGcDeleteSet(deleteSet, store, gcFilter);
    tryMergeDeleteSet(deleteSet, store);
  }

  static void cleanupTransactions(List<Transaction> transactionCleanups, int index) {
    if (index >= transactionCleanups.length) {
      return;
    }
    final transaction = transactionCleanups[index];
    final document = transaction.document;
    final store = document.store;
    final deleteSet = transaction.deleteSet;
    final mergeStructs = transaction.mergeStructs;
    try {
      deleteSet.sortAndMerge();
      transaction.afterState = store.getStateVector();
      document.onBeforeObserverCalls.emit(transaction);
      final functions = <void Function()>[];
      transaction.changed.forEach((itemType, subs) {
        functions.add(() {
          if (itemType.item == null || !itemType.item!.deleted) {
            itemType.callObserver(transaction, subs);
          }
        });
      });
      functions.add(() {
        transaction.changedParentTypes.forEach((type, events) {
          if (type.deepEventHandler.listeners.isNotEmpty && (type.item == null || !type.item!.deleted)) {
            functions.add(() {
              final filtered = events
                  .where((event) => event.target.item == null || !event.target.item!.deleted)
                  .toList();
              for (final event in filtered) {
                event.currentTarget = type;
                event.cachedPath = null;
              }
              filtered.sort((first, second) => first.path.length - second.path.length);
              type.deepEventHandler.call(filtered, transaction);
            });
          }
        });
        functions.add(() => document.onAfterTransaction.emit(transaction));
        functions.add(() {
          if (transaction.needFormattingCleanup) {
            YText.cleanupAfterTransaction(transaction);
          }
        });
      });
      EventHandler.callAll(functions);
    } finally {
      if (document.gc) {
        tryGcDeleteSet(deleteSet, store, document.gcFilter);
      }
      tryMergeDeleteSet(deleteSet, store);
      transaction.afterState.forEach((client, clock) {
        final beforeClock = transaction.beforeState[client] ?? 0;
        if (beforeClock != clock) {
          final structs = store.clients[client]!;
          final firstChangePosition = math.max(StructStore.findIndex(structs, beforeClock), 1);
          for (var structIndex = structs.length - 1; structIndex >= firstChangePosition;) {
            structIndex -= 1 + tryToMergeWithLefts(structs, structIndex);
          }
        }
      });
      for (var mergeIndex = mergeStructs.length - 1; mergeIndex >= 0; mergeIndex--) {
        final mergeId = mergeStructs[mergeIndex].id;
        final structs = store.clients[mergeId.client]!;
        final replacedStructPosition = StructStore.findIndex(structs, mergeId.clock);
        if (replacedStructPosition + 1 < structs.length) {
          if (tryToMergeWithLefts(structs, replacedStructPosition + 1) > 1) {
            continue;
          }
        }
        if (replacedStructPosition > 0) {
          tryToMergeWithLefts(structs, replacedStructPosition);
        }
      }
      if (!transaction.local && transaction.afterState[document.clientID] != transaction.beforeState[document.clientID]) {
        document.clientID = Doc.generateNewClientId();
      }
      document.onAfterTransactionCleanup.emit(transaction);
      if (document.onUpdate.hasListeners) {
        final encoder = UpdateEncoder();
        if (transaction.writeUpdateMessage(encoder)) {
          document.onUpdate.emit(DocUpdate(encoder.toBytes(), transaction.origin, transaction));
        }
      }
      if (transactionCleanups.length <= index + 1) {
        document.transactionCleanups = [];
        document.onAfterAllTransactions.emit(transactionCleanups);
      } else {
        cleanupTransactions(transactionCleanups, index + 1);
      }
    }
  }

  static T transact<T>(Doc document, T Function(Transaction transaction) callback, [Object? origin, bool local = true]) {
    final transactionCleanups = document.transactionCleanups;
    var initialCall = false;
    if (document.currentTransaction == null) {
      initialCall = true;
      final transaction = Transaction(document, origin, local);
      document.currentTransaction = transaction;
      transactionCleanups.add(transaction);
      if (transactionCleanups.length == 1) {
        document.onBeforeAllTransactions.emit(document);
      }
      document.onBeforeTransaction.emit(transaction);
    }
    try {
      return callback(document.currentTransaction!);
    } finally {
      if (initialCall) {
        final finishCleanup = document.currentTransaction == transactionCleanups.first;
        document.currentTransaction = null;
        if (finishCleanup) {
          cleanupTransactions(transactionCleanups, 0);
        }
      }
    }
  }
}
