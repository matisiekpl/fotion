import 'delete_set.dart';
import 'doc.dart';
import 'event.dart';
import 'id.dart';
import 'item.dart';
import 'observable.dart';
import 'transaction.dart';
import 'types/abstract.dart';

enum UndoStackType { undo, redo }

class StackItem {
  DeleteSet insertions;
  DeleteSet deletions;
  final Map<Object?, Object?> meta = {};

  StackItem(this.deletions, this.insertions);
}

class StackItemEvent {
  final StackItem stackItem;
  final Object? origin;
  final UndoStackType type;
  final Map<AbstractType, List<YEvent>> changedParentTypes;

  StackItemEvent(this.stackItem, this.origin, this.type, this.changedParentTypes);
}

class StackClearedEvent {
  final bool undoStackCleared;
  final bool redoStackCleared;

  StackClearedEvent(this.undoStackCleared, this.redoStackCleared);
}

class UndoManager {
  final List<Object> scope = [];
  final Doc document;
  final bool Function(Item item) deleteFilter;
  final Set<Object?> trackedOrigins;
  final bool Function(Transaction transaction) captureTransaction;
  List<StackItem> undoStack = [];
  List<StackItem> redoStack = [];
  bool undoing = false;
  bool redoing = false;
  StackItem? currentStackItem;
  int lastChange = 0;
  final bool ignoreRemoteMapChanges;
  int captureTimeout;
  final int Function() clock;

  final Observable<StackItemEvent> onStackItemAdded = Observable();
  final Observable<StackItemEvent> onStackItemUpdated = Observable();
  final Observable<StackItemEvent> onStackItemPopped = Observable();
  final Observable<StackClearedEvent> onStackCleared = Observable();

  UndoManager(
    Object typeScope, {
    this.captureTimeout = 500,
    bool Function(Transaction transaction)? captureTransaction,
    bool Function(Item item)? deleteFilter,
    Set<Object?>? trackedOrigins,
    this.ignoreRemoteMapChanges = false,
    Doc? document,
    int Function()? clock,
  }) : document = document ?? documentOf(typeScope),
       captureTransaction = captureTransaction ?? acceptTransaction,
       deleteFilter = deleteFilter ?? acceptItem,
       trackedOrigins = trackedOrigins ?? {null},
       clock = clock ?? currentTime {
    addToScope(typeScope);
    this.trackedOrigins.add(this);
    this.document.onAfterTransaction.add(afterTransactionHandler);
    this.document.onDestroy.add(destroyHandler);
  }

  static Doc documentOf(Object typeScope) {
    if (typeScope is List) {
      return documentOf(typeScope.first as Object);
    }
    if (typeScope is Doc) {
      return typeScope;
    }
    return (typeScope as AbstractType).document!;
  }

  static bool acceptTransaction(Transaction transaction) => true;

  static bool acceptItem(Item item) => true;

  static int currentTime() => DateTime.now().millisecondsSinceEpoch;

  bool inScope(Transaction transaction, Item item) =>
      scope.any((type) => identical(type, transaction.document) || (type is AbstractType && type.isParentOf(item)));

  bool isTrackedOrigin(Object? origin) =>
      trackedOrigins.contains(origin) || (origin != null && trackedOrigins.contains(origin.runtimeType));

  void afterTransactionHandler(Transaction transaction) {
    if (!captureTransaction(transaction) ||
        !scope.any((type) => transaction.changedParentTypes.containsKey(type) || identical(type, document)) ||
        !isTrackedOrigin(transaction.origin)) {
      return;
    }
    final wasUndoing = undoing;
    final wasRedoing = redoing;
    final stack = wasUndoing ? redoStack : undoStack;
    if (wasUndoing) {
      stopCapturing();
    } else if (!wasRedoing) {
      clear(false, true);
    }
    final insertions = DeleteSet();
    transaction.afterState.forEach((client, endClock) {
      final startClock = transaction.beforeState[client] ?? 0;
      final length = endClock - startClock;
      if (length > 0) {
        insertions.add(client, startClock, length);
      }
    });
    final now = clock();
    var didAdd = false;
    if (lastChange > 0 && now - lastChange < captureTimeout && stack.isNotEmpty && !wasUndoing && !wasRedoing) {
      final lastOperation = stack.last;
      lastOperation.deletions = DeleteSet.merge([lastOperation.deletions, transaction.deleteSet]);
      lastOperation.insertions = DeleteSet.merge([lastOperation.insertions, insertions]);
    } else {
      stack.add(StackItem(transaction.deleteSet, insertions));
      didAdd = true;
    }
    if (!wasUndoing && !wasRedoing) {
      lastChange = now;
    }
    transaction.deleteSet.iterateDeletedStructs(transaction, (struct) {
      if (struct is Item && inScope(transaction, struct)) {
        Item.keepItem(struct, true);
      }
    });
    final event = StackItemEvent(
      stack.last,
      transaction.origin,
      wasUndoing ? UndoStackType.redo : UndoStackType.undo,
      transaction.changedParentTypes,
    );
    if (didAdd) {
      onStackItemAdded.emit(event);
    } else {
      onStackItemUpdated.emit(event);
    }
  }

  void destroyHandler(Doc document) {
    destroy();
  }

  void addToScope(Object types) {
    final additions = types is List ? types.cast<Object>() : [types];
    for (final type in additions) {
      if (!scope.any((element) => identical(element, type))) {
        scope.add(type);
      }
    }
  }

  void addTrackedOrigin(Object? origin) {
    trackedOrigins.add(origin);
  }

  void removeTrackedOrigin(Object? origin) {
    trackedOrigins.remove(origin);
  }

  void clearStackItem(Transaction transaction, StackItem stackItem) {
    stackItem.deletions.iterateDeletedStructs(transaction, (struct) {
      if (struct is Item && inScope(transaction, struct)) {
        Item.keepItem(struct, false);
      }
    });
  }

  void clear([bool clearUndoStack = true, bool clearRedoStack = true]) {
    if ((clearUndoStack && canUndo()) || (clearRedoStack && canRedo())) {
      document.transact((transaction) {
        if (clearUndoStack) {
          for (final item in undoStack) {
            clearStackItem(transaction, item);
          }
          undoStack = [];
        }
        if (clearRedoStack) {
          for (final item in redoStack) {
            clearStackItem(transaction, item);
          }
          redoStack = [];
        }
        onStackCleared.emit(StackClearedEvent(clearUndoStack, clearRedoStack));
      });
    }
  }

  void stopCapturing() {
    lastChange = 0;
  }

  StackItem? popStackItem(List<StackItem> stack, UndoStackType eventType) {
    Transaction? usedTransaction;
    document.transact((transaction) {
      while (stack.isNotEmpty && currentStackItem == null) {
        final store = document.store;
        final stackItem = stack.removeLast();
        final itemsToRedo = <Item>{};
        final itemsToDelete = <Item>[];
        var performedChange = false;
        stackItem.insertions.iterateDeletedStructs(transaction, (struct) {
          if (struct is Item) {
            var target = struct;
            if (target.redone != null) {
              final result = Item.followRedone(store, target.id);
              var redoneItem = result.item as Item;
              if (result.difference > 0) {
                redoneItem = store.getItemCleanStart(
                  transaction,
                  ID(redoneItem.id.client, redoneItem.id.clock + result.difference),
                ) as Item;
              }
              target = redoneItem;
            }
            if (!target.deleted && inScope(transaction, target)) {
              itemsToDelete.add(target);
            }
          }
        });
        stackItem.deletions.iterateDeletedStructs(transaction, (struct) {
          if (struct is Item && inScope(transaction, struct) && !stackItem.insertions.isDeleted(struct.id)) {
            itemsToRedo.add(struct);
          }
        });
        for (final struct in itemsToRedo) {
          performedChange =
              Item.redoItem(transaction, struct, itemsToRedo, stackItem.insertions, ignoreRemoteMapChanges, this) !=
                  null ||
              performedChange;
        }
        for (var index = itemsToDelete.length - 1; index >= 0; index--) {
          final item = itemsToDelete[index];
          if (deleteFilter(item)) {
            item.delete(transaction);
            performedChange = true;
          }
        }
        currentStackItem = performedChange ? stackItem : null;
      }
      usedTransaction = transaction;
    }, this);
    final result = currentStackItem;
    if (result != null) {
      onStackItemPopped.emit(StackItemEvent(result, this, eventType, usedTransaction!.changedParentTypes));
      currentStackItem = null;
    }
    return result;
  }

  StackItem? undo() {
    undoing = true;
    try {
      return popStackItem(undoStack, UndoStackType.undo);
    } finally {
      undoing = false;
    }
  }

  StackItem? redo() {
    redoing = true;
    try {
      return popStackItem(redoStack, UndoStackType.redo);
    } finally {
      redoing = false;
    }
  }

  bool canUndo() => undoStack.isNotEmpty;

  bool canRedo() => redoStack.isNotEmpty;

  void destroy() {
    trackedOrigins.remove(this);
    document.onAfterTransaction.remove(afterTransactionHandler);
    document.onDestroy.remove(destroyHandler);
  }
}
