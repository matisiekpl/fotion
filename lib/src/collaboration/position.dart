import 'dart:math' as math;

import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';
import 'binding.dart';
import 'yjs/yjs.dart' hide Transaction;

class RelativeSelection {
  final String type;
  final int? depth;
  final RelativePosition anchor;
  final RelativePosition head;
  final int absoluteAnchor;
  final int absoluteHead;

  const RelativeSelection(this.type, this.depth, this.anchor, this.head, this.absoluteAnchor, this.absoluteHead);
}

extension Positions on ProsemirrorBinding {
  static AbstractType? typeOf(Item? item) {
    final content = item?.content;
    return content is ContentType ? content.type : null;
  }

  RelativePosition rootPosition(AbstractType type) =>
      RelativePosition(type.item?.id, type.item == null ? document.findRootTypeKey(type) : null, null);

  int? sizeOf(AbstractType type) {
    if (type is YXmlText) return type.typeLength;
    final node = mapping[type];
    return node is Node ? node.nodeSize : null;
  }

  RelativePosition relativePosition(int position) {
    if (position == 0) return RelativePosition.createRelativePositionFromTypeIndex(fragment, 0, -1);
    var remaining = position;
    var current = typeOf(fragment.first);
    while (current != null && !identical(fragment, current)) {
      if (current is YXmlText) {
        if (current.typeLength >= remaining) return RelativePosition.createRelativePositionFromTypeIndex(current, remaining, -1);
        remaining -= current.typeLength;
        if (current.item?.next != null) {
          current = typeOf(current.item!.next);
        } else {
          do {
            current = current!.item?.parentType;
            remaining--;
          } while (!identical(current, fragment) && current != null && current.item != null && current.item!.next == null);
          if (current != null && !identical(current, fragment)) current = typeOf(current.item?.next);
        }
      } else {
        final mapped = mapping[current];
        final size = mapped is Node ? mapped.nodeSize : 0;
        if (current.first != null && remaining < size) {
          current = typeOf(current.first);
          remaining--;
        } else {
          if (remaining == 1 && current.typeLength == 0 && size > 1) return rootPosition(current);
          remaining -= size;
          if (current.item?.next != null) {
            current = typeOf(current.item!.next);
          } else {
            if (remaining == 0) return rootPosition(current.item == null ? current : current.item!.parentType);
            do {
              current = current!.item?.parentType;
              if (current == null) throw StateError('Unexpected case');
              remaining--;
            } while (!identical(current, fragment) && current.item != null && current.item!.next == null);
            if (!identical(current, fragment)) current = typeOf(current.item?.next);
          }
        }
      }
      if (current == null) throw StateError('Unexpected case');
      if (remaining == 0 && current.runtimeType != YXmlText && !identical(current, fragment)) {
        return RelativePosition.create(current.item!.parentType, current.item!.id);
      }
    }
    return RelativePosition.createRelativePositionFromTypeIndex(fragment, fragment.typeLength, -1);
  }

  int? absolutePosition(RelativePosition relative) {
    final decoded = RelativePosition.createAbsolutePositionFromRelativePosition(relative, document);
    if (decoded == null || (!identical(decoded.type, fragment) && !fragment.isParentOf(decoded.type.item))) return null;
    var type = decoded.type;
    var position = 0;
    if (type.runtimeType == YXmlText) {
      position = decoded.index;
    } else if (!(type.item?.deleted ?? false)) {
      final offset = contentOffset(type, decoded.index);
      if (offset == null) return null;
      position = offset + 1;
    }
    while (!identical(type, fragment) && type.item != null) {
      final parent = type.item!.parentType;
      if (parent.item?.deleted ?? false) {
        type = parent;
        continue;
      }
      final offset = parentOffset(parent, type);
      if (offset == null) return null;
      position += offset + 1;
      type = parent;
    }
    if (decoded.type is YXmlText && relative.item != null && (decoded.type.item?.deleted ?? false)) return null;
    return position - 1;
  }

  int? contentOffset(AbstractType type, int index) {
    var offset = 0;
    var childIndex = 0;
    var item = type.first;
    while (childIndex < type.typeLength && childIndex < index && item != null) {
      final current = item;
      item = item.right;
      if (current.deleted) continue;
      final child = typeOf(current);
      final size = child == null ? null : sizeOf(child);
      if (size == null) return null;
      childIndex++;
      offset += size;
    }
    return offset;
  }

  int? parentOffset(AbstractType parent, AbstractType type) {
    var offset = 0;
    var item = parent.first;
    while (item != null) {
      final child = typeOf(item);
      if (identical(child, type)) break;
      final deleted = item.deleted;
      item = item.right;
      if (deleted) continue;
      final size = child == null ? null : sizeOf(child);
      if (size == null) return null;
      offset += size;
    }
    return offset;
  }

  RelativeSelection relativeSelection(EditorState state) {
    final selection = state.selection;
    final json = selection.toJson();
    final type = json['type'] is String ? json['type'] as String : 'text';
    return RelativeSelection(
      type,
      type == 'nodeRange' && json['depth'] is int ? json['depth'] as int : null,
      relativePosition(selection.anchor),
      relativePosition(selection.head),
      selection.anchor,
      selection.head,
    );
  }

  void restoreSelection(Transaction transaction, RelativeSelection? selection, [Node? oldDocument]) {
    if (selection == null) return;
    final document = transaction.doc;
    if (selection.type == 'all') {
      transaction.setSelection(AllSelection(document));
      return;
    }
    var anchor = absolutePosition(selection.anchor);
    var head = absolutePosition(selection.head);
    if (selection.type == 'node') {
      if (anchor == null) return;
      final resolved = document.resolve(anchor);
      transaction.setSelection(resolved.nodeAfter != null ? NodeSelection.create(document, anchor) : Selection.near(resolved));
      return;
    }
    if (selection.type != 'text') {
      if (anchor == null || head == null) return;
      final clampedAnchor = anchor.clamp(0, document.content.size);
      final clampedHead = head.clamp(0, document.content.size);
      try {
        final restored = Selection.fromJson(document, {
          'type': selection.type,
          'anchor': clampedAnchor,
          'head': clampedHead,
          'depth': ?selection.depth,
        });
        transaction.setSelection(restored.ranges.isEmpty ? Selection.near(document.resolve(clampedAnchor)) : restored);
      } catch (_) {
        transaction.setSelection(Selection.near(document.resolve(clampedAnchor)));
      }
      return;
    }
    if (oldDocument != null) {
      anchor = StructuralPositions.recover(document, oldDocument, selection.absoluteAnchor, anchor);
      head = StructuralPositions.recover(document, oldDocument, selection.absoluteHead, head);
    }
    anchor ??= head;
    head ??= anchor;
    if (anchor != null && head != null) {
      transaction.setSelection(TextSelection.between(document.resolve(anchor), document.resolve(head)));
    }
  }
}

class StructuralPositions {
  static bool attributesEqual(Attrs first, Attrs second) =>
      identical(first, second) || (first.length == second.length && first.keys.every((key) => first[key] == second[key]));

  static bool hasDistinctiveAttributes(Node node) => node.attrs.keys.any((key) {
    final spec = node.type.spec.attrs[key];
    return spec == null || !spec.hasDefault || spec.defaultValue != node.attrs[key];
  });

  static int? recover(Node newDocument, Node oldDocument, int oldAbsolute, int? resolved) {
    if (oldAbsolute < 0 || oldAbsolute > oldDocument.content.size) return resolved;
    final misresolved =
        resolved == null || (oldAbsolute > 1 && resolved <= 1) || isMisresolved(oldDocument, newDocument, oldAbsolute, resolved);
    if (!misresolved) return resolved;
    return findAfterChange(oldDocument, newDocument, oldAbsolute) ?? resolved;
  }

  static bool isMisresolved(Node oldDocument, Node newDocument, int oldAbsolute, int? resolvedAbsolute) {
    if (resolvedAbsolute == null) return false;
    final oldResolved = oldDocument.resolve(oldAbsolute);
    final newResolved = newDocument.resolve(resolvedAbsolute);
    if (!oldResolved.parent.isTextblock) return false;
    if (!newResolved.parent.isTextblock) return true;
    if (oldResolved.parent.textContent != newResolved.parent.textContent) return true;
    if (oldResolved.parentOffset != 0 && newResolved.parentOffset == 0) return true;
    final bothAtStart = oldResolved.parentOffset == 0 && newResolved.parentOffset == 0;
    final suspicious =
        oldResolved.parentOffset != newResolved.parentOffset ||
        !identical(oldResolved.parent.type, newResolved.parent.type) ||
        !attributesEqual(oldResolved.parent.attrs, newResolved.parent.attrs);
    if (bothAtStart || suspicious) {
      final expected = findAfterChange(oldDocument, newDocument, oldAbsolute);
      return expected != null && expected != resolvedAbsolute;
    }
    return false;
  }

  static int? findAfterChange(Node oldDocument, Node newDocument, int absolute) {
    var position = 0;
    var targetIndex = 0;
    for (; targetIndex < oldDocument.childCount; targetIndex++) {
      final child = oldDocument.child(targetIndex);
      if (position + child.nodeSize > absolute) break;
      position += child.nodeSize;
    }
    if (targetIndex >= oldDocument.childCount) return null;
    final target = oldDocument.child(targetIndex);
    final resolvedOld = oldDocument.resolve(absolute);
    int? place(int blockStart, Node block) {
      if (resolvedOld.depth == 0) {
        return math.max(blockStart + 1, math.min(blockStart + (absolute - position), blockStart + block.nodeSize - 1));
      }
      if (resolvedOld.depth > 1) {
        final inner = findAfterChange(resolvedOld.node(1), block, resolvedOld.pos - resolvedOld.start(1));
        return inner == null ? null : blockStart + 1 + inner;
      }
      if (!block.isTextblock) return null;
      return blockStart + 1 + math.min(resolvedOld.parentOffset, block.content.size);
    }

    int? findBy(bool Function(Node node) predicate, [bool requireUnique = false]) {
      var occurrence = 0;
      for (var index = 0; index <= targetIndex; index++) {
        if (predicate(oldDocument.child(index))) occurrence++;
      }
      var matchCount = 0;
      var matchStart = -1;
      Node? matchBlock;
      var newPosition = 0;
      for (var index = 0; index < newDocument.childCount; index++) {
        final child = newDocument.child(index);
        if (predicate(child)) {
          matchCount++;
          if (matchCount == occurrence) {
            matchStart = newPosition;
            matchBlock = child;
          }
        }
        newPosition += child.nodeSize;
      }
      if (matchBlock == null || (requireUnique && (occurrence != 1 || matchCount != 1))) return null;
      return place(matchStart, matchBlock);
    }

    bool sameTypeAndAttributes(Node child) => identical(child.type, target.type) && attributesEqual(child.attrs, target.attrs);
    final oldText = target.textContent;
    return findBy((child) => sameTypeAndAttributes(child) && child.textContent == oldText) ??
        findBy((child) => identical(child.type, target.type) && child.textContent == oldText) ??
        (!target.isTextblock || hasDistinctiveAttributes(target) ? findBy(sameTypeAndAttributes, true) : null) ??
        findBy(
          (child) =>
              sameTypeAndAttributes(child) &&
              oldText.isNotEmpty &&
              child.textContent.isNotEmpty &&
              (oldText.startsWith(child.textContent) || child.textContent.startsWith(oldText)),
          true,
        );
  }

  static bool isStructuralTransaction(Transaction transaction, Node oldDocument) {
    if (!transaction.docChanged) return false;
    if (transaction.doc.childCount != oldDocument.childCount) return true;
    for (final step in transaction.steps) {
      if (step is! ReplaceStep) continue;
      if (step.from == 0 && step.to == oldDocument.content.size) return true;
      if (step.slice.content.size > 0) {
        if (step.slice.content.content.any((node) => node.isBlock)) return true;
      } else if (step.to > step.from) {
        final from = oldDocument.resolve(step.from);
        final to = oldDocument.resolve(step.to);
        if (from.depth == 0 && to.depth == 0 && from.index() != to.index()) return true;
      }
    }
    return false;
  }
}
