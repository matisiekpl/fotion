import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/extensions/block_move.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/state/state.dart';

import 'helpers.dart';

void main() {
  final recorder = FotionBlock(name: 'recorder', placement: BlockPlacement.pinnedEnd, locked: true);
  final fixed = FotionBlock(name: 'fixed', locked: true);

  Map<String, Object?> item(String text, [List<Map<String, Object?>> nested = const []]) => {
        'type': 'listItem',
        'content': [
          TestEditor.paragraph(text),
          if (nested.isNotEmpty) {'type': 'bulletList', 'content': nested},
        ],
      };

  final list = <String, Object?>{
    'type': 'doc',
    'content': [
      {
        'type': 'bulletList',
        'content': [
          item('one'),
          item('two', [item('nested-a'), item('nested-b')]),
        ],
      },
      TestEditor.paragraph('after'),
    ],
  };

  List<String> listTexts(EditorCore editor) {
    final texts = <String>[];
    editor.state.doc.descendants((node, position, parent, index) {
      if (node.type.name == 'paragraph') texts.add(node.textContent);
      return null;
    });
    return texts;
  }

  group('block move', () {
    test('moves a paragraph down and up keeping the cursor inside', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b', 'c']));
      TestEditor.placeCursor(editor, 'a', 1);
      expect(editor.chain().moveBlockDown().run(), isTrue);
      expect(TestEditor.textOf(editor), ['b', 'a', 'c']);
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'a');
      expect(editor.state.selection.resolvedFrom.parentOffset, 1);
      expect(editor.chain().moveBlockUp().run(), isTrue);
      expect(TestEditor.textOf(editor), ['a', 'b', 'c']);
    });

    test('does nothing at document boundaries', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b']));
      TestEditor.placeCursor(editor, 'a');
      expect(editor.chain().moveBlockUp().run(), isFalse);
      expect(TestEditor.textOf(editor), ['a', 'b']);
      TestEditor.placeCursor(editor, 'b');
      expect(editor.chain().moveBlockDown().run(), isFalse);
      expect(TestEditor.textOf(editor), ['a', 'b']);
    });

    test('moves list items among their siblings', () {
      final editor = TestEditor.create(content: list);
      TestEditor.placeCursor(editor, 'one');
      expect(BlockMove.find(editor.state.selection)?.node.type.name, 'listItem');
      editor.chain().moveBlockDown().run();
      expect(listTexts(editor), ['two', 'nested-a', 'nested-b', 'one', 'after']);
    });

    test('moves nested list items only within the nested list', () {
      final editor = TestEditor.create(content: list);
      TestEditor.placeCursor(editor, 'nested-b');
      expect(editor.chain().moveBlockUp().run(), isTrue);
      expect(listTexts(editor), ['one', 'two', 'nested-b', 'nested-a', 'after']);
      expect(editor.chain().moveBlockUp().run(), isFalse);
    });

    test('moves a selected atom block', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [TestEditor.paragraph('a'), {'type': 'horizontalRule'}, TestEditor.paragraph('b')],
      });
      final rule = NodeApi(editor).findNodes('horizontalRule').first;
      editor.dispatch(editor.state.transaction.setSelection(NodeSelection.create(editor.state.doc, rule.position)));
      editor.chain().moveBlockUp().run();
      expect(editor.state.doc.firstChild?.type.name, 'horizontalRule');
      expect(editor.state.selection, isA<NodeSelection>());
    });

    test('keeps block ids when moving', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b']));
      final before = editor.state.doc.firstChild?.attrs['id'];
      TestEditor.placeCursor(editor, 'a');
      editor.chain().moveBlockDown().run();
      expect(editor.state.doc.child(1).attrs['id'], before);
    });

    test('refuses to move past pinned and locked blocks', () {
      final editor = TestEditor.create(
        blocks: [recorder, fixed],
        content: {
          'type': 'doc',
          'content': [TestEditor.paragraph('a'), {'type': 'fixed'}, TestEditor.paragraph('b')],
        },
      );
      TestEditor.placeCursor(editor, 'a');
      expect(editor.chain().moveBlockDown().run(), isFalse);
      TestEditor.placeCursor(editor, 'b');
      expect(editor.chain().moveBlockDown().run(), isFalse);
      expect(editor.state.doc.lastChild?.type.name, 'recorder');
    });

    test('does not move the title in title mode', () {
      final editor = TestEditor.create(
        withTitle: true,
        content: {
          'type': 'doc',
          'content': [
            {
              'type': 'heading',
              'attrs': {'level': 1},
              'content': [
                {'type': 'text', 'text': 'Title'},
              ],
            },
            TestEditor.paragraph('a'),
          ],
        },
      );
      TestEditor.placeCursor(editor, 'a');
      expect(editor.chain().moveBlockUp().run(), isFalse);
      TestEditor.placeCursor(editor, 'Title');
      expect(editor.chain().moveBlockDown().run(), isFalse);
    });

    test('duplicates the current block with fresh ids, also with mod-d', () {
      final editor = TestEditor.create(content: list);
      TestEditor.placeCursor(editor, 'two');
      expect(editor.chain().duplicateBlock().run(), isTrue);
      expect(listTexts(editor), ['one', 'two', 'nested-a', 'nested-b', 'two', 'nested-a', 'nested-b', 'after']);
      final ids = <String>[];
      editor.state.doc.descendants((node, position, parent, index) {
        final id = node.attrs['id'];
        if (id is String) ids.add(id);
        return null;
      });
      expect(ids.toSet().length, ids.length);
      TestEditor.placeCursor(editor, 'after');
      expect(TestEditor.keyDown(editor, 'd', ctrl: true), isTrue);
      expect(TestEditor.textOf(editor).where((text) => text == 'after').length, 2);
    });

    test('moves the whole toggle when its title is selected as a block', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {'type': 'details', 'content': [{'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'Title'}]}, {'type': 'detailsContent', 'content': [TestEditor.paragraph('body')]}]},
          TestEditor.paragraph('after'),
        ],
      });
      editor.dispatch(editor.state.transaction.setSelection(NodeSelection.create(editor.state.doc, 1)));
      expect(editor.chain().moveBlockDown().run(), isTrue);
      expect(editor.state.doc.firstChild!.textContent, 'after');
      final selection = editor.state.selection;
      expect(selection, isA<NodeSelection>());
      expect((selection as NodeSelection).node.type.name, 'detailsSummary');
    });

    group('across lists', () {
      List<String> shape(EditorCore editor) {
        final result = <String>[];
        editor.state.doc.forEach((node, offset, index) {
          if (node.type.name == 'paragraph') {
            result.add(node.textContent);
          } else {
            final texts = <String>[];
            node.forEach((item, itemOffset, itemIndex) => texts.add(item.textContent));
            result.add('${node.type.name}(${texts.join(',')})');
          }
        });
        return result;
      }

      Map<String, Object?> listAround() => {
            'type': 'doc',
            'content': [
              TestEditor.paragraph('p'),
              {'type': 'bulletList', 'content': [item('a'), item('b')]},
              TestEditor.paragraph('q'),
            ],
          };

      test('moves a paragraph past list items one at a time', () {
        final editor = TestEditor.create(content: listAround());
        TestEditor.placeCursor(editor, 'p', 1);
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(shape(editor), ['bulletList(a)', 'p', 'bulletList(b)', 'q']);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'p');
        expect(editor.state.selection.resolvedFrom.parentOffset, 1);
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(shape(editor), ['bulletList(a,b)', 'p', 'q']);
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(shape(editor), ['p', 'bulletList(a,b)', 'q']);
      });

      test('moves the first item out of the list and the last item below it', () {
        final editor = TestEditor.create(content: listAround());
        TestEditor.placeCursor(editor, 'a', 1);
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(shape(editor), ['bulletList(a)', 'p', 'bulletList(b)', 'q']);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'a');
        TestEditor.placeCursor(editor, 'b', 1);
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(shape(editor).sublist(0, 4), ['bulletList(a)', 'p', 'q', 'bulletList(b)']);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'b');
      });

      test('moves with Mod-Shift-Arrow keys', () {
        final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b']));
        TestEditor.placeCursor(editor, 'a', 1);
        TestEditor.keyDown(editor, 'ArrowDown', ctrl: true, shift: true);
        expect(TestEditor.textOf(editor).sublist(0, 2), ['b', 'a']);
      });
    });

    test('moves the block selection to the copy after duplicating a selected block', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b']));
      editor.dispatch(editor.state.transaction.setSelection(NodeSelection.create(editor.state.doc, 0)).setMeta(EditorMeta.selectBlock, true));
      expect(editor.chain().duplicateBlock().run(), isTrue);
      expect(TestEditor.textOf(editor).sublist(0, 3), ['a', 'a', 'b']);
      expect(editor.state.selection, isA<NodeSelection>());
      expect(editor.state.selection.from, 3);
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
    });

    test('deletes the current block but never a fixed one', () {
      final editor = TestEditor.create(blocks: [fixed], content: TestEditor.paragraphs(['a', 'b']));
      TestEditor.placeCursor(editor, 'a');
      expect(editor.chain().deleteBlock().run(), isTrue);
      expect(TestEditor.textOf(editor).first, 'b');
      editor.chain().insertContentAt(0, {'type': 'fixed'}).run();
      editor.chain().setNodeSelection(0).run();
      expect(editor.chain().deleteBlock().run(), isFalse);
    });

    test('is a single undo step', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b', 'c']));
      TestEditor.placeCursor(editor, 'a');
      editor.chain().moveBlockDown().run();
      editor.undo();
      expect(TestEditor.textOf(editor), ['a', 'b', 'c']);
    });

    test('moves blocks with alt+shift+arrows', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b']));
      TestEditor.placeCursor(editor, 'a');
      expect(TestEditor.keyDown(editor, 'ArrowDown', alt: true, shift: true), isTrue);
      expect(TestEditor.textOf(editor), ['b', 'a']);
      expect(TestEditor.keyDown(editor, 'ArrowUp', alt: true, shift: true), isTrue);
      expect(TestEditor.textOf(editor), ['a', 'b']);
    });

    test('syncs a move to a collaborator without duplicating blocks', () {
      final pair = TestEditor.collaborativePair();
      pair.left.setContent(TestEditor.paragraphs(['a', 'b', 'c']));
      TestEditor.placeCursor(pair.left, 'a');
      pair.left.chain().moveBlockDown().run();
      expect(TestEditor.textOf(pair.right), ['b', 'a', 'c']);
      expect(pair.right.getJson(), pair.left.getJson());
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });

    test('converges when a collaborator edits a block that is being moved', () {
      final pair = TestEditor.collaborativePair();
      final left = pair.left;
      final right = pair.right;
      left.setContent(TestEditor.paragraphs(['a', 'b']));
      pair.disconnect();
      TestEditor.placeCursor(left, 'a');
      left.chain().moveBlockDown().run();
      TestEditor.placeCursor(right, 'a');
      right.chain().insertContent('!').run();
      final reconnect = LocalSync.connectLocalPeers([pair.first, pair.second]);
      expect(TestEditor.textOf(left), TestEditor.textOf(right));
      expect(left.getJson(), right.getJson());
      expect(TestEditor.textOf(left)[1], 'a');
      expect(TestEditor.textOf(left).join(), contains('!'));
      reconnect();
      left.destroy();
      right.destroy();
    });
  });
}
