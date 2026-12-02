import 'dart:typed_data';

import '../coder.dart';
import '../content.dart';
import '../doc.dart';
import '../event.dart';
import '../id.dart';
import '../item.dart';
import '../observable.dart';
import '../transaction.dart';

class AbstractType {
  Item? item;
  Map<String, Item> typeMap = {};
  Item? start;
  Doc? document;
  int typeLength = 0;
  final EventHandler<YEvent, Transaction> eventHandler = EventHandler();
  final EventHandler<List<YEvent>, Transaction> deepEventHandler = EventHandler();

  AbstractType? get parent => item?.parentType;

  void integrate(Doc document, Item? item) {
    this.document = document;
    this.item = item;
  }

  AbstractType copy() => AbstractType();

  AbstractType clone() => throw UnimplementedError();

  void write(UpdateEncoder encoder) {}

  Item? get first {
    var current = start;
    while (current != null && current.deleted) {
      current = current.right;
    }
    return current;
  }

  void callObserver(Transaction transaction, Set<String?> parentSubs) {}

  void callTypeObservers(Transaction transaction, YEvent event) {
    AbstractType type = this;
    while (true) {
      transaction.changedParentTypes.putIfAbsent(type, () => []).add(event);
      if (type.item == null) {
        break;
      }
      type = type.item!.parentType;
    }
    eventHandler.call(event, transaction);
  }

  void observe(void Function(YEvent event, Transaction transaction) listener) {
    eventHandler.add(listener);
  }

  void observeDeep(void Function(List<YEvent> events, Transaction transaction) listener) {
    deepEventHandler.add(listener);
  }

  void unobserve(void Function(YEvent event, Transaction transaction) listener) {
    eventHandler.remove(listener);
  }

  void unobserveDeep(void Function(List<YEvent> events, Transaction transaction) listener) {
    deepEventHandler.remove(listener);
  }

  Object? toJson() => null;

  bool isParentOf(Item? child) {
    var current = child;
    while (current != null) {
      if (identical(current.parent, this)) {
        return true;
      }
      current = current.parentType.item;
    }
    return false;
  }

  List<Object?> listSlice(int startIndex, int endIndex) {
    var from = startIndex < 0 ? typeLength + startIndex : startIndex;
    final to = endIndex < 0 ? typeLength + endIndex : endIndex;
    var remaining = to - from;
    final result = <Object?>[];
    var current = start;
    while (current != null && remaining > 0) {
      if (current.countable && !current.deleted) {
        final content = current.content.getContent();
        if (content.length <= from) {
          from -= content.length;
        } else {
          for (var index = from; index < content.length && remaining > 0; index++) {
            result.add(content[index]);
            remaining--;
          }
          from = 0;
        }
      }
      current = current.right;
    }
    return result;
  }

  List<Object?> listToArray() {
    final result = <Object?>[];
    var current = start;
    while (current != null) {
      if (current.countable && !current.deleted) {
        result.addAll(current.content.getContent());
      }
      current = current.right;
    }
    return result;
  }

  void listForEach(void Function(Object? value, int index) callback) {
    var index = 0;
    var current = start;
    while (current != null) {
      if (current.countable && !current.deleted) {
        for (final value in current.content.getContent()) {
          callback(value, index++);
        }
      }
      current = current.right;
    }
  }

  Object? listGet(int index) {
    var remaining = index;
    for (var current = start; current != null; current = current.right) {
      if (!current.deleted && current.countable) {
        if (remaining < current.length) {
          return current.content.getContent()[remaining];
        }
        remaining -= current.length;
      }
    }
    return null;
  }

  void listInsertGenericsAfter(Transaction transaction, Item? referenceItem, List<Object?> content) {
    var left = referenceItem;
    final document = transaction.document;
    final ownClientId = document.clientID;
    final store = document.store;
    final right = referenceItem == null ? start : referenceItem.right;
    var jsonContent = <Object?>[];
    void integrateContent(AbstractContent itemContent) {
      final newItem = Item(
        ID(ownClientId, store.getState(ownClientId)),
        left,
        left?.lastId,
        right,
        right?.id,
        this,
        null,
        itemContent,
      );
      newItem.integrate(transaction, 0);
      left = newItem;
    }

    void packJsonContent() {
      if (jsonContent.isNotEmpty) {
        integrateContent(ContentAny(jsonContent));
        jsonContent = [];
      }
    }

    for (final value in content) {
      if (value == null || value is num || value is bool || value is String || value is BigInt) {
        jsonContent.add(value);
      } else if (value is Uint8List) {
        packJsonContent();
        integrateContent(ContentBinary(Uint8List.fromList(value)));
      } else if (value is List || value is Map) {
        jsonContent.add(value);
      } else if (value is AbstractType) {
        packJsonContent();
        integrateContent(ContentType(value));
      } else {
        throw ArgumentError('Unexpected content type in insert operation');
      }
    }
    packJsonContent();
  }

  void listInsertGenerics(Transaction transaction, int index, List<Object?> content) {
    if (index > typeLength) {
      throw RangeError('Length exceeded!');
    }
    if (index == 0) {
      listInsertGenericsAfter(transaction, null, content);
      return;
    }
    var remaining = index;
    var current = start;
    for (; current != null; current = current.right) {
      if (!current.deleted && current.countable) {
        if (remaining <= current.length) {
          if (remaining < current.length) {
            transaction.document.store.getItemCleanStart(
              transaction,
              ID(current.id.client, current.id.clock + remaining),
            );
          }
          break;
        }
        remaining -= current.length;
      }
    }
    listInsertGenericsAfter(transaction, current, content);
  }

  void listPushGenerics(Transaction transaction, List<Object?> content) {
    var current = start;
    if (current != null) {
      while (current!.right != null) {
        current = current.right;
      }
    }
    listInsertGenericsAfter(transaction, current, content);
  }

  void listDelete(Transaction transaction, int index, int length) {
    if (length == 0) {
      return;
    }
    var remainingIndex = index;
    var remainingLength = length;
    var current = start;
    final store = transaction.document.store;
    for (; current != null && remainingIndex > 0; current = current.right) {
      if (!current.deleted && current.countable) {
        if (remainingIndex < current.length) {
          store.getItemCleanStart(transaction, ID(current.id.client, current.id.clock + remainingIndex));
        }
        remainingIndex -= current.length;
      }
    }
    while (remainingLength > 0 && current != null) {
      if (!current.deleted) {
        if (remainingLength < current.length) {
          store.getItemCleanStart(transaction, ID(current.id.client, current.id.clock + remainingLength));
        }
        current.delete(transaction);
        remainingLength -= current.length;
      }
      current = current.right;
    }
    if (remainingLength > 0) {
      throw RangeError('Length exceeded!');
    }
  }

  void mapDelete(Transaction transaction, String key) {
    typeMap[key]?.delete(transaction);
  }

  void mapSet(Transaction transaction, String key, Object? value) {
    final left = typeMap[key];
    final document = transaction.document;
    final ownClientId = document.clientID;
    AbstractContent content;
    if (value == null || value is num || value is bool || value is String || value is BigInt) {
      content = ContentAny([value]);
    } else if (value is Uint8List) {
      content = ContentBinary(value);
    } else if (value is List || value is Map) {
      content = ContentAny([value]);
    } else if (value is AbstractType) {
      content = ContentType(value);
    } else {
      throw ArgumentError('Unexpected content type');
    }
    Item(
      ID(ownClientId, document.store.getState(ownClientId)),
      left,
      left?.lastId,
      null,
      null,
      this,
      key,
      content,
    ).integrate(transaction, 0);
  }

  Object? mapGet(String key) {
    final value = typeMap[key];
    return value != null && !value.deleted ? value.content.getContent()[value.length - 1] : null;
  }

  Map<String, Object?> mapGetAll() {
    final result = <String, Object?>{};
    typeMap.forEach((key, value) {
      if (!value.deleted) {
        result[key] = value.content.getContent()[value.length - 1];
      }
    });
    return result;
  }

  bool mapHas(String key) {
    final value = typeMap[key];
    return value != null && !value.deleted;
  }
}
