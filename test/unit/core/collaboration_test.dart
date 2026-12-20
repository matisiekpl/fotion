import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/collaboration/options.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/extensions/collaboration.dart';
import 'package:fotion/src/extensions/ids.dart';

import 'helpers.dart';

void main() {
  final chart = FotionBlock(name: 'chart', attrs: const {'series': BlockAttribute([])});
  final cleanups = <void Function()>[];

  tearDown(() {
    for (final cleanup in cleanups.reversed) {
      cleanup();
    }
    cleanups.clear();
  });

  EditorCore peerEditor(LocalPeer peer, {List<FotionBlock> blocks = const [], String name = 'User', SyncedSignal? synced, Object? content}) {
    final editor = TestEditor.create(
      blocks: blocks,
      collaboration: CollaborationOptions(
        document: peer.document,
        awareness: peer.awareness,
        field: 'doc',
        user: CollaborationUser(name: name, color: '#2383e2', kind: 'WEB'),
        synced: synced,
      ),
      content: content,
    );
    cleanups.add(editor.destroy);
    return editor;
  }

  (LocalPeer, LocalPeer) connectedPeers() {
    final first = TestEditor.detachedDocument();
    final second = TestEditor.detachedDocument();
    cleanups.add(LocalSync.connectLocalPeers([first, second]));
    return (first, second);
  }

  group('collaboration', () {
    test('identifies the paragraph appended after a remote change that outgrew the document', () {
      final (first, second) = connectedPeers();
      final editor = peerEditor(second);
      final fragment = first.document.getXmlFragment('doc');
      for (final text in ['a block much longer than the empty document', 'another block written by a program']) {
        final block = YXmlElement('codeBlock')..setAttribute('id', text);
        first.document.transact((transaction) {
          block.insert(0, [YXmlText(text)]);
          fragment.insert(fragment.length, [block]);
        });
        final blocks = [for (var index = 0; index < editor.state.doc.childCount; index++) editor.state.doc.child(index)];
        expect(blocks.last.type.name, 'paragraph');
        expect([for (final block in blocks) if (block.textContent.isNotEmpty) block.attrs['id']], contains(text));
        final identifiers = [for (final block in blocks) block.attrs['id']];
        expect(identifiers, everyElement(isA<String>()));
        expect(identifiers.toSet(), hasLength(identifiers.length));
      }
    });

    test('tracks local changes across a remote change between them', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['one', 'two']));
      cleanups.add(editor.destroy);
      final end = editor.state.doc.content.size;
      final local = editor.state.transaction..insertText('!', end - 1);
      final remote = editor.state.apply(local).transaction
        ..insertText('remote ', 1)
        ..setMeta(ChangeOrigin.remoteMeta, true);
      expect(BlockIds.changedRanges([local, remote]), [(from: end + 6, to: end + 7)]);
      expect(BlockIds.changedRanges([remote]), isEmpty);
    });

    test('syncs concurrent edits in different blocks', () {
      final (first, second) = connectedPeers();
      final left = peerEditor(first);
      final right = peerEditor(second);
      left.setContent(TestEditor.paragraphs(['one', 'two']));
      TestEditor.placeCursor(left, 'one');
      left.chain().insertContent('!').run();
      TestEditor.placeCursor(right, 'two');
      right.chain().insertContent('?').run();
      expect(TestEditor.textOf(left), ['one!', 'two?']);
      expect(right.getJson(), left.getJson());
      expect(left.history, isA<YjsHistoryAdapter>());
    });

    test('merges offline edits after reconnecting', () {
      final first = TestEditor.detachedDocument();
      final second = TestEditor.detachedDocument();
      var disconnect = LocalSync.connectLocalPeers([first, second]);
      final left = peerEditor(first);
      final right = peerEditor(second);
      left.setContent(TestEditor.paragraphs(['base']));
      disconnect();
      TestEditor.placeCursor(left, 'base', 0);
      left.chain().insertContent('L-').run();
      TestEditor.placeCursor(right, 'base');
      right.chain().insertContent('-R').run();
      disconnect = LocalSync.connectLocalPeers([first, second]);
      cleanups.add(disconnect);
      expect(TestEditor.textOf(left).first, 'L-base-R');
      expect(TestEditor.textOf(right).first, 'L-base-R');
    });

    test('never deletes shared content that a client cannot render and blocks its local edits', () {
      final (first, second) = connectedPeers();
      final errors = <ContentErrorEvent>[];
      final modern = peerEditor(first, blocks: [chart]);
      final legacy = peerEditor(second);
      legacy.onContentError.listen(errors.add);
      modern.setContent({
        'type': 'doc',
        'content': [
          TestEditor.paragraph('before'),
          {
            'type': 'chart',
            'attrs': {
              'series': [1, 2],
            },
          },
          TestEditor.paragraph('after'),
        ],
      });
      expect(errors, isNotEmpty);
      expect(errors.first.collaboration, isTrue);
      expect(legacy.editable, isFalse);
      legacy.chain().insertContentAt(1, '!').run();
      final charts = NodeApi(modern).findNodes('chart');
      expect(charts, hasLength(1));
      expect(charts.first.node.attrs['series'], [1, 2]);
      expect(TestEditor.textOf(modern).first, 'before');
      final fragment = second.document.getXmlFragment('doc');
      expect(fragment.toArray().any((item) => item is YXmlElement && item.nodeName == 'chart'), isTrue);
    });

    test('shares caret positions through awareness', () async {
      final (first, second) = connectedPeers();
      final left = peerEditor(first, name: 'Anna');
      final right = peerEditor(second, name: 'Bob');
      left.setContent(TestEditor.paragraphs(['text']));
      left.focus();
      TestEditor.placeCursor(left, 'text');
      await TestEditor.tick();
      final states = second.awareness.getStates().values;
      expect(states.any((state) => (state['user'] as Map?)?['name'] == 'Anna' && state['cursor'] != null), isTrue);
      final carets = (right.history as YjsHistoryAdapter).collaboration.remoteCarets(right.state);
      expect(carets.single.label, 'Anna · WEB');
      expect(carets.single.head, left.state.selection.head);
    });

    test('renders caret labels with the device kind', () {
      expect(CaretLabel.text(const CollaborationUser(name: 'Anna', color: '#ff0000', kind: 'PHONE')), 'Anna · PHONE');
    });

    test('waits for the synced signal before assigning block ids', () async {
      final synced = SyncedSignal(false);
      final calls = <String>[];
      synced.listen(() => calls.add('synced'));
      final editor = peerEditor(TestEditor.detachedDocument(), synced: synced);
      editor.chain().insertContent('a').run();
      await TestEditor.tick();
      expect(calls, isEmpty);
      expect(editor.state.doc.firstChild!.attrs['id'], isNull);
      synced.update(true);
      await TestEditor.tick();
      expect(calls, ['synced']);
      expect(editor.state.doc.firstChild!.attrs['id'], isA<String>());
    });

    test('remounts on a new document without leaking the previous one', () {
      final first = TestEditor.detachedDocument();
      final editor = peerEditor(first);
      editor.setContent(TestEditor.paragraphs(['first doc']));
      editor.destroy();
      final second = TestEditor.detachedDocument();
      final next = peerEditor(second);
      expect(next.getText(), isNot(contains('first doc')));
      next.chain().insertContent('x').run();
      expect(first.document.getXmlFragment('doc').toString(), isNot(contains('x')));
      expect(first.document.getXmlFragment('doc').deepEventHandler.listeners, isEmpty);
      expect(first.document.onAfterTransaction.listeners, isEmpty);
    });

    test('keeps encoded documents stable for persistence', () {
      final first = TestEditor.detachedDocument();
      final editor = peerEditor(first);
      editor.setContent(TestEditor.paragraphs(['persist me']));
      final update = YUpdate.encodeStateAsUpdate(first.document);
      final restoredPeer = TestEditor.detachedDocument();
      YUpdate.applyUpdate(restoredPeer.document, update);
      final restored = peerEditor(restoredPeer);
      expect(TestEditor.textOf(restored), ['persist me']);
      expect(restored.getJson(), editor.getJson());
    });

    test('uses the shared document in collaboration mode and ignores the model', () {
      final (first, second) = connectedPeers();
      final left = peerEditor(first, name: 'A', content: TestEditor.paragraphs(['ignored']));
      final right = peerEditor(second, name: 'B');
      final updates = <Object>[];
      final origins = <ChangeOrigin>[];
      right.onUpdate.listen(updates.add);
      right.onTransaction.listen((event) => origins.add(event.origin));
      expect(left.getText(), isNot(contains('ignored')));
      left.chain().insertContent('shared').run();
      expect(right.getText(), contains('shared'));
      expect(updates, isNotEmpty);
      expect(origins.last, ChangeOrigin.remote);
    });
  });
}
