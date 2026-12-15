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
}
