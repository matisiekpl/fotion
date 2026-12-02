import 'coder.dart';
import 'content.dart';
import 'delete_set.dart';
import 'id.dart';
import 'store.dart';
import 'struct.dart';
import 'transaction.dart';
import 'types/abstract.dart';
import 'undo_manager.dart';

class RedoneResult {
  final AbstractStruct item;
  final int difference;

  RedoneResult(this.item, this.difference);
}

class Item extends AbstractStruct {
  ID? origin;
  Item? left;
  Item? right;
  ID? rightOrigin;
  Object? parent;
  String? parentSub;
  ID? redone;
  AbstractContent content;
  int info;

  Item(
    ID id,
    this.left,
    this.origin,
    this.right,
    this.rightOrigin,
    this.parent,
    this.parentSub,
    this.content,
  ) : info = content.isCountable() ? 2 : 0,
      super(id, content.getLength());

  AbstractType get parentType => parent as AbstractType;

  bool get marker => (info & 8) > 0;

  set marker(bool isMarked) {
    if (marker != isMarked) {
      info ^= 8;
    }
  }

  bool get keep => (info & 1) > 0;

  set keep(bool doKeep) {
    if (keep != doKeep) {
      info ^= 1;
    }
  }

  bool get countable => (info & 2) > 0;

  @override
  bool get deleted => (info & 4) > 0;

  set deleted(bool doDelete) {
    if (deleted != doDelete) {
      info ^= 4;
    }
  }

  void markDeleted() {
    info |= 4;
  }

  Item? get next {
    var current = right;
    while (current != null && current.deleted) {
      current = current.right;
    }
    return current;
  }

  Item? get previous {
    var current = left;
    while (current != null && current.deleted) {
      current = current.left;
    }
    return current;
  }

  ID get lastId => length == 1 ? id : ID(id.client, id.clock + length - 1);

  static RedoneResult followRedone(StructStore store, ID id) {
    ID? nextID = id;
    var difference = 0;
    AbstractStruct item;
    do {
      if (difference > 0) {
        nextID = ID(nextID!.client, nextID.clock + difference);
      }
      item = store.find(nextID!);
      difference = nextID.clock - item.id.clock;
      nextID = item is Item ? item.redone : null;
    } while (nextID != null && item is Item);
    return RedoneResult(item, difference);
  }

  static void keepItem(Item? item, bool keep) {
    var current = item;
    while (current != null && current.keep != keep) {
      current.keep = keep;
      current = current.parentType.item;
    }
  }

  Item split(Transaction transaction, int difference) {
    final rightItem = Item(
      ID(id.client, id.clock + difference),
      this,
      ID(id.client, id.clock + difference - 1),
      right,
      rightOrigin,
      parent,
      parentSub,
      content.splice(difference),
    );
    if (deleted) {
      rightItem.markDeleted();
    }
    if (keep) {
      rightItem.keep = true;
    }
    final redoneId = redone;
    if (redoneId != null) {
      rightItem.redone = ID(redoneId.client, redoneId.clock + difference);
    }
    right = rightItem;
    if (rightItem.right != null) {
      rightItem.right!.left = rightItem;
    }
    transaction.mergeStructs.add(rightItem);
    if (rightItem.parentSub != null && rightItem.right == null) {
      rightItem.parentType.typeMap[rightItem.parentSub!] = rightItem;
    }
    length = difference;
    return rightItem;
  }

  static bool isDeletedByUndoStack(List<StackItem> stack, ID id) =>
      stack.any((stackItem) => stackItem.deletions.isDeleted(id));

  static Item? redoItem(
    Transaction transaction,
    Item item,
    Set<Item> redoItems,
    DeleteSet itemsToDelete,
    bool ignoreRemoteMapChanges,
    UndoManager undoManager,
  ) {
    final document = transaction.document;
    final store = document.store;
    final ownClientID = document.clientID;
    final redoneId = item.redone;
    if (redoneId != null) {
      return store.getItemCleanStart(transaction, redoneId) as Item;
    }
    var parentItem = item.parentType.item;
    Item? left;
    Item? right;
    if (parentItem != null && parentItem.deleted) {
      if (parentItem.redone == null &&
          (!redoItems.contains(parentItem) ||
              redoItem(transaction, parentItem, redoItems, itemsToDelete, ignoreRemoteMapChanges, undoManager) ==
                  null)) {
        return null;
      }
      while (parentItem!.redone != null) {
        parentItem = store.getItemCleanStart(transaction, parentItem.redone!) as Item;
      }
    }
    final parentType = parentItem == null ? item.parentType : (parentItem.content as ContentType).type;
    if (item.parentSub == null) {
      left = item.left;
      right = item;
      while (left != null) {
        Item? leftTrace = left;
        while (leftTrace != null && leftTrace.parentType.item != parentItem) {
          leftTrace = leftTrace.redone == null
              ? null
              : store.getItemCleanStart(transaction, leftTrace.redone!) as Item;
        }
        if (leftTrace != null && leftTrace.parentType.item == parentItem) {
          left = leftTrace;
          break;
        }
        left = left.left;
      }
      while (right != null) {
        Item? rightTrace = right;
        while (rightTrace != null && rightTrace.parentType.item != parentItem) {
          rightTrace = rightTrace.redone == null
              ? null
              : store.getItemCleanStart(transaction, rightTrace.redone!) as Item;
        }
        if (rightTrace != null && rightTrace.parentType.item == parentItem) {
          right = rightTrace;
          break;
        }
        right = right.right;
      }
    } else {
      right = null;
      if (item.right != null && !ignoreRemoteMapChanges) {
        left = item;
        while (left != null &&
            left.right != null &&
            (left.right!.redone != null ||
                itemsToDelete.isDeleted(left.right!.id) ||
                isDeletedByUndoStack(undoManager.undoStack, left.right!.id) ||
                isDeletedByUndoStack(undoManager.redoStack, left.right!.id))) {
          left = left.right;
          while (left!.redone != null) {
            left = store.getItemCleanStart(transaction, left.redone!) as Item;
          }
        }
        if (left != null && left.right != null) {
          return null;
        }
      } else {
        left = parentType.typeMap[item.parentSub];
      }
      if (left != null && left.parentType.item != parentItem) {
        left = parentType.typeMap[item.parentSub];
      }
    }
    final nextClock = store.getState(ownClientID);
    final nextId = ID(ownClientID, nextClock);
    final redoneItem = Item(
      nextId,
      left,
      left?.lastId,
      right,
      right?.id,
      parentType,
      item.parentSub,
      item.content.copy(),
    );
    item.redone = nextId;
    keepItem(redoneItem, true);
    redoneItem.integrate(transaction, 0);
    return redoneItem;
  }

  @override
  int? getMissing(Transaction transaction, StructStore store) {
    final originId = origin;
    if (originId != null && originId.client != id.client && originId.clock >= store.getState(originId.client)) {
      return originId.client;
    }
    final rightOriginId = rightOrigin;
    if (rightOriginId != null &&
        rightOriginId.client != id.client &&
        rightOriginId.clock >= store.getState(rightOriginId.client)) {
      return rightOriginId.client;
    }
    final parentValue = parent;
    if (parentValue is ID && id.client != parentValue.client && parentValue.clock >= store.getState(parentValue.client)) {
      return parentValue.client;
    }
    var touchesGarbage = false;
    if (originId != null) {
      final leftStruct = store.getItemCleanEnd(transaction, originId);
      if (leftStruct is Item) {
        left = leftStruct;
        origin = leftStruct.lastId;
      } else {
        touchesGarbage = true;
      }
    }
    if (rightOriginId != null) {
      final rightStruct = store.getItemCleanStart(transaction, rightOriginId);
      if (rightStruct is Item) {
        right = rightStruct;
        rightOrigin = rightStruct.id;
      } else {
        touchesGarbage = true;
      }
    }
    if (touchesGarbage) {
      parent = null;
    } else if (parent == null) {
      if (left != null) {
        parent = left!.parent;
        parentSub = left!.parentSub;
      } else if (right != null) {
        parent = right!.parent;
        parentSub = right!.parentSub;
      }
    } else if (parent is ID) {
      final parentItem = store.find(parent as ID);
      if (parentItem is GC) {
        parent = null;
      } else {
        final parentContent = (parentItem as Item).content;
        parent = parentContent is ContentType ? parentContent.type : null;
      }
    }
    return null;
  }

  @override
  void integrate(Transaction transaction, int offset) {
    final store = transaction.document.store;
    if (offset > 0) {
      id.clock += offset;
      final leftStruct = store.getItemCleanEnd(transaction, ID(id.client, id.clock - 1));
      if (leftStruct is Item) {
        left = leftStruct;
        origin = leftStruct.lastId;
      } else {
        left = null;
        origin = null;
      }
      content = content.splice(offset);
      length -= offset;
    }
    final parentValue = parent;
    if (parentValue is AbstractType) {
      if ((left == null && (right == null || right!.left != null)) || (left != null && left!.right != right)) {
        var newLeft = left;
        Item? current;
        if (newLeft != null) {
          current = newLeft.right;
        } else if (parentSub != null) {
          current = parentValue.typeMap[parentSub];
          while (current != null && current.left != null) {
            current = current.left;
          }
        } else {
          current = parentValue.start;
        }
        final conflictingItems = <Item>{};
        final itemsBeforeOrigin = <Item>{};
        while (current != null && current != right) {
          itemsBeforeOrigin.add(current);
          conflictingItems.add(current);
          if (ID.compare(origin, current.origin)) {
            if (current.id.client < id.client) {
              newLeft = current;
              conflictingItems.clear();
            } else if (ID.compare(rightOrigin, current.rightOrigin)) {
              break;
            }
          } else if (current.origin != null && itemsBeforeOrigin.contains(store.find(current.origin!))) {
            if (!conflictingItems.contains(store.find(current.origin!))) {
              newLeft = current;
              conflictingItems.clear();
            }
          } else {
            break;
          }
          current = current.right;
        }
        left = newLeft;
      }
      if (left != null) {
        right = left!.right;
        left!.right = this;
      } else {
        Item? first;
        if (parentSub != null) {
          first = parentValue.typeMap[parentSub];
          while (first != null && first.left != null) {
            first = first.left;
          }
        } else {
          first = parentValue.start;
          parentValue.start = this;
        }
        right = first;
      }
      if (right != null) {
        right!.left = this;
      } else if (parentSub != null) {
        parentValue.typeMap[parentSub!] = this;
        left?.delete(transaction);
      }
      if (parentSub == null && countable && !deleted) {
        parentValue.typeLength += length;
      }
      store.addStruct(this);
      content.integrate(transaction, this);
      transaction.addChangedType(parentValue, parentSub);
      if ((parentValue.item != null && parentValue.item!.deleted) || (parentSub != null && right != null)) {
        delete(transaction);
      }
    } else {
      GC(id, length).integrate(transaction, 0);
    }
  }

  @override
  bool mergeWith(AbstractStruct right) {
    if (right is Item &&
        runtimeType == right.runtimeType &&
        ID.compare(right.origin, lastId) &&
        this.right == right &&
        ID.compare(rightOrigin, right.rightOrigin) &&
        id.client == right.id.client &&
        id.clock + length == right.id.clock &&
        deleted == right.deleted &&
        redone == null &&
        right.redone == null &&
        content.runtimeType == right.content.runtimeType &&
        content.mergeWith(right.content)) {
      if (right.keep) {
        keep = true;
      }
      this.right = right.right;
      if (this.right != null) {
        this.right!.left = this;
      }
      length += right.length;
      return true;
    }
    return false;
  }

  void delete(Transaction transaction) {
    if (!deleted) {
      final parentValue = parentType;
      if (countable && parentSub == null) {
        parentValue.typeLength -= length;
      }
      markDeleted();
      transaction.deleteSet.add(id.client, id.clock, length);
      transaction.addChangedType(parentValue, parentSub);
      content.delete(transaction);
    }
  }

  void gc(StructStore store, bool parentGarbageCollected) {
    if (!deleted) {
      throw StateError('Unexpected case');
    }
    content.gc(store);
    if (parentGarbageCollected) {
      store.replaceStruct(this, GC(id, length));
    } else {
      content = ContentDeleted(length);
    }
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    final writtenOrigin = offset > 0 ? ID(id.client, id.clock + offset - 1) : origin;
    final writtenRightOrigin = rightOrigin;
    final writtenParentSub = parentSub;
    final writtenInfo = (content.getRef() & 0x1f) |
        (writtenOrigin == null ? 0 : 0x80) |
        (writtenRightOrigin == null ? 0 : 0x40) |
        (writtenParentSub == null ? 0 : 0x20);
    encoder.writeInfo(writtenInfo);
    if (writtenOrigin != null) {
      encoder.writeLeftID(writtenOrigin);
    }
    if (writtenRightOrigin != null) {
      encoder.writeRightID(writtenRightOrigin);
    }
    if (writtenOrigin == null && writtenRightOrigin == null) {
      final parentValue = parent;
      if (parentValue is AbstractType) {
        final parentItem = parentValue.item;
        if (parentItem == null) {
          encoder.writeParentInfo(true);
          encoder.writeString(parentValue.document!.findRootTypeKey(parentValue));
        } else {
          encoder.writeParentInfo(false);
          encoder.writeLeftID(parentItem.id);
        }
      } else if (parentValue is String) {
        encoder.writeParentInfo(true);
        encoder.writeString(parentValue);
      } else if (parentValue is ID) {
        encoder.writeParentInfo(false);
        encoder.writeLeftID(parentValue);
      } else {
        throw StateError('Unexpected case');
      }
      if (writtenParentSub != null) {
        encoder.writeString(writtenParentSub);
      }
    }
    content.write(encoder, offset);
  }
}
