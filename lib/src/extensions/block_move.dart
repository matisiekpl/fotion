import 'dart:math' as math;

import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../model/model.dart';
import '../state/state.dart';
import 'behavior.dart';
import 'rules.dart';

enum MoveDirection { up, down }

class MovableBlock {
  final Node node;
  final int position;
  final Node parent;
  final int index;
  final int parentStart;

  const MovableBlock(this.node, this.position, this.parent, this.index, this.parentStart);
}

class BlockMove {
  static const Set<String> itemTypes = {'listItem', 'taskItem'};

  static MovableBlock? find(Selection selection) {
    if (selection is NodeSelection && selection.node.isBlock) {
      final resolved = selection.resolvedFrom;
      if (selection.node.type.name == 'detailsSummary' && resolved.depth > 0) {
        return MovableBlock(resolved.parent, resolved.before(), resolved.node(resolved.depth - 1), resolved.index(resolved.depth - 1), resolved.start(resolved.depth - 1));
      }
      return MovableBlock(selection.node, selection.from, resolved.parent, resolved.index(), resolved.start());
    }
    final resolved = selection.resolvedFrom;
    var depth = resolved.depth;
    while (depth > 0 && !resolved.node(depth).isBlock) {
      depth--;
    }
    if (depth == 0) return null;
    final parent = resolved.node(depth - 1);
    if (itemTypes.contains(parent.type.name) && resolved.index(depth - 1) == 0 && depth - 1 > 0) {
      depth--;
    } else if (parent.type.name == 'detailsSummary' && depth - 2 > 0) {
      depth -= 2;
    }
    return MovableBlock(resolved.node(depth), resolved.before(depth), resolved.node(depth - 1), resolved.index(depth - 1), resolved.start(depth - 1));
  }

  static bool isFixed(EditorCore editor, Node node) {
    final storage = BehaviorStorage.of(editor);
    if (storage == null) return false;
    if (storage.lockedNodes.contains(node.type.name)) return true;
    return storage.definition(node.type.name)?.isPinned ?? false;
  }

  static bool isTitle(EditorCore editor, MovableBlock block, int index) {
    final withTitle = BehaviorStorage.of(editor)?.withTitle ?? false;
    return withTitle && identical(block.parent.type, block.parent.type.schema.topNodeType) && index == 0;
  }

  static void setMovedSelection(Transaction transaction, Selection selection, int delta) {
    if (selection is NodeSelection) {
      transaction.setSelection(NodeSelection.create(transaction.doc, selection.from + delta));
    } else {
      transaction.setSelection(TextSelection.create(transaction.doc, selection.anchor + delta, selection.head + delta));
    }
    transaction.scrollIntoView();
  }

  static bool? moveAcrossLists(EditorCore editor, Transaction transaction, MovableBlock block, MoveDirection direction) {
    final resolved = transaction.doc.resolve(block.position);
    final depth = Behavior.listTypes.contains(block.parent.type.name) ? resolved.depth - 1 : resolved.depth;
    final container = resolved.node(depth);
    if (itemTypes.contains(container.type.name)) return null;
    final start = resolved.start(depth);
    final units = <({Node node, Node? list, int child, int position})>[];
    container.forEach((child, offset, index) {
      if (!Behavior.listTypes.contains(child.type.name)) {
        units.add((node: child, list: null, child: index, position: start + offset));
        return;
      }
      child.forEach((item, itemOffset, itemIndex) => units.add((node: item, list: child, child: index, position: start + offset + 1 + itemOffset)));
    });
    final current = units.indexWhere((unit) => unit.position == block.position);
    final target = current + (direction == MoveDirection.up ? -1 : 1);
    if (current < 0 || target < 0 || target >= units.length) return null;
    final moving = units[current];
    final neighbour = units[target];
    if (identical(moving.list, neighbour.list)) return null;
    if (isFixed(editor, moving.node) || isFixed(editor, neighbour.node) || isTitle(editor, MovableBlock(block.node, block.position, container, block.index, block.parentStart), neighbour.child)) return false;
    units[current] = neighbour;
    units[target] = moving;
    final first = math.max(0, math.min(moving.child, neighbour.child) - 1);
    final last = math.min(container.childCount - 1, math.max(moving.child, neighbour.child) + 1);
    final nodes = <Node>[];
    Node? groupList;
    final groupItems = <Node>[];
    var size = 0;
    var movedOffset = 0;
    void flush() {
      if (groupList != null) {
        nodes.add(groupList!.type.create(groupList!.attrs, List<Node>.of(groupItems)));
        size += nodes.last.nodeSize;
      }
      groupList = null;
      groupItems.clear();
    }

    for (final unit in units.where((item) => item.child >= first && item.child <= last)) {
      if (unit.list == null || !identical(groupList?.type, unit.list!.type)) flush();
      if (unit.position == moving.position) {
        movedOffset = size + (groupList != null ? 1 + groupItems.fold(0, (total, item) => total + item.nodeSize) : unit.list != null ? 1 : 0);
      }
      if (unit.list != null) {
        groupList ??= unit.list;
        groupItems.add(unit.node);
      } else {
        nodes.add(unit.node);
        size += unit.node.nodeSize;
      }
    }
    flush();
    final from = resolved.posAtIndex(first, depth);
    final selection = transaction.selection;
    transaction.replaceWith(from, resolved.posAtIndex(last + 1, depth), nodes);
    setMovedSelection(transaction, selection, from + movedOffset - moving.position);
    return true;
  }

  static bool move(EditorCore editor, Transaction transaction, MoveDirection direction) {
    final block = find(transaction.selection);
    if (block == null) return false;
    final across = moveAcrossLists(editor, transaction, block, direction);
    if (across != null) return across;
    final up = direction == MoveDirection.up;
    final siblingIndex = up ? block.index - 1 : block.index + 1;
    if (siblingIndex < 0 || siblingIndex >= block.parent.childCount) return false;
    final sibling = block.parent.child(siblingIndex);
    if (isFixed(editor, block.node) || isFixed(editor, sibling) || isTitle(editor, block, siblingIndex) || isTitle(editor, block, block.index)) {
      return false;
    }
    final selection = transaction.selection;
    final start = up ? block.position - sibling.nodeSize : block.position;
    final end = up ? block.position + block.node.nodeSize : block.position + block.node.nodeSize + sibling.nodeSize;
    transaction.replaceWith(start, end, up ? [block.node, sibling] : [sibling, block.node]);
    setMovedSelection(transaction, selection, up ? -sibling.nodeSize : sibling.nodeSize);
    return true;
  }

  static bool duplicate(EditorCore editor, Transaction transaction) {
    final block = find(transaction.selection);
    if (block == null || isFixed(editor, block.node)) return false;
    final attrs = {...block.node.attrs};
    if (attrs.containsKey('id')) attrs['id'] = null;
    transaction.insert(block.position + block.node.nodeSize, block.node.type.create(attrs, block.node.content, block.node.marks));
    if (transaction.selection is NodeSelection) transaction.setSelection(NodeSelection.create(transaction.doc, block.position + block.node.nodeSize)).setMeta(EditorMeta.selectBlock, true);
    return true;
  }

  static bool delete(EditorCore editor, Transaction transaction) {
    final block = find(transaction.selection);
    if (block == null || isFixed(editor, block.node)) return false;
    transaction.delete(block.position, block.position + block.node.nodeSize);
    return true;
  }

  static final FotionExtension extension = FotionExtension(
    name: 'blockMove',
    keyboardShortcuts: (editor) => {
      'Alt-Shift-ArrowUp': EditorRules.chained(editor, (chain) => chain.moveBlockUp()),
      'Alt-Shift-ArrowDown': EditorRules.chained(editor, (chain) => chain.moveBlockDown()),
      'Mod-Shift-ArrowUp': EditorRules.chained(editor, (chain) => chain.moveBlockUp()),
      'Mod-Shift-ArrowDown': EditorRules.chained(editor, (chain) => chain.moveBlockDown()),
      'Mod-d': EditorRules.chained(editor, (chain) => chain.duplicateBlock()),
    },
  );
}
