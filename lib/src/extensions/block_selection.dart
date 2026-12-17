import '../commands/commands.dart';
import '../core/decoration.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../model/model.dart';
import '../state/state.dart';
import 'behavior.dart';
import 'block_move.dart';

class SelectedBlock {
  final Node node;
  final int position;

  const SelectedBlock(this.node, this.position);
}

class BlockSelection {
  static final PluginKey<bool> key = PluginKey<bool>('fotionBlockSelection');
  static const Set<String> containers = {'bulletList', 'orderedList', 'taskList', 'detailsContent'};
  static const String selectedClass = 'votion-block-selected';
  static const String contentClass = 'votion-content--blocks-selected';

  static bool spansBlocks(EditorState state) {
    final selection = state.selection;
    if (selection.empty) return false;
    if (selection is AllSelection) return true;
    if (selection is NodeSelection && !selection.node.isBlock) return false;
    return key.getState(state) == true;
  }

  static List<SelectedBlock> selectedBlocks(EditorState state) {
    if (!spansBlocks(state)) return const [];
    final result = <SelectedBlock>[];
    final selection = state.selection;
    state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
      if (!node.isBlock || containers.contains(node.type.name) || (node.firstChild?.isBlock == true && selection.from >= position + 1 + node.firstChild!.nodeSize)) return true;
      if (!node.type.spec.selectable) return false;
      result.add(SelectedBlock(node, position));
      return false;
    });
    return result;
  }

  static bool selectBlock(EditorCore editor, int position) {
    final node = editor.state.doc.nodeAt(position);
    if (node == null || !node.isBlock || !NodeSelection.isSelectable(node)) return false;
    editor.dispatch(editor.state.transaction.setSelection(NodeSelection.create(editor.state.doc, position)).setMeta(EditorMeta.selectBlock, true));
    return true;
  }

  static bool selectAtomOnPointer(EditorCore editor, int inside) {
    if (!editor.editable || inside < 0) return false;
    final node = editor.state.doc.nodeAt(inside);
    if (node == null || !node.isAtom || !node.isBlock || !node.type.spec.selectable) return false;
    return selectBlock(editor, inside);
  }

  static MovableBlock blockAt(EditorState state, int position) {
    final resolved = state.doc.resolve(position);
    return MovableBlock(resolved.nodeAfter!, position, resolved.parent, resolved.index(), resolved.start());
  }

  static MovableBlock? neighbour(EditorCore editor, MovableBlock block, int direction) {
    final state = editor.state;
    var current = block;
    while (true) {
      final index = current.index + direction;
      if (index >= 0 && index < current.parent.childCount) {
        final sibling = current.parent.child(index);
        final position = direction > 0 ? current.position + current.node.nodeSize : current.position - sibling.nodeSize;
        final target = Behavior.listTypes.contains(sibling.type.name)
            ? blockAt(state, direction > 0 ? position + 1 : position + sibling.nodeSize - 1 - sibling.lastChild!.nodeSize)
            : blockAt(state, position);
        return BlockMove.isTitle(editor, target, target.index) || !target.node.type.spec.selectable ? null : target;
      }
      if (identical(current.parent.type, current.parent.type.schema.topNodeType)) return null;
      final resolved = state.doc.resolve(current.position);
      final outer = blockAt(state, resolved.before(current.parent.type.name == 'detailsContent' ? resolved.depth - 1 : resolved.depth));
      if (direction < 0 && !Behavior.listTypes.contains(outer.node.type.name)) return outer;
      current = outer;
    }
  }

  static bool selectBlocks(EditorCore editor, MovableBlock anchor, MovableBlock head) {
    final document = editor.state.doc;
    final Selection selection = anchor.position == head.position
        ? NodeSelection.create(document, anchor.position)
        : head.position > anchor.position
            ? TextSelection.between(document.resolve(anchor.position), document.resolve(head.position + head.node.nodeSize))
            : TextSelection.between(document.resolve(anchor.position + anchor.node.nodeSize), document.resolve(head.position));
    editor.dispatch(editor.state.transaction.setSelection(selection).setMeta(EditorMeta.selectBlock, true).scrollIntoView());
    return true;
  }

  static bool collapseSelection(EditorCore editor) {
    final state = editor.state;
    final selection = state.selection;
    if (!spansBlocks(state)) return false;
    final head = selection is NodeSelection ? null : BlockMove.find(Selection.near(state.doc.resolve(selection.head), selection.anchor < selection.head ? -1 : 1));
    return head == null ? true : selectBlocks(editor, head, head);
  }

  static bool moveSelection(EditorCore editor, int direction, bool extend) {
    final state = editor.state;
    final selection = state.selection;
    if (!spansBlocks(state)) return false;
    final forward = selection.anchor < selection.head;
    final anchor = selection is NodeSelection ? BlockMove.find(selection) : BlockMove.find(Selection.near(state.doc.resolve(selection.anchor), forward ? 1 : -1));
    final head = selection is NodeSelection
        ? anchor
        : extend
            ? BlockMove.find(Selection.near(state.doc.resolve(selection.head), forward ? -1 : 1))
            : BlockMove.find(Selection.near(state.doc.resolve(direction < 0 ? selection.from : selection.to), -direction));
    final target = head == null ? null : neighbour(editor, head, direction);
    if (anchor == null || target == null) return true;
    return selectBlocks(editor, extend ? anchor : target, target);
  }

  static bool selectCurrent(EditorCore editor) {
    final state = editor.state;
    if (spansBlocks(state)) {
      editor.dispatch(state.transaction.setSelection(Selection.near(state.doc.resolve(state.selection.from))));
      editor.blur();
      return true;
    }
    final block = BlockMove.find(editor.state.selection);
    if (block == null || BlockMove.isTitle(editor, block, block.index)) return false;
    return selectBlocks(editor, block, block);
  }

  static bool editSelected(EditorCore editor) {
    final state = editor.state;
    if (!spansBlocks(state)) return false;
    var end = -1;
    state.doc.nodesBetween(state.selection.from, state.selection.to, (node, position, parent, index) {
      if (node.isTextblock) end = position + node.nodeSize - 1;
      return !node.isTextblock;
    });
    if (end < 0) return false;
    editor.dispatch(state.transaction.setSelection(TextSelection.create(state.doc, end)));
    return true;
  }

  static bool nodeSelected(EditorState state) => state.selection is NodeSelection && spansBlocks(state);

  static bool deleteSelected(EditorCore editor, EditorState state, Dispatch? dispatch) {
    if (state.selection is! TextSelection) return false;
    final blocks = selectedBlocks(state).where((block) => !BlockMove.isFixed(editor, block.node)).toList();
    if (blocks.isEmpty) return false;
    if (dispatch != null) {
      final transaction = state.transaction;
      for (final block in blocks.reversed) {
        transaction.deleteRange(block.position, block.position + block.node.nodeSize);
      }
      dispatch(transaction.setSelection(Selection.near(transaction.doc.resolve(transaction.mapping.map(blocks.first.position)))).scrollIntoView());
    }
    return true;
  }

  static final FotionExtension keyboard = FotionExtension(
    name: 'blockKeyboard',
    priority: 50,
    keyboardShortcuts: (editor) => {
      'Escape': (state, dispatch, view) => selectCurrent(editor),
      'ArrowUp': (state, dispatch, view) => moveSelection(editor, -1, false),
      'ArrowDown': (state, dispatch, view) => moveSelection(editor, 1, false),
      'Shift-ArrowUp': (state, dispatch, view) => moveSelection(editor, -1, true),
      'Shift-ArrowDown': (state, dispatch, view) => moveSelection(editor, 1, true),
      for (final key in const ['ArrowLeft', 'ArrowRight', 'Shift-ArrowLeft', 'Shift-ArrowRight']) key: (state, dispatch, view) => collapseSelection(editor),
      'Tab': (state, dispatch, view) => nodeSelected(state),
    },
  );

  static final FotionExtension extension = FotionExtension(
    name: 'blockSelection',
    priority: 1001,
    keyboardShortcuts: (editor) => {
      'Enter': (state, dispatch, view) => editSelected(editor),
      'Backspace': (state, dispatch, view) => deleteSelected(editor, state, dispatch),
      'Delete': (state, dispatch, view) => deleteSelected(editor, state, dispatch),
    },
    plugins: (editor) => [
      Plugin<bool>(PluginSpec<bool>(
        key: key,
        state: StateField<bool>(
          init: (config, instance) => false,
          apply: (transaction, selected, oldState, newState) {
            if (transaction.getMeta(EditorMeta.selectBlock) == true) return true;
            if (transaction.selectionSet && !newState.selection.eq(oldState.selection)) return false;
            return selected;
          },
        ),
        props: PluginProps(
          handleTextInput: (view, from, to, text) => spansBlocks(view.state),
          attributes: (state) => spansBlocks(state) ? const {'class': contentClass} : const {},
          decorations: (state) => DecorationSet.create(state.doc, [
            for (final block in selectedBlocks(state))
              Decoration.node(block.position, block.position + block.node.nodeSize, key: 'block-selection', attributes: const {'class': selectedClass}),
          ]),
        ),
      )),
    ],
  );
}

class AtomPosition {
  static int adjust(Node document, {required int position, required int inside, bool dragging = false, bool lowerHalf = false}) {
    if (inside < 0) return position;
    final node = document.nodeAt(inside);
    if (node == null || !node.isAtom || !node.isBlock || position != inside + node.nodeSize) return position;
    if (dragging && lowerHalf) return position;
    return inside;
  }
}
