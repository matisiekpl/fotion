import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/state/state.dart';

import 'helpers.dart';

void main() {
  List<String> highlighted(EditorCore editor) {
    return [
      for (final decoration in editor.decorations.decorations)
        if (decoration.hasClass(BlockSelection.selectedClass)) editor.state.doc.nodeAt(decoration.from)!.type.name,
    ];
  }

  bool rootClass(EditorCore editor) => (editor.attributes['class'] ?? '').contains(BlockSelection.contentClass);

  group('block selection', () {
    test('keeps text selection inside a single block', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', 'beta']));
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 2, 4)));
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      expect(rootClass(editor), isFalse);
      expect(highlighted(editor), isEmpty);
    });

    test('highlights whole blocks when the selection spans several of them', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          TestEditor.paragraph('alpha'),
          {
            'type': 'callout',
            'content': [TestEditor.paragraph('inside')],
          },
          {
            'type': 'bulletList',
            'content': [
              {
                'type': 'listItem',
                'content': [TestEditor.paragraph('item')],
              },
            ],
          },
          TestEditor.paragraph('omega'),
        ],
      });
      final end = editor.state.doc.content.size - editor.state.doc.lastChild!.nodeSize - 2;
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 3, end)));
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(rootClass(editor), isTrue);
      expect(highlighted(editor), ['paragraph', 'callout', 'listItem']);
    });

    test('highlights every block after select all', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', 'beta', '']));
      editor.chain().selectAll().run();
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(rootClass(editor), isTrue);
      expect(highlighted(editor), hasLength(3));
    });

    test('skips blocks that are not selectable', () {
      final recorder = FotionBlock(name: 'recorder', placement: BlockPlacement.pinnedEnd, locked: true, selectable: false);
      final editor = TestEditor.create(blocks: [recorder], content: TestEditor.paragraphs(['alpha', 'beta']));
      editor.chain().selectAll().run();
      expect(highlighted(editor), ['paragraph', 'paragraph']);
    });

    test('highlights a node selection only when it comes from the block handle', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', 'beta']));
      editor.dispatch(editor.state.transaction.setSelection(NodeSelection.create(editor.state.doc, 0)));
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      editor.dispatch(editor.state.transaction.setSelection(NodeSelection.create(editor.state.doc, 0)).setMeta(EditorMeta.selectBlock, true));
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(highlighted(editor), hasLength(1));
      editor.chain().setTextSelection(2).run();
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
    });

    test('selects atom blocks on pointer down', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          TestEditor.paragraph('a'),
          {'type': 'image', 'attrs': {'src': 'a.png'}},
        ],
      });
      expect(BlockSelection.selectAtomOnPointer(editor, 3), isTrue);
      expect(editor.state.selection, isA<NodeSelection>());
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(BlockSelection.selectAtomOnPointer(editor, 0), isFalse);
    });
  });

  group('atom position', () {
    test('maps a position just after an atom to before it unless dragging over its lower half', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          TestEditor.paragraph('a'),
          {'type': 'horizontalRule'},
          TestEditor.paragraph('b'),
        ],
      });
      expect(AtomPosition.adjust(editor.state.doc, position: 4, inside: 3), 3);
      expect(AtomPosition.adjust(editor.state.doc, position: 4, inside: 3, dragging: true, lowerHalf: true), 4);
      expect(AtomPosition.adjust(editor.state.doc, position: 4, inside: 3, dragging: true), 3);
      expect(AtomPosition.adjust(editor.state.doc, position: 1, inside: 0), 1);
    });
  });
}
