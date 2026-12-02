import '../core/editor.dart';
import '../core/extension.dart';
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

  static bool move(EditorCore editor, Transaction transaction, MoveDirection direction) {
    final block = find(transaction.selection);
    if (block == null) return false;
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
    final delta = up ? -sibling.nodeSize : sibling.nodeSize;
    if (selection is NodeSelection) {
      transaction.setSelection(NodeSelection.create(transaction.doc, selection.from + delta));
    } else {
      transaction.setSelection(TextSelection.create(transaction.doc, selection.anchor + delta, selection.head + delta));
    }
    transaction.scrollIntoView();
    return true;
  }

  static bool duplicate(EditorCore editor, Transaction transaction) {
    final block = find(transaction.selection);
    if (block == null || isFixed(editor, block.node)) return false;
    final attrs = {...block.node.attrs};
    if (attrs.containsKey('id')) attrs['id'] = null;
    transaction.insert(block.position + block.node.nodeSize, block.node.type.create(attrs, block.node.content, block.node.marks));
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
      'Mod-d': EditorRules.chained(editor, (chain) => chain.duplicateBlock()),
    },
  );
}
