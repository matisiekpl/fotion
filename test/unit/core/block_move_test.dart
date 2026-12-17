import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/extensions/block_move.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/model/model.dart';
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

    group('across containers', () {
      Map<String, Object?> text(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
      Map<String, Object?> toggle([List<Map<String, Object?>> body = const []]) => {
            'type': 'details',
            'content': [
              {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'T'}]},
              {'type': 'detailsContent', 'content': body.isEmpty ? [{'type': 'paragraph'}] : body},
            ],
          };
      List<String> outline(EditorCore editor) {
        final result = <String>[];
        editor.state.doc.descendants((node, position, parent, index) {
          if (node.isTextblock) result.add(parent!.type.name == 'doc' ? node.textContent : '${parent.type.name}>${node.textContent}');
          return true;
        });
        return result;
      }

      test('moves the whole toggle when the caret is in its title', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle([text('body')]), text('after')]});
        TestEditor.placeCursor(editor, 'T');
        expect(TestEditor.keyDown(editor, 'ArrowDown', ctrl: true, shift: true), isTrue);
        expect(outline(editor), ['before', 'after', 'details>T', 'detailsContent>body', '']);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'T');
        expect(TestEditor.keyDown(editor, 'ArrowUp', ctrl: true, shift: true), isTrue);
        expect(TestEditor.keyDown(editor, 'ArrowUp', ctrl: true, shift: true), isTrue);
        expect(outline(editor), ['details>T', 'detailsContent>body', 'before', 'after', '']);
      });

      test('moves the whole quote when the caret is in it', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), {'type': 'blockquote', 'content': [text('quote')]}, text('after')]});
        TestEditor.placeCursor(editor, 'quote');
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(outline(editor), ['blockquote>quote', 'before', 'after']);
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(outline(editor), ['before', 'after', 'blockquote>quote', '']);
      });

      test('moves the only child of a toggle out above it and leaves the toggle empty', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle([text('child')]), text('after')]});
        editor.toggleVisibility = (position) => true;
        TestEditor.placeCursor(editor, 'child');
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(outline(editor), ['before', 'child', 'details>T', 'detailsContent>', 'after']);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'child');
      });

      test('moves a block into an open toggle and out below it', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle(), text('after')]});
        editor.toggleVisibility = (position) => true;
        TestEditor.placeCursor(editor, 'before');
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(outline(editor), ['details>T', 'detailsContent>before', 'after']);
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(outline(editor), ['details>T', 'detailsContent>', 'before', 'after']);
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(outline(editor), ['details>T', 'detailsContent>before', 'after']);
      });

      test('moves a block over a closed toggle', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle([text('body')]), text('after')]});
        TestEditor.placeCursor(editor, 'before');
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(outline(editor), ['details>T', 'detailsContent>body', 'before', 'after']);
      });

      test('tab moves the block into the toggle above it and opens the toggle', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': [toggle([text('tc')]), text('moved'), text('after')]});
        final open = <int>{};
        editor.toggleVisibility = open.contains;
        editor.toggleDetails = open.add;
        TestEditor.placeCursor(editor, 'moved', 2);
        expect(TestEditor.keyDown(editor, 'Tab'), isTrue);
        expect(outline(editor), ['details>T', 'detailsContent>tc', 'detailsContent>moved', 'after']);
        expect(open, {0});
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'moved');
        expect(editor.state.selection.resolvedFrom.parentOffset, 2);
        expect(TestEditor.keyDown(editor, 'Tab', shift: true), isTrue);
        expect(outline(editor), ['details>T', 'detailsContent>tc', 'moved', 'after']);
      });

      test('tab keeps nesting list items after a toggle', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            toggle([text('tc')]),
            {
              'type': 'bulletList',
              'content': [
                {'type': 'listItem', 'content': [text('one')]},
                {'type': 'listItem', 'content': [text('two')]},
              ],
            },
          ],
        });
        TestEditor.placeCursor(editor, 'two');
        TestEditor.keyDown(editor, 'Tab');
        expect(editor.state.selection.resolvedFrom.node(editor.state.selection.resolvedFrom.depth - 3).type.name, 'listItem');
      });

      test('moves blocks into, within and out of a callout', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            text('before'),
            {'type': 'callout', 'content': [text('c1'), text('c2')]},
            text('after'),
          ],
        });
        TestEditor.placeCursor(editor, 'c2');
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(outline(editor), ['before', 'callout>c2', 'callout>c1', 'after']);
        expect(editor.chain().moveBlockUp().run(), isTrue);
        expect(outline(editor), ['before', 'c2', 'callout>c1', 'after']);
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(outline(editor), ['before', 'callout>c2', 'callout>c1', 'after']);
        TestEditor.placeCursor(editor, 'c1');
        expect(editor.chain().moveBlockDown().run(), isTrue);
        expect(outline(editor), ['before', 'callout>c2', 'c1', 'after']);
      });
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

  group('dropping a block on a list item', () {
    Map<String, Object?> item(String text) => {
          'type': 'listItem',
          'content': [TestEditor.paragraph(text)],
        };

    EditorCore create() => TestEditor.create(content: {
          'type': 'doc',
          'content': [
            TestEditor.paragraph('Owner'),
            {
              'type': 'bulletList',
              'content': [item('Design'), item('Engineering')],
            },
          ],
        });

    bool drop(EditorCore editor, int position) {
      final owner = editor.state.doc.child(0);
      return editor.handleDrop(DropEvent(position: position, slice: Slice(Fragment.from(owner), 0, 0), moved: true, sourceFrom: 0, sourceTo: owner.nodeSize));
    }

    test('puts the block between the items and splits the list like Notion', () {
      final editor = create();
      TestEditor.placeCursor(editor, 'Design');
      expect(drop(editor, editor.state.selection.head), isTrue);
      expect(editor.state.doc.toString(), 'doc(bulletList(listItem(paragraph("Design"))), paragraph("Owner"), bulletList(listItem(paragraph("Engineering"))), paragraph)');
    });

    test('puts the block after the list when dropped on the last item', () {
      final editor = create();
      TestEditor.placeCursor(editor, 'Engineering');
      expect(drop(editor, editor.state.selection.head), isTrue);
      expect(editor.state.doc.toString(), 'doc(bulletList(listItem(paragraph("Design")), listItem(paragraph("Engineering"))), paragraph("Owner"), paragraph)');
    });
  });

  group('several selected blocks', () {
    EditorCore select() {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', 'b', 'c', 'd']));
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 4, 7)).setMeta(EditorMeta.selectBlock, true));
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      return editor;
    }

    test('moves every selected block and keeps them selected', () {
      final editor = select();
      expect(TestEditor.keyDown(editor, 'ArrowDown', ctrl: true, shift: true), isTrue);
      expect(TestEditor.textOf(editor), ['a', 'd', 'b', 'c']);
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
      expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, '/'), 'b/');
      expect(TestEditor.keyDown(editor, 'ArrowUp', ctrl: true, shift: true), isTrue);
      expect(TestEditor.keyDown(editor, 'ArrowUp', ctrl: true, shift: true), isTrue);
      expect(TestEditor.textOf(editor), ['b', 'c', 'a', 'd']);
      expect(TestEditor.keyDown(editor, 'ArrowUp', ctrl: true, shift: true), isFalse);
    });

    for (final key in ['Backspace', 'Delete']) {
      test('removes the selected blocks whole on $key', () {
        final editor = select();
        expect(TestEditor.keyDown(editor, key), isTrue);
        expect(TestEditor.textOf(editor), ['a', 'd']);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'd');
      });
    }

    test('removes selected list items and a whole callout without leaving empty blocks', () {
      Map<String, Object?> text(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'bulletList',
            'content': [
              for (final value in ['a', 'b']) {'type': 'listItem', 'content': [text(value)]},
            ],
          },
          {'type': 'callout', 'content': [text('c1'), text('c2')]},
          text('d'),
        ],
      });
      final positions = <String, int>{};
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isTextblock) positions[node.textContent] = position;
        return true;
      });
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, positions['b']! + 1, positions['c1']! + 3)).setMeta(EditorMeta.selectBlock, true));
      expect(BlockSelection.selectedBlocks(editor.state), hasLength(2));
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(TestEditor.textOf(editor), ['a', 'd']);
      expect(editor.state.doc.child(0).childCount, 1);
    });

    test('keeps only the indented list items selected after tab', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'bulletList',
            'content': [
              for (final value in ['a', 'b', 'c'])
                {
                  'type': 'listItem',
                  'content': [
                    {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]},
                  ],
                },
            ],
          },
        ],
      });
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 8, 14)).setMeta(EditorMeta.selectBlock, true));
      expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, '/'), 'b/c');
      expect(TestEditor.keyDown(editor, 'Tab'), isTrue);
      expect(BlockSelection.selectedBlocks(editor.state).map((block) => block.node.textContent), ['b', 'c']);
    });

    test('duplicates every selected block and selects the copies', () {
      final editor = select();
      expect(TestEditor.keyDown(editor, 'd', ctrl: true), isTrue);
      expect(TestEditor.textOf(editor), ['a', 'b', 'c', 'b', 'c', 'd']);
      expect(editor.state.selection.from, greaterThan(9));
      expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, '/'), 'b/c');
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
    });

    test('moves every block a partial text selection touches', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['kz', 'ab', 'c']));
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 2, 6)));
      expect(TestEditor.keyDown(editor, 'ArrowDown', ctrl: true, shift: true), isTrue);
      expect(TestEditor.textOf(editor), ['c', 'kz', 'ab']);
      expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, '/'), 'z/a');
      expect(BlockSelection.spansBlocks(editor.state), isFalse);
    });

    test('duplicates every block a partial text selection touches and selects the copies', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['kz', 'ab', 'c']));
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 2, 6)));
      expect(TestEditor.keyDown(editor, 'd', ctrl: true), isTrue);
      expect(TestEditor.textOf(editor), ['kz', 'ab', 'kz', 'ab', 'c']);
      expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, '/'), 'kz/ab');
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
    });
  });
}
