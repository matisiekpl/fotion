import '../coder.dart';
import '../content.dart';
import '../event.dart';
import '../id.dart';
import '../item.dart';
import '../store.dart';
import '../struct.dart';
import '../transaction.dart';
import 'abstract.dart';

class ItemTextListPosition {
  Item? left;
  Item? right;
  int index;
  final Map<String, Object?> currentAttributes;

  ItemTextListPosition(this.left, this.right, this.index, this.currentAttributes);

  void forward() {
    final current = right;
    if (current == null) {
      throw StateError('Unexpected case');
    }
    final content = current.content;
    if (content is ContentFormat) {
      if (!current.deleted) {
        YText.updateCurrentAttributes(currentAttributes, content);
      }
    } else if (!current.deleted) {
      index += current.length;
    }
    left = current;
    right = current.right;
  }

  void findNext(Transaction transaction, int count) {
    var remaining = count;
    while (right != null && remaining > 0) {
      final current = right!;
      final content = current.content;
      if (content is ContentFormat) {
        if (!current.deleted) {
          YText.updateCurrentAttributes(currentAttributes, content);
        }
      } else if (!current.deleted) {
        if (remaining < current.length) {
          transaction.document.store.getItemCleanStart(transaction, ID(current.id.client, current.id.clock + remaining));
        }
        index += current.length;
        remaining -= current.length;
      }
      left = current;
      right = current.right;
    }
  }

  Item integrateNewItem(Transaction transaction, AbstractType parent, AbstractContent content) {
    final document = transaction.document;
    final ownClientId = document.clientID;
    final item = Item(
      ID(ownClientId, document.store.getState(ownClientId)),
      left,
      left?.lastId,
      right,
      right?.id,
      parent,
      null,
      content,
    );
    item.integrate(transaction, 0);
    return item;
  }

  void insertNegatedAttributes(Transaction transaction, AbstractType parent, Map<String, Object?> negatedAttributes) {
    while (right != null &&
        (right!.deleted ||
            (right!.content is ContentFormat &&
                negatedAttributes.containsKey((right!.content as ContentFormat).key) &&
                YText.equalAttributes(
                  negatedAttributes[(right!.content as ContentFormat).key],
                  (right!.content as ContentFormat).value,
                )))) {
      if (!right!.deleted) {
        negatedAttributes.remove((right!.content as ContentFormat).key);
      }
      forward();
    }
    negatedAttributes.forEach((key, value) {
      right = integrateNewItem(transaction, parent, ContentFormat(key, value));
      forward();
    });
  }

  void minimizeAttributeChanges(Map<String, Object?> attributes) {
    while (right != null) {
      final current = right!;
      final content = current.content;
      if (current.deleted ||
          (content is ContentFormat && YText.equalAttributes(attributes[content.key], content.value))) {
        forward();
      } else {
        break;
      }
    }
  }

  Map<String, Object?> insertAttributes(Transaction transaction, AbstractType parent, Map<String, Object?> attributes) {
    final negatedAttributes = <String, Object?>{};
    attributes.forEach((key, value) {
      final currentValue = currentAttributes[key];
      if (!YText.equalAttributes(currentValue, value)) {
        negatedAttributes[key] = currentValue;
        right = integrateNewItem(transaction, parent, ContentFormat(key, value));
        forward();
      }
    });
    return negatedAttributes;
  }

  void insertText(Transaction transaction, AbstractType parent, Object text, Map<String, Object?> attributes) {
    currentAttributes.forEach((key, value) {
      if (!attributes.containsKey(key)) {
        attributes[key] = null;
      }
    });
    minimizeAttributeChanges(attributes);
    final negatedAttributes = insertAttributes(transaction, parent, attributes);
    final AbstractContent content = text is String
        ? ContentString(text)
        : (text is AbstractType ? ContentType(text) : ContentEmbed(text));
    final startIndex = index;
    right = integrateNewItem(transaction, parent, content);
    index = startIndex;
    forward();
    insertNegatedAttributes(transaction, parent, negatedAttributes);
  }

  void formatText(Transaction transaction, AbstractType parent, int length, Map<String, Object?> attributes) {
    var remaining = length;
    minimizeAttributeChanges(attributes);
    final negatedAttributes = insertAttributes(transaction, parent, attributes);
    while (right != null &&
        (remaining > 0 || (negatedAttributes.isNotEmpty && (right!.deleted || right!.content is ContentFormat)))) {
      final current = right!;
      if (!current.deleted) {
        final content = current.content;
        if (content is ContentFormat) {
          final key = content.key;
          final value = content.value;
          if (attributes.containsKey(key)) {
            final attribute = attributes[key];
            if (YText.equalAttributes(attribute, value)) {
              negatedAttributes.remove(key);
            } else {
              if (remaining == 0) {
                break;
              }
              negatedAttributes[key] = value;
            }
            current.delete(transaction);
          } else {
            currentAttributes[key] = value;
          }
        } else {
          if (remaining < current.length) {
            transaction.document.store.getItemCleanStart(
              transaction,
              ID(current.id.client, current.id.clock + remaining),
            );
          }
          remaining -= current.length;
        }
      }
      forward();
    }
    if (remaining > 0) {
      right = integrateNewItem(transaction, parent, ContentString('\n' * remaining));
      forward();
    }
    insertNegatedAttributes(transaction, parent, negatedAttributes);
  }

  void deleteText(Transaction transaction, int length) {
    var remaining = length;
    final startAttributes = Map<String, Object?>.of(currentAttributes);
    final startItem = right;
    while (remaining > 0 && right != null) {
      final current = right!;
      if (!current.deleted) {
        final content = current.content;
        if (content is ContentType || content is ContentEmbed || content is ContentString) {
          if (remaining < current.length) {
            transaction.document.store.getItemCleanStart(
              transaction,
              ID(current.id.client, current.id.clock + remaining),
            );
          }
          remaining -= current.length;
          current.delete(transaction);
        }
      }
      forward();
    }
    if (startItem != null) {
      YText.cleanupFormattingGap(transaction, startItem, right, startAttributes, currentAttributes);
    }
  }
}

class YTextEvent extends YEvent {
  bool childListChanged = false;
  final Set<String> keysChanged = {};

  YTextEvent(super.target, super.transaction, Set<String?> subs) {
    for (final sub in subs) {
      if (sub == null) {
        childListChanged = true;
      } else {
        keysChanged.add(sub);
      }
    }
  }

  @override
  YChanges get changes => cachedChanges ??= YChanges({}, {}, delta, keys);

  @override
  List<Map<String, Object?>> get delta {
    final cached = cachedDelta;
    if (cached != null) {
      return cached;
    }
    final result = <Map<String, Object?>>[];
    transaction.document.transact((transaction) {
      final currentAttributes = <String, Object?>{};
      final oldAttributes = <String, Object?>{};
      var item = target.start;
      String? action;
      final attributes = <String, Object?>{};
      Object insert = '';
      var retain = 0;
      var deleteLength = 0;
      void addOperation() {
        if (action == null) {
          return;
        }
        Map<String, Object?>? operation;
        switch (action) {
          case 'delete':
            if (deleteLength > 0) {
              operation = {'delete': deleteLength};
            }
            deleteLength = 0;
          case 'insert':
            if (insert is! String || (insert as String).isNotEmpty) {
              operation = {'insert': insert};
              if (currentAttributes.isNotEmpty) {
                final operationAttributes = <String, Object?>{};
                currentAttributes.forEach((key, value) {
                  if (value != null) {
                    operationAttributes[key] = value;
                  }
                });
                operation['attributes'] = operationAttributes;
              }
            }
            insert = '';
          case 'retain':
            if (retain > 0) {
              operation = {'retain': retain};
              if (attributes.isNotEmpty) {
                operation['attributes'] = Map<String, Object?>.of(attributes);
              }
            }
            retain = 0;
        }
        if (operation != null) {
          result.add(operation);
        }
        action = null;
      }

      while (item != null) {
        final current = item;
        final content = current.content;
        if (content is ContentType || content is ContentEmbed) {
          if (adds(current)) {
            if (!deletes(current)) {
              addOperation();
              action = 'insert';
              insert = content.getContent()[0]!;
              addOperation();
            }
          } else if (deletes(current)) {
            if (action != 'delete') {
              addOperation();
              action = 'delete';
            }
            deleteLength += 1;
          } else if (!current.deleted) {
            if (action != 'retain') {
              addOperation();
              action = 'retain';
            }
            retain += 1;
          }
        } else if (content is ContentString) {
          if (adds(current)) {
            if (!deletes(current)) {
              if (action != 'insert') {
                addOperation();
                action = 'insert';
              }
              insert = (insert as String) + content.string;
            }
          } else if (deletes(current)) {
            if (action != 'delete') {
              addOperation();
              action = 'delete';
            }
            deleteLength += current.length;
          } else if (!current.deleted) {
            if (action != 'retain') {
              addOperation();
              action = 'retain';
            }
            retain += current.length;
          }
        } else if (content is ContentFormat) {
          final key = content.key;
          final value = content.value;
          if (adds(current)) {
            if (!deletes(current)) {
              final currentValue = currentAttributes[key];
              if (!YText.equalAttributes(currentValue, value)) {
                if (action == 'retain') {
                  addOperation();
                }
                if (YText.equalAttributes(value, oldAttributes[key])) {
                  attributes.remove(key);
                } else {
                  attributes[key] = value;
                }
              } else if (value != null) {
                current.delete(transaction);
              }
            }
          } else if (deletes(current)) {
            oldAttributes[key] = value;
            final currentValue = currentAttributes[key];
            if (!YText.equalAttributes(currentValue, value)) {
              if (action == 'retain') {
                addOperation();
              }
              attributes[key] = currentValue;
            }
          } else if (!current.deleted) {
            oldAttributes[key] = value;
            if (attributes.containsKey(key)) {
              final attribute = attributes[key];
              if (!YText.equalAttributes(attribute, value)) {
                if (action == 'retain') {
                  addOperation();
                }
                if (value == null) {
                  attributes.remove(key);
                } else {
                  attributes[key] = value;
                }
              } else if (attribute != null) {
                current.delete(transaction);
              }
            }
          }
          if (!current.deleted) {
            if (action == 'insert') {
              addOperation();
            }
            YText.updateCurrentAttributes(currentAttributes, content);
          }
        }
        item = current.right;
      }
      addOperation();
      while (result.isNotEmpty) {
        final lastOperation = result.last;
        if (lastOperation.containsKey('retain') && !lastOperation.containsKey('attributes')) {
          result.removeLast();
        } else {
          break;
        }
      }
    });
    cachedDelta = result;
    return result;
  }
}

class YText extends AbstractType {
  List<void Function()>? pending = [];
  bool hasFormatting = false;

  YText([String? string]) {
    if (string != null) {
      pending!.add(() => insert(0, string));
    }
  }

  static bool equalAttributes(Object? first, Object? second) {
    if (first == second) {
      return true;
    }
    if (first is Map && second is Map) {
      if (first.length != second.length) {
        return false;
      }
      for (final entry in first.entries) {
        if (!second.containsKey(entry.key) || second[entry.key] != entry.value) {
          return false;
        }
      }
      return true;
    }
    if (first is List && second is List) {
      if (first.length != second.length) {
        return false;
      }
      for (var index = 0; index < first.length; index++) {
        if (first[index] != second[index]) {
          return false;
        }
      }
      return true;
    }
    return false;
  }

  static void updateCurrentAttributes(Map<String, Object?> currentAttributes, ContentFormat format) {
    if (format.value == null) {
      currentAttributes.remove(format.key);
    } else {
      currentAttributes[format.key] = format.value;
    }
  }

  static int cleanupFormattingGap(
    Transaction transaction,
    Item startItem,
    Item? currentItem,
    Map<String, Object?> startAttributes,
    Map<String, Object?> currentAttributes,
  ) {
    Item? end = startItem;
    final endFormats = <String, ContentFormat>{};
    while (end != null && (!end.countable || end.deleted)) {
      final content = end.content;
      if (!end.deleted && content is ContentFormat) {
        endFormats[content.key] = content;
      }
      end = end.right;
    }
    var cleanups = 0;
    var reachedCurrent = false;
    Item? start = startItem;
    while (start != end) {
      final current = start!;
      if (currentItem == current) {
        reachedCurrent = true;
      }
      if (!current.deleted) {
        final content = current.content;
        if (content is ContentFormat) {
          final key = content.key;
          final value = content.value;
          final startAttributeValue = startAttributes[key];
          if (!identical(endFormats[key], content) || startAttributeValue == value) {
            current.delete(transaction);
            cleanups++;
            if (!reachedCurrent && currentAttributes[key] == value && startAttributeValue != value) {
              if (startAttributeValue == null) {
                currentAttributes.remove(key);
              } else {
                currentAttributes[key] = startAttributeValue;
              }
            }
          }
          if (!reachedCurrent && !current.deleted) {
            updateCurrentAttributes(currentAttributes, content);
          }
        }
      }
      start = current.right;
    }
    return cleanups;
  }

  static void cleanupContextlessFormattingGap(Transaction transaction, Item? startItem) {
    var item = startItem;
    while (item != null && item.right != null && (item.right!.deleted || !item.right!.countable)) {
      item = item.right;
    }
    final attributes = <String>{};
    while (item != null && (item.deleted || !item.countable)) {
      final content = item.content;
      if (!item.deleted && content is ContentFormat) {
        if (attributes.contains(content.key)) {
          item.delete(transaction);
        } else {
          attributes.add(content.key);
        }
      }
      item = item.left;
    }
  }

  int cleanupFormatting() {
    var result = 0;
    document!.transact((transaction) {
      var startItem = start;
      var end = start;
      var startAttributes = <String, Object?>{};
      final currentAttributes = <String, Object?>{};
      while (end != null) {
        if (!end.deleted) {
          final content = end.content;
          if (content is ContentFormat) {
            updateCurrentAttributes(currentAttributes, content);
          } else {
            result += cleanupFormattingGap(transaction, startItem!, end, startAttributes, currentAttributes);
            startAttributes = Map.of(currentAttributes);
            startItem = end;
          }
        }
        end = end.right;
      }
    });
    return result;
  }

  static void cleanupAfterTransaction(Transaction transaction) {
    final needFullCleanup = <YText>{};
    final document = transaction.document;
    for (final entry in transaction.afterState.entries) {
      final client = entry.key;
      final afterClock = entry.value;
      final clock = transaction.beforeState[client] ?? 0;
      if (afterClock == clock) {
        continue;
      }
      StructStore.iterateStructs(transaction, document.store.clients[client]!, clock, afterClock, (struct) {
        if (struct is Item && !struct.deleted && struct.content is ContentFormat) {
          final parent = struct.parent;
          if (parent is YText) {
            needFullCleanup.add(parent);
          }
        }
      });
    }
    document.transact((innerTransaction) {
      transaction.deleteSet.iterateDeletedStructs(transaction, (AbstractStruct struct) {
        if (struct is! Item) {
          return;
        }
        final parent = struct.parent;
        if (parent is! YText || !parent.hasFormatting || needFullCleanup.contains(parent)) {
          return;
        }
        if (struct.content is ContentFormat) {
          needFullCleanup.add(parent);
        } else {
          cleanupContextlessFormattingGap(innerTransaction, struct);
        }
      });
      for (final text in needFullCleanup) {
        text.cleanupFormatting();
      }
    });
  }

  ItemTextListPosition findPosition(Transaction transaction, int index) {
    final position = ItemTextListPosition(null, start, 0, {});
    position.findNext(transaction, index);
    return position;
  }

  int get length => typeLength;

  @override
  void integrate(document, item) {
    super.integrate(document, item);
    final functions = pending ?? const [];
    pending = null;
    for (final function in functions) {
      function();
    }
  }

  @override
  YText copy() => YText();

  @override
  YText clone() => YText()..applyDelta(toDelta());

  @override
  void callObserver(Transaction transaction, Set<String?> parentSubs) {
    final event = YTextEvent(this, transaction, parentSubs);
    callTypeObservers(transaction, event);
    if (!transaction.local && hasFormatting) {
      transaction.needFormattingCleanup = true;
    }
  }

  @override
  String toString() {
    final buffer = StringBuffer();
    var current = start;
    while (current != null) {
      final content = current.content;
      if (!current.deleted && current.countable && content is ContentString) {
        buffer.write(content.string);
      }
      current = current.right;
    }
    return buffer.toString();
  }

  @override
  Object? toJson() => toString();

  void applyDelta(List<Map<String, Object?>> delta, {bool sanitize = true}) {
    final document = this.document;
    if (document == null) {
      pending!.add(() => applyDelta(delta, sanitize: sanitize));
      return;
    }
    document.transact((transaction) {
      final position = ItemTextListPosition(null, start, 0, {});
      for (var index = 0; index < delta.length; index++) {
        final operation = delta[index];
        final attributes = Map<String, Object?>.of((operation['attributes'] as Map?)?.cast<String, Object?>() ?? {});
        if (operation.containsKey('insert')) {
          final insert = operation['insert'];
          final value = (!sanitize &&
                  insert is String &&
                  index == delta.length - 1 &&
                  position.right == null &&
                  insert.endsWith('\n'))
              ? insert.substring(0, insert.length - 1)
              : insert;
          if (value != null && (value is! String || value.isNotEmpty)) {
            position.insertText(transaction, this, value, attributes);
          }
        } else if (operation.containsKey('retain')) {
          position.formatText(transaction, this, operation['retain'] as int, attributes);
        } else if (operation.containsKey('delete')) {
          position.deleteText(transaction, operation['delete'] as int);
        }
      }
    });
  }

  List<Map<String, Object?>> toDelta() {
    final operations = <Map<String, Object?>>[];
    final currentAttributes = <String, Object?>{};
    final buffer = StringBuffer();
    void packString() {
      if (buffer.isNotEmpty) {
        final operation = <String, Object?>{'insert': buffer.toString()};
        if (currentAttributes.isNotEmpty) {
          operation['attributes'] = Map<String, Object?>.of(currentAttributes);
        }
        operations.add(operation);
        buffer.clear();
      }
    }

    var current = start;
    while (current != null) {
      if (!current.deleted) {
        final content = current.content;
        if (content is ContentString) {
          buffer.write(content.string);
        } else if (content is ContentType || content is ContentEmbed) {
          packString();
          final operation = <String, Object?>{'insert': content.getContent()[0]};
          if (currentAttributes.isNotEmpty) {
            operation['attributes'] = Map<String, Object?>.of(currentAttributes);
          }
          operations.add(operation);
        } else if (content is ContentFormat) {
          packString();
          updateCurrentAttributes(currentAttributes, content);
        }
      }
      current = current.right;
    }
    packString();
    return operations;
  }

  void insert(int index, String text, [Map<String, Object?>? attributes]) {
    if (text.isEmpty) {
      return;
    }
    final document = this.document;
    if (document == null) {
      pending!.add(() => insert(index, text, attributes));
      return;
    }
    document.transact((transaction) {
      final position = findPosition(transaction, index);
      final effectiveAttributes = attributes != null
          ? Map<String, Object?>.of(attributes)
          : Map<String, Object?>.of(position.currentAttributes);
      position.insertText(transaction, this, text, effectiveAttributes);
    });
  }

  void insertEmbed(int index, Object embed, [Map<String, Object?>? attributes]) {
    final document = this.document;
    if (document == null) {
      pending!.add(() => insertEmbed(index, embed, attributes));
      return;
    }
    document.transact((transaction) {
      final position = findPosition(transaction, index);
      position.insertText(transaction, this, embed, Map<String, Object?>.of(attributes ?? {}));
    });
  }

  void delete(int index, int length) {
    if (length == 0) {
      return;
    }
    final document = this.document;
    if (document == null) {
      pending!.add(() => delete(index, length));
      return;
    }
    document.transact((transaction) {
      findPosition(transaction, index).deleteText(transaction, length);
    });
  }

  void format(int index, int length, Map<String, Object?> attributes) {
    if (length == 0) {
      return;
    }
    final document = this.document;
    if (document == null) {
      pending!.add(() => format(index, length, attributes));
      return;
    }
    document.transact((transaction) {
      final position = findPosition(transaction, index);
      if (position.right == null) {
        return;
      }
      position.formatText(transaction, this, length, Map<String, Object?>.of(attributes));
    });
  }

  void removeAttribute(String attributeName) {
    final document = this.document;
    if (document == null) {
      pending!.add(() => removeAttribute(attributeName));
      return;
    }
    document.transact((transaction) => mapDelete(transaction, attributeName));
  }

  void setAttribute(String attributeName, Object? attributeValue) {
    final document = this.document;
    if (document == null) {
      pending!.add(() => setAttribute(attributeName, attributeValue));
      return;
    }
    document.transact((transaction) => mapSet(transaction, attributeName, attributeValue));
  }

  Object? getAttribute(String attributeName) => mapGet(attributeName);

  Map<String, Object?> getAttributes() => mapGetAll();

  @override
  void write(UpdateEncoder encoder) {
    encoder.writeTypeRef(ContentType.textRefID);
  }
}
