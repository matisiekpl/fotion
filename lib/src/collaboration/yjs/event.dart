import 'item.dart';
import 'struct.dart';
import 'transaction.dart';
import 'types/abstract.dart';

enum YKeyChangeAction { add, update, delete }

class YKeyChange {
  final YKeyChangeAction action;
  final Object? oldValue;

  YKeyChange(this.action, this.oldValue);

  @override
  String toString() => 'YKeyChange(${action.name}, $oldValue)';
}

class YChanges {
  final Set<Item> added;
  final Set<Item> deleted;
  final List<Map<String, Object?>> delta;
  final Map<String, YKeyChange> keys;

  YChanges(this.added, this.deleted, this.delta, this.keys);
}

class YEvent {
  final AbstractType target;
  AbstractType currentTarget;
  final Transaction transaction;
  YChanges? cachedChanges;
  Map<String, YKeyChange>? cachedKeys;
  List<Map<String, Object?>>? cachedDelta;
  List<Object>? cachedPath;

  YEvent(this.target, this.transaction) : currentTarget = target;

  List<Object> get path => cachedPath ??= pathTo(currentTarget, target);

  bool deletes(AbstractStruct struct) => transaction.deleteSet.isDeleted(struct.id);

  bool adds(AbstractStruct struct) => struct.id.clock >= (transaction.beforeState[struct.id.client] ?? 0);

  void ensureComputable() {
    if (transaction.document.transactionCleanups.isEmpty) {
      throw StateError('You must not compute changes after the event-handler fired.');
    }
  }

  Map<String, YKeyChange> get keys {
    final cached = cachedKeys;
    if (cached != null) {
      return cached;
    }
    ensureComputable();
    final result = <String, YKeyChange>{};
    final changed = transaction.changed[target] ?? <String?>{};
    for (final key in changed) {
      if (key == null) {
        continue;
      }
      final item = target.typeMap[key]!;
      YKeyChangeAction action;
      Object? oldValue;
      if (adds(item)) {
        var previous = item.left;
        while (previous != null && adds(previous)) {
          previous = previous.left;
        }
        if (deletes(item)) {
          if (previous != null && deletes(previous)) {
            action = YKeyChangeAction.delete;
            oldValue = lastContent(previous);
          } else {
            continue;
          }
        } else {
          if (previous != null && deletes(previous)) {
            action = YKeyChangeAction.update;
            oldValue = lastContent(previous);
          } else {
            action = YKeyChangeAction.add;
            oldValue = null;
          }
        }
      } else {
        if (deletes(item)) {
          action = YKeyChangeAction.delete;
          oldValue = lastContent(item);
        } else {
          continue;
        }
      }
      result[key] = YKeyChange(action, oldValue);
    }
    cachedKeys = result;
    return result;
  }

  static Object? lastContent(Item item) {
    final content = item.content.getContent();
    return content.isEmpty ? null : content.last;
  }

  List<Map<String, Object?>> get delta => changes.delta;

  YChanges get changes {
    final cached = cachedChanges;
    if (cached != null) {
      return cached;
    }
    ensureComputable();
    final added = <Item>{};
    final deleted = <Item>{};
    final delta = <Map<String, Object?>>[];
    final changed = transaction.changed[target] ?? <String?>{};
    if (changed.contains(null)) {
      Map<String, Object?>? lastOperation;
      Map<String, Object?> operationFor(String kind, Object initial) {
        final current = lastOperation;
        if (current != null && current.containsKey(kind)) {
          return current;
        }
        if (current != null) {
          delta.add(current);
        }
        final created = <String, Object?>{kind: initial};
        lastOperation = created;
        return created;
      }

      for (var item = target.start; item != null; item = item.right) {
        if (item.deleted) {
          if (deletes(item) && !adds(item)) {
            final operation = operationFor('delete', 0);
            operation['delete'] = (operation['delete'] as int) + item.length;
            deleted.add(item);
          }
        } else if (adds(item)) {
          final operation = operationFor('insert', <Object?>[]);
          (operation['insert'] as List<Object?>).addAll(item.content.getContent());
          added.add(item);
        } else {
          final operation = operationFor('retain', 0);
          operation['retain'] = (operation['retain'] as int) + item.length;
        }
      }
      final last = lastOperation;
      if (last != null && !last.containsKey('retain')) {
        delta.add(last);
      }
    }
    final result = YChanges(added, deleted, delta, keys);
    cachedChanges = result;
    return result;
  }

  static List<Object> pathTo(AbstractType parent, AbstractType child) {
    final path = <Object>[];
    var current = child;
    while (current.item != null && !identical(current, parent)) {
      final currentItem = current.item!;
      if (currentItem.parentSub != null) {
        path.insert(0, currentItem.parentSub!);
      } else {
        var index = 0;
        var sibling = currentItem.parentType.start;
        while (sibling != currentItem && sibling != null) {
          if (!sibling.deleted && sibling.countable) {
            index += sibling.length;
          }
          sibling = sibling.right;
        }
        path.insert(0, index);
      }
      current = currentItem.parentType;
    }
    return path;
  }
}
