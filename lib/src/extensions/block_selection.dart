import '../core/decoration.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../model/model.dart';
import '../state/state.dart';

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
    if (selection is NodeSelection) return selection.node.isBlock && key.getState(state) == true;
    return selection is AllSelection || !selection.resolvedFrom.sameParent(selection.resolvedTo);
  }

  static List<SelectedBlock> selectedBlocks(EditorState state) {
    if (!spansBlocks(state)) return const [];
    final result = <SelectedBlock>[];
    final selection = state.selection;
    state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
      if (!node.isBlock || containers.contains(node.type.name)) return true;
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

  static final FotionExtension extension = FotionExtension(
    name: 'blockSelection',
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
