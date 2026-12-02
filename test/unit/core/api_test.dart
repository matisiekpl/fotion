import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/state/state.dart';

import 'helpers.dart';

void main() {
  final mention = FotionBlock(
    name: 'mention',
    kind: BlockKind.inline,
    attrs: const {'entryId': BlockAttribute(null, type: BlockAttributeType.string), 'status': BlockAttribute('pending')},
  );
  final recorder = FotionBlock(name: 'recorder', placement: BlockPlacement.pinnedEnd, locked: true);

  EditorCore make([Object? content]) => TestEditor.create(content: content ?? TestEditor.paragraphs(['a', 'b']), blocks: [mention, recorder]);

  String idOf(EditorCore editor, int index) => editor.state.doc.child(index).attrs['id'] as String;

  Map<String, Object?> mentions(List<Map<String, Object?>> attrs) => {
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [for (final attributes in attrs) {'type': 'mention', 'attrs': attributes}],
          },
        ],
      };

  group('node api', () {
    test('finds nodes by type, predicate and id', () {
      final editor = make(mentions([
        {'entryId': 'e1'},
        {'entryId': 'e2', 'status': 'confirmed'},
      ]));
      final api = NodeApi(editor);
      expect(api.findNodes('mention'), hasLength(2));
      expect(api.findNodes('mention', (node) => node.attrs['status'] == 'pending'), hasLength(1));
      expect(api.findNodeById('e2', 'entryId')?.node.attrs['status'], 'confirmed');
      expect(api.findNodeById(idOf(editor, 0))?.node.type.name, 'paragraph');
      expect(api.findNodeById(''), isNull);
      expect(api.findNodeById('missing'), isNull);
    });

    test('updates attributes by id, one or many in a single transaction', () {
      final editor = make(mentions([
        {'entryId': 'e1'},
        {'entryId': 'e2'},
      ]));
      final api = NodeApi(editor);
      expect(api.updateNodeAttrsById('e1', {'status': 'confirmed'}, const EditOptions(attribute: 'entryId')), isTrue);
      expect(api.findNodeById('e1', 'entryId')?.node.attrs['status'], 'confirmed');
      var transactions = 0;
      editor.onTransaction.listen((event) => transactions++);
      final count = api.updateNodesAttrs([
        (id: 'e1', attributes: {'status': 'x'}),
        (id: 'e2', attributes: {'status': 'y'}),
        (id: 'nope', attributes: {}),
      ], const EditOptions(attribute: 'entryId'));
      expect(count, 2);
      expect(transactions, 1);
      expect(api.findNodes('mention').map((found) => found.node.attrs['status']), ['x', 'y']);
    });

    test('inserts before and after anchors and at the end before pinned blocks', () {
      final editor = make(TestEditor.paragraphs(['a', 'b']));
      final api = NodeApi(editor);
      api.insertBefore(idOf(editor, 1), TestEditor.paragraph('before-b'));
      api.insertAfter(idOf(editor, 0), TestEditor.paragraph('after-a'));
      api.insertAtEnd(TestEditor.paragraph('end'));
      expect(TestEditor.textOf(editor), ['a', 'after-a', 'before-b', 'b', 'end', '']);
      expect(editor.state.doc.lastChild?.type.name, 'recorder');
    });

    test('replaces and deletes nodes by id', () {
      final editor = make(TestEditor.paragraphs(['a', 'b']));
      final api = NodeApi(editor);
      api.replaceNodeById(idOf(editor, 0), [
        {
          'type': 'heading',
          'attrs': {'level': 2},
          'content': [
            {'type': 'text', 'text': 'H'},
          ],
        },
        TestEditor.paragraph('P'),
      ]);
      expect(TestEditor.textOf(editor).sublist(0, 3), ['H', 'P', 'b']);
      api.deleteNodeById(idOf(editor, 1));
      expect(TestEditor.textOf(editor).sublist(0, 2), ['H', 'b']);
      expect(api.replaceNodeById('missing', {'type': 'paragraph'}), isFalse);
    });

    test('keeps history:false edits out of undo and allows undo of normal edits', () {
      final editor = make(TestEditor.paragraphs(['a']));
      final api = NodeApi(editor);
      api.insertAtEnd(TestEditor.paragraph('silent'), options: const EditOptions(history: false));
      expect(editor.can().undo().run(), isFalse);
      api.insertAtEnd(TestEditor.paragraph('loud'));
      editor.undo();
      expect(editor.getText(), contains('silent'));
      expect(editor.getText(), isNot(contains('loud')));
    });

    test('passes custom transaction meta', () {
      final editor = make();
      Object? seen;
      editor.onTransaction.listen((event) => seen = event.transaction.getMeta('source'));
      NodeApi(editor).updateNodeAttrsById(idOf(editor, 0), {}, const EditOptions(meta: {'source': 'scanner'}));
      expect(seen, 'scanner');
    });

    test('focuses text blocks and selects atoms', () {
      final editor = make({
        'type': 'doc',
        'content': [
          TestEditor.paragraph('a'),
          {'type': 'image', 'attrs': {'src': 'x.png'}},
        ],
      });
      final api = NodeApi(editor);
      api.focusNode(idOf(editor, 0));
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'a');
      api.focusNode(idOf(editor, 1));
      expect(editor.state.selection, isA<NodeSelection>());
    });

    test('reports local and remote origins', () {
      final pair = TestEditor.collaborativePair();
      pair.left.chain().insertContent('x').run();
      expect(ChangeOrigin.last(pair.left.state), ChangeOrigin.local);
      expect(ChangeOrigin.last(pair.right.state), ChangeOrigin.remote);
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });
  });
}
