import 'dart:math' as math;

import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../model/model.dart';
import '../state/state.dart';
import '../transform/structure.dart';
import 'behavior.dart';
import 'block_selection.dart';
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
  static const Set<String> containerTypes = {'callout', 'detailsContent'};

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
    } else if (resolved.node(depth).type.name == 'detailsSummary') {
      depth--;
    } else if (parent.type.name == 'blockquote') {
      depth--;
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

  static bool isOpenContainer(EditorCore editor, Node node, int position) {
    if (node.type.name == 'callout') return true;
    return node.type.name == 'details' && editor.isToggleOpen(position);
  }

  static bool? moveAcrossContainers(EditorCore editor, Transaction transaction, MovableBlock block, MoveDirection direction) {
    final resolved = transaction.doc.resolve(block.position);
    final up = direction == MoveDirection.up;
    final siblingIndex = up ? block.index - 1 : block.index + 1;
    int target;
    ({int from, int to})? replace;
    if (siblingIndex < 0 || siblingIndex >= block.parent.childCount) {
      if (!containerTypes.contains(block.parent.type.name)) return null;
      final depth = block.parent.type.name == 'detailsContent' ? resolved.depth - 1 : resolved.depth;
      target = up ? resolved.before(depth) : resolved.after(depth);
    } else {
      final sibling = block.parent.child(siblingIndex);
      final siblingPosition = up ? block.position - sibling.nodeSize : block.position + block.node.nodeSize;
      if (!isOpenContainer(editor, sibling, siblingPosition)) return null;
      if (isFixed(editor, block.node) || isFixed(editor, sibling)) return false;
      final details = sibling.type.name == 'details';
      final inner = details ? sibling.lastChild! : sibling;
      final innerStart = details ? siblingPosition + 1 + sibling.firstChild!.nodeSize + 1 : siblingPosition + 1;
      final innerEnd = innerStart + inner.content.size;
      final only = inner.childCount == 1 ? inner.firstChild! : null;
      if (only != null && only.type.name == 'paragraph' && only.content.size == 0) replace = (from: innerStart, to: innerEnd);
      target = up ? innerEnd : innerStart;
    }
    if (isFixed(editor, block.node)) return false;
    final selection = transaction.selection;
    final steps = transaction.steps.length;
    if (block.parent.childCount == 1) {
      transaction.replaceWith(block.position, block.position + block.node.nodeSize, [transaction.doc.type.schema.nodes['paragraph']!.create()]);
    } else {
      transaction.delete(block.position, block.position + block.node.nodeSize);
    }
    final mapping = transaction.mapping.slice(steps);
    final position = mapping.map(replace?.from ?? target);
    if (replace != null) {
      transaction.replaceWith(position, mapping.map(replace.to), [block.node]);
    } else {
      transaction.insert(position, block.node);
    }
    setMovedSelection(transaction, selection, position - block.position);
    return true;
  }

  static bool move(EditorCore editor, Transaction transaction, MoveDirection direction) {
    final moved = moveSelectedBlocks(editor, transaction, direction) ?? moveSingle(editor, transaction, direction);
    if (moved && BlockSelection.spansBlocks(editor.state)) transaction.setMeta(EditorMeta.selectBlock, true);
    return moved;
  }

  static NodeRange? selectedRange(EditorCore editor, Selection selection) {
    final range = BlockSelection.spansBlocks(editor.state) || !selection.resolvedFrom.sameParent(selection.resolvedTo) ? selection.resolvedFrom.blockRange(selection.resolvedTo) : null;
    return range != null && range.endIndex - range.startIndex > 1 ? range : null;
  }

  static bool? moveSelectedBlocks(EditorCore editor, Transaction transaction, MoveDirection direction) {
    final selection = transaction.selection;
    final range = selectedRange(editor, selection);
    if (range == null) return null;
    final up = direction == MoveDirection.up;
    final siblingIndex = up ? range.startIndex - 1 : range.endIndex;
    if (siblingIndex < 0 || siblingIndex >= range.parent.childCount) return false;
    final sibling = range.parent.child(siblingIndex);
    final nodes = [for (var index = range.startIndex; index < range.endIndex; index++) range.parent.child(index)];
    final block = MovableBlock(sibling, 0, range.parent, siblingIndex, range.resolvedFrom.start(range.depth));
    if (isFixed(editor, sibling) || nodes.any((node) => isFixed(editor, node)) || isTitle(editor, block, siblingIndex) || isTitle(editor, block, range.startIndex)) return false;
    final start = up ? range.start - sibling.nodeSize : range.start;
    final end = up ? range.end : range.end + sibling.nodeSize;
    transaction.replaceWith(start, end, up ? [...nodes, sibling] : [sibling, ...nodes]);
    setMovedSelection(transaction, selection, up ? -sibling.nodeSize : sibling.nodeSize);
    return true;
  }

  static bool moveSingle(EditorCore editor, Transaction transaction, MoveDirection direction) {
    final block = find(transaction.selection);
    if (block == null) return false;
    final across = moveAcrossLists(editor, transaction, block, direction);
    if (across != null) return across;
    final container = moveAcrossContainers(editor, transaction, block, direction);
    if (container != null) return container;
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

  static int dropBeside(Node document, int position, Slice slice, [bool Function(int item)? below]) {
    final first = slice.content.firstChild;
    if (first == null || itemTypes.contains(first.type.name)) return position;
    final resolved = document.resolve(position);
    for (var depth = resolved.depth; depth > 0; depth--) {
      if (!itemTypes.contains(resolved.node(depth).type.name)) continue;
      final after = below?.call(resolved.before(depth)) ?? resolved.index(depth) > 0;
      return after ? resolved.after(depth) : resolved.before(depth);
    }
    return position;
  }

  static bool dropBetweenItems(EditorCore editor, DropEvent event) {
    final slice = event.slice;
    final first = slice?.content.firstChild;
    if (!event.moved || slice == null || first == null || itemTypes.contains(first.type.name) || event.sourceFrom == null || event.sourceTo == null) return false;
    final transaction = editor.state.transaction..deleteRange(event.sourceFrom!, event.sourceTo!);
    final mapped = transaction.mapping.map(event.position);
    final between = Behavior.listTypes.contains(transaction.doc.resolve(mapped).parent.type.name);
    final position = between ? mapped : dropBeside(transaction.doc, Structure.dropPoint(transaction.doc, mapped, slice) ?? mapped, slice);
    final resolved = transaction.doc.resolve(position);
    if (!Behavior.listTypes.contains(resolved.parent.type.name)) return false;
    var target = position;
    if (resolved.index() == 0) {
      target = resolved.before();
    } else if (resolved.index() == resolved.parent.childCount) {
      target = resolved.after();
    } else {
      transaction.split(position);
      target = position + 1;
    }
    transaction.replaceRange(target, target, slice);
    editor.dispatch(transaction.scrollIntoView().setMeta(EditorMeta.uiEvent, 'drop'));
    return true;
  }

  static bool duplicate(EditorCore editor, Transaction transaction) {
    final range = selectedRange(editor, transaction.selection);
    if (range != null) {
      final nodes = <Node>[];
      for (var index = range.startIndex; index < range.endIndex; index++) {
        final node = range.parent.child(index);
        if (isFixed(editor, node)) return false;
        nodes.add(node.type.create({...node.attrs, if (node.attrs.containsKey('id')) 'id': null}, node.content, node.marks));
      }
      transaction.insert(range.end, nodes);
      transaction.setSelection(TextSelection.between(transaction.doc.resolve(range.end), transaction.doc.resolve(range.end + range.end - range.start))).setMeta(EditorMeta.selectBlock, true);
      return true;
    }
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
    handleDrop: dropBetweenItems,
    keyboardShortcuts: (editor) => {
      'Alt-Shift-ArrowUp': EditorRules.chained(editor, (chain) => chain.moveBlockUp()),
      'Alt-Shift-ArrowDown': EditorRules.chained(editor, (chain) => chain.moveBlockDown()),
      'Mod-Shift-ArrowUp': EditorRules.chained(editor, (chain) => chain.moveBlockUp()),
      'Mod-Shift-ArrowDown': EditorRules.chained(editor, (chain) => chain.moveBlockDown()),
      'Mod-d': EditorRules.chained(editor, (chain) => chain.duplicateBlock()),
    },
  );
}
