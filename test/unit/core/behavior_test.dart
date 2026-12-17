import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/gap_cursor.dart';
import 'package:fotion/src/state/state.dart';

import 'helpers.dart';

void main() {
  final recorder = FotionBlock(name: 'recorder', placement: BlockPlacement.pinnedEnd, locked: true);
  final banner = FotionBlock(name: 'banner', placement: BlockPlacement.pinnedStart);
  final live = FotionBlock(name: 'live', attrs: const {'lineId': BlockAttribute(null, type: BlockAttributeType.string)}, locked: true);
  final dictation = FotionBlock(name: 'dictation', pinnedNeighbour: true);

  EditorCore make({Object? content, bool withTitle = false, List<String> lockedNodes = const []}) {
    return TestEditor.create(blocks: [recorder, banner, live, dictation], content: content, withTitle: withTitle, lockedNodes: lockedNodes);
  }

  Map<String, Object?> document(List<Map<String, Object?>> content) => {'type': 'doc', 'content': content};

  List<String> visiblePlaceholders(EditorCore editor) {
    return [
      for (final decoration in editor.decorations.decorations)
        if (decoration.hasClass('votion-placeholder-visible') && decoration.key == 'empty-document') editor.state.doc.nodeAt(decoration.from)!.type.name,
    ];
  }

  group('pinned blocks', () {
    test('inserts missing pinned blocks with an editable neighbour', () {
      final editor = make(content: TestEditor.paragraphs(['a']));
      expect(TestEditor.types(editor), ['banner', 'paragraph', 'recorder']);
    });

    test('keeps exactly one pinned block and moves it back into place', () {
      final editor = make(content: TestEditor.paragraphs(['a', 'b']));
      final api = NodeApi(editor);
      final found = api.findNodes('recorder').first;
      editor.dispatch(editor.state.transaction.insert(1, found.node.type.create()).setMeta(EditorMeta.allowLocked, true));
      expect(api.findNodes('recorder'), hasLength(1));
      expect(TestEditor.types(editor).last, 'recorder');
      expect(TestEditor.types(editor).first, 'banner');
    });

    test('puts an editable paragraph before the pinned end block', () {
      final editor = make(content: document([TestEditor.paragraph('a'), {'type': 'horizontalRule'}]));
      final types = TestEditor.types(editor);
      expect(types.sublist(types.length - 3), ['horizontalRule', 'paragraph', 'recorder']);
    });

    test('accepts a pinned neighbour block before the pinned end block', () {
      final editor = make(content: document([TestEditor.paragraph('a'), {'type': 'dictation'}]));
      var types = TestEditor.types(editor);
      expect(types.sublist(types.length - 3), ['paragraph', 'dictation', 'recorder']);
      editor.chain().insertContentAt(editor.state.doc.content.size - 1, {'type': 'dictation'}).run();
      types = TestEditor.types(editor);
      expect(types.sublist(types.length - 3), ['dictation', 'dictation', 'recorder']);
    });

    test('marks the paragraph placeholder visible when only pinned blocks surround it', () {
      final empty = make(content: TestEditor.paragraphs(['']));
      expect(TestEditor.types(empty), ['banner', 'paragraph', 'recorder']);
      expect(visiblePlaceholders(empty), ['paragraph']);
      expect(visiblePlaceholders(make(content: TestEditor.paragraphs(['a']))), isEmpty);
      expect(visiblePlaceholders(make(content: TestEditor.paragraphs(['', '']))), ['paragraph']);
      final titled = make(
        withTitle: true,
        content: document([
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [
              {'type': 'text', 'text': 'Title'},
            ],
          },
          {'type': 'paragraph'},
        ]),
      );
      expect(visiblePlaceholders(titled), ['paragraph']);
    });

    test('deletes everything around locked blocks on Backspace over a block selection', () {
      final editor = make(
        content: document([
          TestEditor.paragraph('a'),
          {'type': 'live', 'attrs': {'lineId': '1'}},
          TestEditor.paragraph('b'),
        ]),
      );
      editor.chain().selectAll().run();
      TestEditor.keyDown(editor, 'Backspace');
      expect(TestEditor.types(editor), ['banner', 'paragraph', 'live', 'paragraph', 'recorder']);
      expect(editor.state.doc.textContent, '');
    });

    test('moves a gap cursor next to a non-selectable block into the nearest text', () {
      final quiet = FotionBlock(name: 'quiet', placement: BlockPlacement.pinnedEnd, locked: true, selectable: false);
      final editor = TestEditor.create(blocks: [quiet], content: TestEditor.paragraphs(['a']));
      final end = editor.state.doc.content.size;
      editor.dispatch(editor.state.transaction.setSelection(GapCursor(editor.state.doc.resolve(end))));
      expect(editor.state.selection, isA<TextSelection>());
      expect(editor.state.selection.from, 2);
    });

    test('places pinned-start after the title in title mode', () {
      final editor = make(
        withTitle: true,
        content: document([
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [
              {'type': 'text', 'text': 'T'},
            ],
          },
        ]),
      );
      expect(TestEditor.types(editor).sublist(0, 3), ['heading', 'banner', 'paragraph']);
      expect(TestEditor.types(editor).last, 'recorder');
    });

    test('restores the pinned block after select-all delete', () {
      final editor = make(content: TestEditor.paragraphs(['a', 'b']));
      editor.chain().selectAll().run();
      editor.dispatch(editor.state.transaction.deleteSelection().setMeta(EditorMeta.allowLocked, true));
      expect(TestEditor.types(editor).last, 'recorder');
      expect(TestEditor.types(editor).first, 'banner');
    });

    test('keeps pinned block enforcement out of undo history', () {
      final editor = make(content: TestEditor.paragraphs(['a']));
      expect(editor.can().undo().run(), isFalse);
    });

    test('converges to a single pinned block across collaborating editors', () {
      final pair = TestEditor.collaborativePair(blocks: [recorder]);
      pair.left.chain().insertContent('x').run();
      pair.right.chain().insertContent('y').run();
      expect(NodeApi(pair.left).findNodes('recorder'), hasLength(1));
      expect(NodeApi(pair.right).findNodes('recorder'), hasLength(1));
      expect(pair.left.getJson(), pair.right.getJson());
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });
  });

  group('locked blocks', () {
    test('blocks user deletion of locked nodes', () {
      final editor = make(content: TestEditor.paragraphs(['a']));
      final api = NodeApi(editor);
      api.insertAtEnd({'type': 'live', 'attrs': {'lineId': 'l1'}}, options: const EditOptions(history: false));
      final found = api.findNodes('live').first;
      editor.dispatch(editor.state.transaction.delete(found.position, found.position + found.node.nodeSize));
      expect(api.findNodes('live'), hasLength(1));
    });

    test('blocks deleting a range that contains a locked node', () {
      final editor = make(content: TestEditor.paragraphs(['a']));
      final api = NodeApi(editor);
      api.insertAtEnd({'type': 'live', 'attrs': {'lineId': 'l1'}}, options: const EditOptions(history: false));
      editor.chain().selectAll().run();
      editor.chain().deleteSelection().run();
      expect(api.findNodes('live'), hasLength(1));
    });

    test('allows programmatic deletion through the node API', () {
      final editor = make(content: TestEditor.paragraphs(['a']));
      final api = NodeApi(editor);
      api.insertAtEnd({'type': 'live', 'attrs': {'lineId': 'l1'}}, options: const EditOptions(history: false));
      final found = api.findNodes('live').first;
      expect(api.deleteNodeById(found.node.attrs['id'] as String), isTrue);
      expect(api.findNodes('live'), isEmpty);
    });

    test('locks nodes listed in lockedNodes', () {
      final editor = make(content: TestEditor.paragraphs(['a', 'b']), lockedNodes: ['horizontalRule']);
      final api = NodeApi(editor);
      editor.chain().insertContentAt(0, {'type': 'horizontalRule'}).run();
      final rule = api.findNodes('horizontalRule').first;
      editor.dispatch(editor.state.transaction.delete(rule.position, rule.position + rule.node.nodeSize));
      expect(api.findNodes('horizontalRule'), hasLength(1));
    });

    test('keeps locked nodes intact when pasting over them', () {
      final editor = make(content: TestEditor.paragraphs(['a']));
      final api = NodeApi(editor);
      api.insertAtEnd({'type': 'live', 'attrs': {'lineId': 'l1'}}, options: const EditOptions(history: false));
      editor.chain().selectAll().run();
      final paragraph = editor.schema.nodes['paragraph']!.create(null, editor.schema.text('pasted'));
      editor.dispatch(editor.state.transaction.replaceSelection(Slice(Fragment.from(paragraph), 0, 0)));
      expect(api.findNodes('live'), hasLength(1));
    });

    test('lets remote transactions delete locked nodes', () {
      final editor = make(content: TestEditor.paragraphs(['a']));
      final api = NodeApi(editor);
      api.insertAtEnd({'type': 'live', 'attrs': {'lineId': 'l1'}}, options: const EditOptions(history: false));
      final found = api.findNodes('live').first;
      editor.dispatch(editor.state.transaction.delete(found.position, found.position + found.node.nodeSize).setMeta(ChangeOrigin.remoteMeta, true));
      expect(api.findNodes('live'), isEmpty);
    });

    test('lets remote collaborators delete locked nodes', () {
      final pair = TestEditor.collaborativePair(blocks: [live]);
      pair.left.setContent(
        document([
          {
            'type': 'live',
            'attrs': {'lineId': 'x'},
          },
          {'type': 'paragraph'},
        ]),
      );
      expect(NodeApi(pair.right).findNodes('live'), hasLength(1));
      final found = NodeApi(pair.left).findNodes('live').first;
      NodeApi(pair.left).deleteNodeById(found.node.attrs['id'] as String);
      expect(NodeApi(pair.right).findNodes('live'), isEmpty);
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });
  });

  group('backspace at the start of a container', () {
    Map<String, Object?> text(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    const heading = {'type': 'heading', 'attrs': {'level': 1}};
    Map<String, Object?> toggle(List<Map<String, Object?>> body) => {
          'type': 'details',
          'content': [
            {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'T'}]},
            {'type': 'detailsContent', 'content': body},
          ],
        };
    List<String> outline(EditorCore editor) {
      final result = <String>[];
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isTextblock) {
          result.add('${parent!.type.name == 'doc' ? '' : '${parent.type.name}>'}${node.type.name == 'heading' ? 'heading:' : ''}${node.textContent}');
        }
        return true;
      });
      return result;
    }

    String caret(EditorCore editor) => '${editor.state.selection.resolvedFrom.parent.textContent}@${editor.state.selection.resolvedFrom.parentOffset}';
    void firstHeading(EditorCore editor) {
      var position = -1;
      editor.state.doc.descendants((node, offset, parent, index) {
        if (position < 0 && node.type.name == 'heading') position = offset + 1;
        return position < 0;
      });
      editor.chain().setTextSelection(position).run();
    }

    Map<String, Object?> callout(List<Map<String, Object?>> body) => {'type': 'callout', 'content': body};

    test('appends a block to the last line of the callout above it on backspace', () {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), callout([text('cc'), text('c2')]), text('z'), text('after')]});
      TestEditor.placeCursor(editor, 'z', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['before', 'callout>cc', 'callout>c2z', 'after']);
      expect(caret(editor), 'c2z@2');
    });

    test('merges a block into the last line of the open toggle above it on backspace', () {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle([text('tc')]), text('moved'), text('after')]});
      editor.toggleVisibility = (position) => true;
      TestEditor.placeCursor(editor, 'moved', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['before', 'details>T', 'detailsContent>tcmoved', 'after']);
      expect(caret(editor), 'tcmoved@2');
    });

    test('appends a block to the title of the open empty toggle above it on backspace', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('before'),
          toggle([
            {'type': 'paragraph'},
          ]),
          text('moved'),
          text('after'),
        ],
      });
      editor.toggleVisibility = (position) => true;
      TestEditor.placeCursor(editor, 'moved', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['before', 'details>Tmoved', 'detailsContent>', 'after']);
      expect(caret(editor), 'Tmoved@1');
    });

    test('appends a block to the title of the closed toggle above it on backspace', () {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle([text('tc')]), text('moved'), text('after')]});
      editor.toggleVisibility = (position) => false;
      TestEditor.placeCursor(editor, 'moved', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['before', 'details>Tmoved', 'detailsContent>tc', 'after']);
      expect(caret(editor), 'Tmoved@1');
    });

    test('pulls the first line of the callout below on delete', () {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('after'), callout([text('cc'), text('c2')]), text('end')]});
      TestEditor.placeCursor(editor, 'after');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(outline(editor), ['aftercc', 'callout>c2', 'end']);
      expect(caret(editor), 'aftercc@5');
    });

    test('pulls the text of the quote below on delete', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('pre'),
          {'type': 'blockquote', 'content': [text('Q'), text('Q2')]},
          text('post'),
        ],
      });
      TestEditor.placeCursor(editor, 'pre');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(outline(editor), ['preQ', 'blockquote>Q2', 'post']);
      expect(caret(editor), 'preQ@3');
      TestEditor.placeCursor(editor, 'preQ');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(outline(editor), ['preQQ2', 'post']);
    });

    test('joins across a divider on backspace and keeps the divider', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [text('pp'), {'type': 'horizontalRule'}, text('dv'), text('after')],
      });
      TestEditor.placeCursor(editor, 'dv', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['ppdv', 'after']);
      expect(caret(editor), 'ppdv@2');
      expect(TestEditor.types(editor), ['paragraph', 'horizontalRule', 'paragraph']);
    });

    test('pulls the block after a divider on delete and keeps the divider', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('pp'),
          {'type': 'horizontalRule'},
          toggle([text('tc')]),
          text('after'),
        ],
      });
      TestEditor.placeCursor(editor, 'pp');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(outline(editor), ['ppT', 'tc', 'after']);
      expect(caret(editor), 'ppT@2');
      expect(TestEditor.types(editor), ['paragraph', 'horizontalRule', 'paragraph', 'paragraph']);
    });

    test('pulls the title of the toggle below and lifts its children on delete', () {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('pre'), toggle([text('tc'), text('t2')]), text('after')]});
      TestEditor.placeCursor(editor, 'pre');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(outline(editor), ['preT', 'tc', 't2', 'after']);
      expect(caret(editor), 'preT@3');
    });

    test('pulls the block after a container into its last line on delete', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('before'),
          callout([text('cc'), text('c2')]),
          text('k4'),
          toggle([text('tc')]),
          {
            'type': 'orderedList',
            'content': [
              {'type': 'listItem', 'content': [text('k6')]},
              {'type': 'listItem', 'content': [text('k7')]},
            ],
          },
          text('end'),
        ],
      });
      editor.toggleVisibility = (position) => true;
      TestEditor.placeCursor(editor, 'c2');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      TestEditor.placeCursor(editor, 'tc');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(outline(editor), ['before', 'callout>cc', 'callout>c2k4', 'details>T', 'detailsContent>tck6', 'listItem>k7', 'end']);
      expect(caret(editor), 'tck6@2');
    });

    test('removes an empty heading that is the only block of a toggle', () {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle([heading]), text('after')]});
      firstHeading(editor);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['before', 'details>T', 'detailsContent>', 'after']);
      expect(caret(editor), 'T@1');
    });

    test('moves the text of the first block of a toggle into its title', () {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': [text('before'), toggle([text('child'), text('next')]), text('after')]});
      TestEditor.placeCursor(editor, 'child', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['before', 'details>Tchild', 'detailsContent>next', 'after']);
      expect(caret(editor), 'Tchild@1');
    });

    test('joins the first block of a callout with the block above it', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('before'),
          {'type': 'callout', 'content': [text('c1'), text('c2')]},
          text('after'),
        ],
      });
      TestEditor.placeCursor(editor, 'c1', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['beforec1', 'callout>c2', 'after']);
      expect(caret(editor), 'beforec1@6');
      TestEditor.placeCursor(editor, 'c2', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['beforec1c2', 'after']);
      expect(caret(editor), 'beforec1c2@8');
    });

    test('removes an empty heading at the start of a callout', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('before'),
          {'type': 'callout', 'content': [heading, text('c2')]},
          text('after'),
        ],
      });
      firstHeading(editor);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(outline(editor), ['before', 'callout>c2', 'after']);
      expect(caret(editor), 'before@6');
    });
  });

  group('backspace in a nested list', () {
    Map<String, Object?> text(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    List<String> levels(EditorCore editor) {
      final result = <String>[];
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isTextblock) result.add('${editor.state.doc.resolve(position).depth}:${parent!.type.name}>${node.textContent}');
        return true;
      });
      return result;
    }

    for (final (list, item) in [('bulletList', 'listItem'), ('taskList', 'taskItem')]) {
      test('turns a nested $list item into text under its parent, then outdents it, then joins it', () {
        Map<String, Object?> entry(List<Object?> content) => {'type': item, if (item == 'taskItem') 'attrs': {'checked': false}, 'content': content};
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            text('pre'),
            {
              'type': list,
              'content': [
                entry([
                  text('a1'),
                  {'type': list, 'content': [entry([text('b1')])]},
                ]),
              ],
            },
            text('post'),
          ],
        });
        TestEditor.placeCursor(editor, 'b1', 0);
        expect(levels(editor), contains('4:$item>b1'));
        expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
        expect(levels(editor), ['0:doc>pre', '2:$item>a1', '2:$item>b1', '0:doc>post']);
        expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
        expect(levels(editor), ['0:doc>pre', '2:$item>a1', '0:doc>b1', '0:doc>post']);
        expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
        expect(levels(editor), ['0:doc>pre', '2:$item>a1b1', '0:doc>post']);
        expect(editor.state.selection.resolvedFrom.parentOffset, 2);
      });
    }

    test('keeps the children of a nested item after its text on each backspace', () {
      Map<String, Object?> bullets(List<Object?> content) => {
            'type': 'bulletList',
            'content': [
              {'type': 'listItem', 'content': content},
            ],
          };
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('pre'),
          bullets([
            text('a1'),
            bullets([
              text('b1'),
              bullets([text('c1')]),
            ]),
          ]),
          text('post'),
        ],
      });
      TestEditor.placeCursor(editor, 'b1', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(levels(editor), ['0:doc>pre', '2:listItem>a1', '2:listItem>b1', '4:listItem>c1', '0:doc>post']);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(levels(editor), ['0:doc>pre', '2:listItem>a1', '0:doc>b1', '2:listItem>c1', '0:doc>post']);
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'b1');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });
  });

  group('enter like notion', () {
    Map<String, Object?> text(String value) => value.isEmpty ? {'type': 'paragraph'} : {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    List<String> outline(EditorCore editor) {
      final result = <String>[];
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isTextblock) {
          result.add('${parent!.type.name == 'doc' ? '' : '${parent.type.name}>'}${node.type.name == 'heading' ? 'heading:' : ''}${node.textContent}');
        }
        return true;
      });
      return result;
    }

    test('turns the text after the caret in a heading into a paragraph', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {'type': 'heading', 'attrs': {'level': 2}, 'content': [{'type': 'text', 'text': 'abcd'}]},
        ],
      });
      TestEditor.placeCursor(editor, 'ab');
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(outline(editor), ['heading:ab', 'cd', '']);
      expect(editor.state.selection.resolvedFrom.parent.type.name, 'paragraph');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });

    test('moves the text after the caret in a quote below the quote', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {'type': 'blockquote', 'content': [text('Q1Q2')]},
          text('after'),
        ],
      });
      TestEditor.placeCursor(editor, 'Q1');
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(outline(editor), ['blockquote>Q1', 'Q2', 'after']);
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'Q2');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });

    test('starts a plain block below a quote on enter at its end', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {'type': 'blockquote', 'content': [text('quote')]},
        ],
      });
      TestEditor.placeCursor(editor, 'quote');
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      TestEditor.typeText(editor, 'X');
      expect(outline(editor), ['blockquote>quote', 'X', '']);
    });

    test('leaves a callout on enter in its empty last line', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {'type': 'callout', 'content': [text('cc'), text('')]},
          text('after'),
        ],
      });
      editor.chain().setTextSelection(6).run();
      expect(editor.state.selection.resolvedFrom.node(editor.state.selection.resolvedFrom.depth - 1).type.name, 'callout');
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(outline(editor), ['callout>cc', '', 'after']);
      expect(editor.state.selection.resolvedFrom.depth, 1);
    });

    test('keeps the caret in a toggle on enter in its empty last line', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'details',
            'content': [
              {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'T'}]},
              {'type': 'detailsContent', 'content': [text('tc'), text('')]},
            ],
          },
          text('after'),
        ],
      });
      editor.toggleVisibility = (position) => true;
      editor.chain().setTextSelection(10).run();
      expect(editor.state.selection.resolvedFrom.parent.content.size, 0);
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(outline(editor), ['details>T', 'detailsContent>tc', 'detailsContent>', 'detailsContent>', 'after']);
    });

    test('adds a text block above a quote on enter at its start', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('before'),
          {'type': 'blockquote', 'content': [text('quote')]},
        ],
      });
      TestEditor.placeCursor(editor, 'quote', 0);
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(outline(editor), ['before', '', 'blockquote>quote', '']);
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'quote');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });

    test('adds an empty toggle above a toggle on enter at the start of its title', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('before'),
          {
            'type': 'details',
            'content': [
              {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'Tg'}]},
              {'type': 'detailsContent', 'content': [text('ch')]},
            ],
          },
        ],
      });
      TestEditor.placeCursor(editor, 'Tg', 0);
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(outline(editor), ['before', 'details>', 'detailsContent>', 'details>Tg', 'detailsContent>ch', '']);
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'Tg');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });

    test('turns an empty quote into text on enter', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          text('before'),
          {'type': 'blockquote', 'content': [text('')]},
          text('after'),
        ],
      });
      editor.chain().setTextSelection(10).run();
      expect(editor.state.selection.resolvedFrom.node(editor.state.selection.resolvedFrom.depth - 1).type.name, 'blockquote');
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(outline(editor), ['before', '', 'after']);
    });
  });

  group('enter in a toggle title', () {
    List<String> outline(EditorCore editor) {
      final result = <String>[];
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isTextblock) result.add('${parent!.type.name}>${node.textContent}');
        return true;
      });
      return result;
    }

    String caret(EditorCore editor) => '${editor.state.selection.resolvedFrom.parent.type.name}:${editor.state.selection.resolvedFrom.parent.textContent}@${editor.state.selection.resolvedFrom.parentOffset}';

    for (final (open, key) in [(true, 'Enter'), (false, 'Enter'), (true, 'Backspace')]) {
      test('turns a toggle with an empty title into text and lifts its children (open $open, $key)', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            {
              'type': 'details',
              'content': [
                {'type': 'detailsSummary'},
                {
                  'type': 'detailsContent',
                  'content': [
                    {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'kid'}]},
                  ],
                },
              ],
            },
            {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'after'}]},
          ],
        });
        editor.toggleVisibility = (position) => open;
        editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 2)));
        expect(TestEditor.keyDown(editor, key), isTrue);
        expect(outline(editor), ['doc>', 'doc>kid', 'doc>after']);
        expect(caret(editor), 'paragraph:@0');
      });
    }

    for (final key in ['Enter', 'Backspace']) {
      test('turns an empty toggle into a single text block on $key', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            {
              'type': 'details',
              'content': [
                {'type': 'detailsSummary'},
                {
                  'type': 'detailsContent',
                  'content': [
                    {'type': 'paragraph'},
                  ],
                },
              ],
            },
            {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'after'}]},
          ],
        });
        editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 2)));
        expect(TestEditor.keyDown(editor, key), isTrue);
        expect(outline(editor), ['doc>', 'doc>after']);
      });
    }

    test('ignores backspace at the start of a code block with text', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          TestEditor.paragraph('pre'),
          {'type': 'codeBlock', 'content': [{'type': 'text', 'text': 'code'}]},
          TestEditor.paragraph('after'),
        ],
      });
      TestEditor.placeCursor(editor, 'code', 0);
      expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
      expect(TestEditor.textOf(editor), ['pre', 'code', 'after']);
      expect(editor.state.selection.resolvedFrom.parent.type.name, 'codeBlock');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });

    for (final (open, offset, expected, position) in [
      (false, 2, ['details>cl', 'detailsContent>kid', 'details>', 'detailsContent>', 'doc>after'], 'detailsSummary:@0'),
      (false, 1, ['details>c', 'detailsContent>kid', 'details>l', 'detailsContent>', 'doc>after'], 'detailsSummary:l@0'),
      (true, 2, ['details>cl', 'detailsContent>', 'detailsContent>kid', 'doc>after'], 'paragraph:@0'),
      (true, 1, ['details>c', 'detailsContent>l', 'detailsContent>kid', 'doc>after'], 'paragraph:l@0'),
    ]) {
      test('open $open, caret at $offset', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            {
              'type': 'details',
              'content': [
                {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'cl'}]},
                {
                  'type': 'detailsContent',
                  'content': [
                    {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'kid'}]},
                  ],
                },
              ],
            },
            {'type': 'paragraph', 'content': [{'type': 'text', 'text': 'after'}]},
          ],
        });
        editor.toggleVisibility = (position) => open;
        TestEditor.placeCursor(editor, 'cl', offset);
        expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
        expect(outline(editor), expected);
        expect(caret(editor), position);
      });
    }
  });

  group('shift tab on a list item', () {
    String shape(Node node) => node.isText ? node.text! : node.childCount == 0 ? node.type.name : '${node.type.name}(${[for (var index = 0; index < node.childCount; index++) shape(node.child(index))].join(',')})';
    Map<String, Object?> bullets(List<String> names) => {
          'type': 'bulletList',
          'content': [
            for (final name in names)
              {
                'type': 'listItem',
                'content': [
                  {'type': 'paragraph', 'content': [{'type': 'text', 'text': name}]},
                ],
              },
          ],
        };
    Map<String, Object?> toggleOf(Map<String, Object?> child) => {
          'type': 'details',
          'content': [
            {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'tg'}]},
            {'type': 'detailsContent', 'content': [child]},
          ],
        };
    String run(List<Map<String, Object?>> content, String marker) {
      final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
      TestEditor.placeCursor(editor, marker, 1);
      expect(TestEditor.keyDown(editor, 'Tab', shift: true), isTrue);
      expect(editor.state.selection.resolvedFrom.parent.textContent, marker);
      expect(editor.state.selection.resolvedFrom.parentOffset, 1);
      final doc = editor.state.doc;
      return [for (var index = 0; index < doc.childCount - 1; index++) shape(doc.child(index))].join(',');
    }

    test('does nothing on a top-level item', () {
      expect(run([bullets(['a', 'b'])], 'b'), 'bulletList(listItem(paragraph(a)),listItem(paragraph(b)))');
    });

    test('does nothing on an item in a callout', () {
      expect(
          run([
            {'type': 'callout', 'content': [bullets(['a'])]},
          ], 'a'),
          'callout(bulletList(listItem(paragraph(a))))');
    });

    test('moves an item out of a toggle and nests the items after it', () {
      expect(run([toggleOf(bullets(['b1', 'b2', 'b3']))], 'b2'),
          'details(detailsSummary(tg),detailsContent(bulletList(listItem(paragraph(b1))))),bulletList(listItem(paragraph(b2),bulletList(listItem(paragraph(b3)))))');
    });

    test('leaves an empty line in the toggle when its only list moves out', () {
      expect(run([toggleOf(bullets(['b1', 'b2']))], 'b1'),
          'details(detailsSummary(tg),detailsContent(paragraph)),bulletList(listItem(paragraph(b1),bulletList(listItem(paragraph(b2)))))');
    });
  });

  group('tab on the first item of a list after another list', () {
    Map<String, Object?> line(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    String shape(Node node) => node.isText ? node.text! : node.childCount == 0 ? node.type.name : '${node.type.name}(${[for (var index = 0; index < node.childCount; index++) shape(node.child(index))].join(',')})';
    Map<String, Object?> bullets(List<Map<String, Object?>> content) => {'type': 'bulletList', 'content': [{'type': 'listItem', 'content': content}]};
    Map<String, Object?> todos(List<String> names) => {
          'type': 'taskList',
          'content': [
            for (final name in names) {'type': 'taskItem', 'attrs': {'checked': false}, 'content': [line(name)]},
          ],
        };

    for (final (name, content, expected) in [
      ('nests a to-do under the last bullet', [bullets([line('a')]), todos(['tt'])], 'bulletList(listItem(paragraph(a),taskList(taskItem(paragraph(tt)))))'),
      ('keeps the items after it in place', [bullets([line('a')]), todos(['tt', 'u'])], 'bulletList(listItem(paragraph(a),taskList(taskItem(paragraph(tt))))),taskList(taskItem(paragraph(u)))'),
      ('joins an existing nested list of the same type', [bullets([line('a'), todos(['s'])]), todos(['tt'])], 'bulletList(listItem(paragraph(a),taskList(taskItem(paragraph(s)),taskItem(paragraph(tt)))))'),
      (
        'moves the item into an empty toggle above',
        [
          {
            'type': 'details',
            'content': [
              {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'tq'}]},
              {'type': 'detailsContent', 'content': [{'type': 'paragraph'}]},
            ],
          },
          todos(['tt']),
        ],
        'details(detailsSummary(tq),detailsContent(taskList(taskItem(paragraph(tt)))))',
      ),
      (
        'appends the item to the children of a toggle above',
        [
          {
            'type': 'details',
            'content': [
              {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'tq'}]},
              {'type': 'detailsContent', 'content': [line('kid')]},
            ],
          },
          todos(['tt']),
        ],
        'details(detailsSummary(tq),detailsContent(paragraph(kid),taskList(taskItem(paragraph(tt)))))',
      ),
    ]) {
      test(name, () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
        TestEditor.placeCursor(editor, 'tt', 1);
        expect(TestEditor.keyDown(editor, 'Tab'), isTrue);
        final doc = editor.state.doc;
        expect([for (var index = 0; index < doc.childCount - 1; index++) shape(doc.child(index))].join(','), expected);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'tt');
        expect(editor.state.selection.resolvedFrom.parentOffset, 1);
      });
    }
  });

  group('delete at the end of a toggle title', () {
    Map<String, Object?> line(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    String shape(Node node) => node.isText ? node.text! : node.childCount == 0 ? node.type.name : '${node.type.name}(${[for (var index = 0; index < node.childCount; index++) shape(node.child(index))].join(',')})';
    Map<String, Object?> toggle(List<Map<String, Object?>> children) => {
          'type': 'details',
          'content': [
            {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'ti'}]},
            {'type': 'detailsContent', 'content': children},
          ],
        };

    for (final (open, content, expected) in [
      (true, [toggle([line('k1'), line('k2')]), line('after')], 'details(detailsSummary(tik1),detailsContent(paragraph(k2))),paragraph(after)'),
      (true, [toggle([line('k1')]), line('after')], 'details(detailsSummary(tik1),detailsContent(paragraph)),paragraph(after)'),
      (false, [toggle([line('k1')]), line('after')], 'details(detailsSummary(tiafter),detailsContent(paragraph(k1))),paragraph'),
      (
        false,
        [
          toggle([line('k1')]),
          {'type': 'codeBlock', 'content': [{'type': 'text', 'text': 'code'}]},
        ],
        'details(detailsSummary(ticode),detailsContent(paragraph(k1))),paragraph'
      ),
    ]) {
      test('pulls the next line into the title (open $open, $expected)', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
        editor.toggleVisibility = (position) => open;
        TestEditor.placeCursor(editor, 'ti');
        expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
        expect(shape(editor.state.doc), 'doc($expected)');
        expect(editor.state.selection.resolvedFrom.parent.type.name, 'detailsSummary');
        expect(editor.state.selection.resolvedFrom.parentOffset, 2);
      });
    }
  });

  group('enter in a to-do', () {
    for (final (checked, offset, states, caret) in [
      (true, 0, [true, true], 'tdo'),
      (true, 1, [true, false], 'do'),
      (true, 3, [true, false], ''),
      (false, 0, [false, false], 'tdo'),
    ]) {
      test('splits a to-do checked $checked at offset $offset like notion', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            {
              'type': 'taskList',
              'content': [
                {
                  'type': 'taskItem',
                  'attrs': {'checked': checked},
                  'content': [TestEditor.paragraph('tdo')],
                },
              ],
            },
          ],
        });
        TestEditor.placeCursor(editor, 'tdo', offset);
        expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
        final items = <bool>[];
        editor.state.doc.descendants((node, position, parent, index) {
          if (node.type.name == 'taskItem') items.add(node.attrs['checked'] == true);
          return true;
        });
        expect(items, states);
        expect(editor.state.selection.resolvedFrom.parent.textContent, caret);
        expect(editor.state.selection.resolvedFrom.parentOffset, 0);
      });
    }
  });

  group('delete before and after a list', () {
    Map<String, Object?> line(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    Map<String, Object?> bullets(List<List<Map<String, Object?>>> items) => {
          'type': 'bulletList',
          'content': [
            for (final content in items) {'type': 'listItem', 'content': content},
          ],
        };
    Map<String, Object?> todos(List<List<Map<String, Object?>>> items) => {
          'type': 'taskList',
          'content': [
            for (final content in items) {'type': 'taskItem', 'attrs': {'checked': false}, 'content': content},
          ],
        };

    for (final (name, content, marker, expected) in [
      (
        'moves the children of the first item up into the list',
        [
          line('hh'),
          bullets([
            [
              line('aa'),
              bullets([
                [line('cc')],
              ]),
            ],
            [line('bb')],
          ]),
        ],
        'hh',
        'doc(paragraph("hhaa"), bulletList(listItem(paragraph("cc")), listItem(paragraph("bb"))), paragraph)',
      ),
      (
        'keeps children of another list type before the rest of the list',
        [
          line('hh'),
          bullets([
            [
              line('aa'),
              todos([
                [line('cc')],
              ]),
            ],
            [line('bb')],
          ]),
        ],
        'hh',
        'doc(paragraph("hhaa"), taskList(taskItem(paragraph("cc"))), bulletList(listItem(paragraph("bb"))), paragraph)',
      ),
      (
        'pulls the block after a list into its last item',
        [
          bullets([
            [line('aa')],
          ]),
          line('pp'),
        ],
        'aa',
        'doc(bulletList(listItem(paragraph("aapp"))), paragraph)',
      ),
      (
        'pulls the block after a list into its last nested item',
        [
          bullets([
            [
              line('aa'),
              bullets([
                [line('cc')],
              ]),
            ],
          ]),
          line('pp'),
        ],
        'cc',
        'doc(bulletList(listItem(paragraph("aa"), bulletList(listItem(paragraph("ccpp"))))), paragraph)',
      ),
      (
        'pulls the block after a callout into its last list item',
        [
          {
            'type': 'callout',
            'content': [
              bullets([
                [line('aa')],
              ]),
            ],
          },
          line('pp'),
        ],
        'aa',
        'doc(callout(bulletList(listItem(paragraph("aapp")))), paragraph)',
      ),
    ]) {
      test('$name on Delete', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
        TestEditor.placeCursor(editor, marker);
        expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
        expect(editor.state.doc.toString(), expected);
        expect(editor.state.selection.resolvedFrom.parentOffset, 2);
      });
    }
  });

  group('tab under the block above', () {
    Map<String, Object?> line(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    Map<String, Object?> bullets(List<Map<String, Object?>> content) => {
          'type': 'bulletList',
          'content': [
            {'type': 'listItem', 'content': content},
          ],
        };
    Map<String, Object?> details(List<Map<String, Object?>> children) => {
          'type': 'details',
          'content': [
            {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'ti'}]},
            {'type': 'detailsContent', 'content': children},
          ],
        };
    final titled = <String, Object?>{
      'type': 'details',
      'content': [
        {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'tb'}]},
        {'type': 'detailsContent', 'content': [line('kb')]},
      ],
    };

    for (final (name, content, shift, expected) in [
      ('under the last item of the list above', [bullets([line('ba')]), titled], false, 'doc(bulletList(listItem(paragraph("ba"), details(detailsSummary("tb"), detailsContent(paragraph("kb"))))), paragraph)'),
      ('into the toggle above', [details([line('ka')]), titled], false, 'doc(details(detailsSummary("ti"), detailsContent(paragraph("ka"), details(detailsSummary("tb"), detailsContent(paragraph("kb"))))), paragraph)'),
      ('out of a list item', [bullets([line('ba'), titled])], true, 'doc(bulletList(listItem(paragraph("ba"))), details(detailsSummary("tb"), detailsContent(paragraph("kb"))), paragraph)'),
      ('out of the toggle around it', [details([line('ka'), titled])], true, 'doc(details(detailsSummary("ti"), detailsContent(paragraph("ka"))), details(detailsSummary("tb"), detailsContent(paragraph("kb"))), paragraph)'),
    ]) {
      test('moves a toggle from its title $name', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
        editor.toggleVisibility = (position) => true;
        TestEditor.placeCursor(editor, 'tb', 1);
        expect(TestEditor.keyDown(editor, 'Tab', shift: shift), isTrue);
        expect(editor.state.doc.toString(), expected);
        final from = editor.state.selection.resolvedFrom;
        expect(from.parent.type.name, 'detailsSummary');
        expect(from.parent.textContent, 'tb');
        expect(from.parentOffset, 1);
      });
    }

    void select(EditorCore editor, String start, String end) {
      TestEditor.placeCursor(editor, start, 1);
      final from = editor.state.selection.from;
      TestEditor.placeCursor(editor, end, 1);
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, from, editor.state.selection.from)));
    }

    for (final (name, content, start, end, expected) in [
      ('nests a paragraph under the last item of the list above', [bullets([line('a1')]), line('pp'), line('qq')], 'pp', 'pp', 'doc(bulletList(listItem(paragraph("a1"), paragraph("pp"))), paragraph("qq"))'),
      ('nests every selected block under the last item of the list above', [bullets([line('a1')]), line('pp'), line('qq')], 'pp', 'qq', 'doc(bulletList(listItem(paragraph("a1"), paragraph("pp"), paragraph("qq"))), paragraph)'),
      (
        'moves every selected block into the toggle above',
        [
          details([line('kid')]),
          line('pp'),
          bullets([line('b1')]),
        ],
        'pp',
        'b1',
        'doc(details(detailsSummary("ti"), detailsContent(paragraph("kid"), paragraph("pp"), bulletList(listItem(paragraph("b1"))))), paragraph)'
      ),
      (
        'replaces the empty block of the toggle above',
        [
          details([
            {'type': 'paragraph'},
          ]),
          line('pp'),
          line('qq'),
        ],
        'pp',
        'qq',
        'doc(details(detailsSummary("ti"), detailsContent(paragraph("pp"), paragraph("qq"))), paragraph)'
      ),
    ]) {
      test(name, () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
        select(editor, start, end);
        expect(TestEditor.keyDown(editor, 'Tab'), isTrue);
        expect(editor.state.doc.toString(), expected);
        expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to, '/'), start == end ? '' : '${start.substring(1)}/${end.substring(0, 1)}');
      });
    }

    test('opens a closed toggle when blocks move into it', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          details([line('kid')]),
          line('pp'),
          line('qq'),
        ],
      });
      final opened = <int>[];
      editor.toggleVisibility = (position) => false;
      editor.toggleDetails = opened.add;
      select(editor, 'pp', 'qq');
      TestEditor.keyDown(editor, 'Tab');
      expect(opened, [0]);
    });

    test('outdents a paragraph nested under a list item with shift tab', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          bullets([line('a1')]),
          line('pp'),
          line('qq'),
        ],
      });
      TestEditor.placeCursor(editor, 'pp', 1);
      TestEditor.keyDown(editor, 'Tab');
      expect(TestEditor.keyDown(editor, 'Tab', shift: true), isTrue);
      expect(editor.state.doc.toString(), 'doc(bulletList(listItem(paragraph("a1"))), paragraph("pp"), paragraph("qq"))');
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'pp');
      expect(editor.state.selection.resolvedFrom.parentOffset, 1);
    });
  });

  group('empty block between blocks', () {
    test('removes an empty to-do on delete and keeps the next to-do checked', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          TestEditor.paragraph('pre'),
          {
            'type': 'taskList',
            'content': [
              {
                'type': 'taskItem',
                'attrs': {'checked': false},
                'content': [
                  {'type': 'paragraph'},
                ],
              },
              {
                'type': 'taskItem',
                'attrs': {'checked': true},
                'content': [TestEditor.paragraph('done')],
              },
            ],
          },
        ],
      });
      editor.chain().setTextSelection(8).run();
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(editor.state.doc.toString(), 'doc(paragraph("pre"), taskList(taskItem(paragraph("done"))), paragraph)');
      expect(editor.state.doc.child(1).firstChild!.attrs['checked'], isTrue);
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'done');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });

    Map<String, Object?> line(String value) => {'type': 'paragraph', 'content': [{'type': 'text', 'text': value}]};
    Map<String, Object?> numbered(List<String> names) => {
          'type': 'orderedList',
          'content': [
            for (final name in names) {'type': 'listItem', 'content': [line(name)]},
          ],
        };

    for (final (type, next, expected) in [
      ('blockquote', {'type': 'blockquote', 'content': [line('qq')]}, 'doc(paragraph("before"), blockquote(paragraph("qq")))'),
      ('callout', {'type': 'callout', 'content': [line('cc')]}, 'doc(paragraph("before"), callout(paragraph("cc")))'),
      (
        'details',
        {
          'type': 'details',
          'content': [
            {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'tt'}]},
            {'type': 'detailsContent', 'content': [line('kid')]},
          ],
        },
        'doc(paragraph("before"), details(detailsSummary("tt"), detailsContent(paragraph("kid"))))'
      ),
      (
        'taskList',
        {
          'type': 'taskList',
          'content': [
            {'type': 'taskItem', 'attrs': {'checked': true}, 'content': [line('td')]},
          ],
        },
        'doc(paragraph("before"), taskList(taskItem(paragraph("td"))))'
      ),
    ]) {
      test('removes the empty block on Delete and keeps the $type after it', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [line('before'), {'type': 'paragraph'}, next],
        });
        editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, 9)));
        expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
        expect(editor.state.doc.toString().replaceFirst(RegExp(r', paragraph\)$'), ')'), expected);
        expect(editor.state.selection.resolvedFrom.parentOffset, 0);
        expect(editor.state.selection.resolvedFrom.node(1).type.name, type);
      });
    }

    test('joins a numbered item typed between two numbered lists with both of them', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          numbered(['a']),
          line('b'),
          numbered(['c']),
        ],
      });
      TestEditor.placeCursor(editor, 'b', 0);
      TestEditor.typeWithRules(editor, '1. ');
      expect(editor.state.doc.toString(), 'doc(orderedList(listItem(paragraph("a")), listItem(paragraph("b")), listItem(paragraph("c"))), paragraph)');
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'b');
    });

    test('keeps a numbered list with its own start apart from the list before it', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          numbered(['a']),
          line('b'),
        ],
      });
      TestEditor.placeCursor(editor, 'b', 0);
      TestEditor.typeWithRules(editor, '5. ');
      expect(editor.state.doc.childCount, 3);
      expect(editor.state.doc.child(1).attrs['start'], 5);
    });

    for (final (key, caret, offset) in [('Backspace', 'b', 1), ('Delete', 'c', 0)]) {
      test('joins the numbered lists around the empty block on $key', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            numbered(['a', 'b']),
            {'type': 'paragraph'},
            numbered(['c']),
          ],
        });
        editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, editor.state.doc.child(0).nodeSize + 1)));
        expect(TestEditor.keyDown(editor, key), isTrue);
        expect(editor.state.doc.toString(), 'doc(orderedList(listItem(paragraph("a")), listItem(paragraph("b")), listItem(paragraph("c"))), paragraph)');
        expect(editor.state.selection.resolvedFrom.parent.textContent, caret);
        expect(editor.state.selection.resolvedFrom.parentOffset, offset);
      });
    }
  });

  group('enter on an empty last list item in a container', () {
    Map<String, dynamic> line(String value) => value.isEmpty ? {'type': 'paragraph'} : TestEditor.paragraph(value);
    Map<String, dynamic> list(String type, List<String> values) => {
          'type': type,
          'content': [
            for (final value in values)
              {
                'type': type == 'taskList' ? 'taskItem' : 'listItem',
                if (type == 'taskList') 'attrs': {'checked': true},
                'content': [line(value)],
              },
          ],
        };
    Map<String, dynamic> toggle(List<Map<String, dynamic>> content) => {
          'type': 'details',
          'content': [
            {
              'type': 'detailsSummary',
              'content': [
                {'type': 'text', 'text': 't'},
              ],
            },
            {'type': 'detailsContent', 'content': content},
          ],
        };

    for (final (name, content, expected, wrapper) in [
      (
        'the last bullet of a callout',
        [
          {
            'type': 'callout',
            'content': [list('bulletList', ['q1', ''])],
          },
          line('after'),
        ],
        'doc(callout(bulletList(listItem(paragraph("q1")))), bulletList(listItem(paragraph)), paragraph("after"))',
        'listItem',
      ),
      (
        'the only bullet of a callout',
        [
          {
            'type': 'callout',
            'content': [list('bulletList', [''])],
          },
          line('after'),
        ],
        'doc(callout(paragraph), bulletList(listItem(paragraph)), paragraph("after"))',
        'listItem',
      ),
      (
        'the last to-do of a toggle',
        [
          toggle([line('x'), list('taskList', ['q1', ''])]),
          list('taskList', ['next']),
        ],
        'doc(details(detailsSummary("t"), detailsContent(paragraph("x"), taskList(taskItem(paragraph("q1"))))), taskList(taskItem(paragraph), taskItem(paragraph("next"))), paragraph)',
        'taskItem',
      ),
      (
        'a bullet before the last block of a callout',
        [
          {
            'type': 'callout',
            'content': [list('bulletList', ['q1', '']), line('tail')],
          },
          line('after'),
        ],
        'doc(callout(bulletList(listItem(paragraph("q1"))), paragraph, paragraph("tail")), paragraph("after"))',
        'callout',
      ),
    ]) {
      test('handles $name like notion', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
        var empty = -1;
        editor.state.doc.descendants((node, position, parent, index) {
          if (empty < 0 && node.type.name == 'paragraph' && node.content.size == 0 && parent?.type.name.endsWith('Item') == true) empty = position + 1;
          return true;
        });
        editor.chain().setTextSelection(empty).run();
        expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
        expect(editor.state.doc.toString(), expected);
        final from = editor.state.selection.resolvedFrom;
        expect(from.node(from.depth - 1).type.name, wrapper);
        if (wrapper.endsWith('Item')) expect(from.node(from.depth - 1).attrs['checked'] ?? false, isFalse);
      });
    }
  });

  group('mod backspace at the start of a block', () {
    Map<String, dynamic> numbered(List<String> values) => {
          'type': 'orderedList',
          'content': [
            for (final value in values)
              {
                'type': 'listItem',
                'content': [TestEditor.paragraph(value)],
              },
          ],
        };

    for (final (name, content, at, expected, merged) in [
      ('a first item across a divider', [numbered(['na']), {'type': 'horizontalRule'}, numbered(['nb', 'nc'])], 'nb', 'doc(orderedList(listItem(paragraph("nanb"))), horizontalRule, orderedList(listItem(paragraph("nc"))), paragraph)', 'nanb'),
      ('a first item after a paragraph', [TestEditor.paragraph('pa'), numbered(['nb', 'nc'])], 'nb', 'doc(paragraph("panb"), orderedList(listItem(paragraph("nc"))), paragraph)', 'panb'),
      ('a second item', [TestEditor.paragraph('pa'), numbered(['nb', 'nc'])], 'nc', 'doc(paragraph("pa"), orderedList(listItem(paragraph("nbnc"))), paragraph)', 'nbnc'),
      (
        'a heading',
        [
          TestEditor.paragraph('pa'),
          {
            'type': 'heading',
            'attrs': {'level': 2},
            'content': [
              {'type': 'text', 'text': 'nb'},
            ],
          },
        ],
        'nb',
        'doc(paragraph("panb"), paragraph)',
        'panb',
      ),
    ]) {
      test('merges $name into the text block before it', () {
        final editor = TestEditor.create(content: {'type': 'doc', 'content': content});
        TestEditor.placeCursor(editor, at, 0);
        expect(TestEditor.keyDown(editor, 'Backspace', ctrl: true), isTrue);
        expect(editor.state.doc.toString(), expected);
        expect(editor.state.selection.resolvedFrom.parent.textContent, merged);
        expect(editor.state.selection.resolvedFrom.parentOffset, 2);
      });
    }
  });

  group('enter in a code block', () {
    for (final (text, expected) in [('kz\n  ab', 'kz\n  ab\n  z'), ('kz\n\tab', 'kz\n\tab\n\tz'), ('kz\nab', 'kz\nab\nz')]) {
      test('keeps the indentation of the line in ${text.replaceAll('\n', '|')}', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            {
              'type': 'codeBlock',
              'content': [
                {'type': 'text', 'text': text},
              ],
            },
          ],
        });
        editor.chain().setTextSelection(1 + text.length).run();
        expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
        editor.chain().insertContent('z').run();
        expect(editor.state.doc.firstChild!.textContent, expected);
      });
    }
  });

  group('delete at the end of a code block', () {
    test('pulls the text of the first list item below into the code block', () {
      Map<String, dynamic> item(List<Map<String, dynamic>> content) => {
            'type': 'listItem',
            'content': [
              {'type': 'paragraph', 'content': content},
            ],
          };
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'codeBlock',
            'content': [
              {'type': 'text', 'text': 'cc'},
            ],
          },
          {
            'type': 'bulletList',
            'content': [
              item([
                {
                  'type': 'text',
                  'text': 'h',
                  'marks': [
                    {'type': 'bold'},
                  ],
                },
                {'type': 'text', 'text': 'd'},
              ]),
              item([
                {'type': 'text', 'text': 'h2'},
              ]),
            ],
          },
        ],
      });
      editor.chain().setTextSelection(3).run();
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(editor.state.doc.toString(), 'doc(codeBlock("cchd"), bulletList(listItem(paragraph("h2"))), paragraph)');
      expect(editor.state.selection.resolvedFrom.parent.type.name, 'codeBlock');
      expect(editor.state.selection.resolvedFrom.parentOffset, 2);
    });
  });

  group('enter in an empty heading', () {
    test('splits a heading into a heading and text on enter in the middle', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 4},
            'content': [
              {'type': 'text', 'text': 'xcZYX'},
            ],
          },
        ],
      });
      editor.chain().setTextSelection(3).run();
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(editor.state.doc.toString(), 'doc(heading("xc"), paragraph("ZYX"), paragraph)');
      expect(editor.state.selection.resolvedFrom.parentOffset, 0);
    });

    for (final level in [1, 2, 3, 4]) {
      test('turns an empty heading $level into text', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            TestEditor.paragraph('pre'),
            {
              'type': 'heading',
              'attrs': {'level': level},
            },
            TestEditor.paragraph('post'),
          ],
        });
        editor.chain().setTextSelection(6).run();
        expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
        expect(editor.state.doc.toString(), 'doc(paragraph("pre"), paragraph, paragraph("post"))');
        expect(editor.state.selection.resolvedFrom.index(0), 1);
      });
    }
  });
}
