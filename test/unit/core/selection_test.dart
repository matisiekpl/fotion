import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/extensions/behavior.dart';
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

  String selectedText(EditorCore editor) => editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, '|');

  final Map<String, Object?> mixed = {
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
  };

  group('block selection', () {
    test('keeps text selection inside a single block', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', 'beta']));
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 2, 4)));
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      expect(rootClass(editor), isFalse);
      expect(highlighted(editor), isEmpty);
    });

    test('keeps a partial text selection across several blocks', () {
      final editor = TestEditor.create(content: mixed);
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 3, 22)));
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      expect(rootClass(editor), isFalse);
      expect(highlighted(editor), isEmpty);
      expect(selectedText(editor), 'pha|inside|it');
    });

    test('highlights whole blocks for a cross-block text selection marked as block selection', () {
      final editor = TestEditor.create(content: mixed);
      final end = editor.state.doc.content.size - editor.state.doc.lastChild!.nodeSize - 2;
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 3, end)).setMeta(EditorMeta.selectBlock, true));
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

  group('select all', () {
    test('selects the block text on the first press and every block on the second', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', 'beta']));
      TestEditor.placeCursor(editor, 'alpha', 2);
      Behavior.selectAll(editor);
      expect(selectedText(editor), 'alpha');
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      expect(highlighted(editor), isEmpty);
      Behavior.selectAll(editor);
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(rootClass(editor), isTrue);
      expect(highlighted(editor), ['paragraph', 'paragraph']);
    });

    test('extends a partial selection inside a block to the whole block text', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', 'beta']));
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 2, 4)));
      Behavior.selectAll(editor);
      expect(selectedText(editor), 'alpha');
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
    });

    test('selects every block on the first press in an empty block', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', '']));
      editor.chain().setTextSelection(editor.state.doc.content.size - 1).run();
      Behavior.selectAll(editor);
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(highlighted(editor), ['paragraph', 'paragraph']);
    });

    test('selects every block after a partial selection across blocks', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', 'beta']));
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 3, 10)));
      Behavior.selectAll(editor);
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(highlighted(editor), ['paragraph', 'paragraph']);
    });

    test('selects the list item text first and every block next', () {
      final editor = TestEditor.create(content: mixed);
      TestEditor.placeCursor(editor, 'item', 1);
      Behavior.selectAll(editor);
      expect(selectedText(editor), 'item');
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      Behavior.selectAll(editor);
      expect(highlighted(editor), ['paragraph', 'callout', 'listItem', 'paragraph']);
    });

    test('selects the title text in the title and the content blocks in two steps below it', () {
      final editor = TestEditor.create(withTitle: true, content: {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [
              {'type': 'text', 'text': 'Title'},
            ],
          },
          TestEditor.paragraph('alpha'),
          TestEditor.paragraph('beta'),
        ],
      });
      TestEditor.placeCursor(editor, 'Title', 2);
      Behavior.selectAll(editor);
      expect(selectedText(editor), 'Title');
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      TestEditor.placeCursor(editor, 'beta', 1);
      Behavior.selectAll(editor);
      expect(selectedText(editor), 'beta');
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
      Behavior.selectAll(editor);
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(highlighted(editor), ['paragraph', 'paragraph']);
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
