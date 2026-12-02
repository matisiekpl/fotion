import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/convert.dart';
import 'package:fotion/src/collaboration/digest.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/collaboration/sync.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

void main() {
  final cleanups = <void Function()>[];

  LocalPeer peer() {
    final created = LocalSync.createLocalPeer(startTimer: false);
    cleanups.add(created.awareness.destroy);
    return created;
  }

  PeerEditor editor(LocalPeer peer, {String name = 'User', void Function(Object error)? onContentError, bool legacy = false}) {
    final created = PeerEditor.create(
      peer,
      name: name,
      onContentError: onContentError,
      schema: legacy ? CollaborationSchema.legacy : CollaborationSchema.modern,
    );
    cleanups.add(created.destroy);
    return created;
  }

  tearDown(() {
    for (final cleanup in cleanups.reversed) {
      cleanup();
    }
    cleanups.clear();
  });

  final richDocument = CollaborationSchema.rich;

  group('sync', () {
    test('converges concurrent edits in different blocks', () {
      final first = peer();
      final second = peer();
      cleanups.add(LocalSync.connectLocalPeers([first, second]));
      final left = editor(first);
      final right = editor(second);
      left.setContent(CollaborationSchema.document([CollaborationSchema.paragraph('one'), CollaborationSchema.paragraph('two')]));
      expect(right.texts, ['one', 'two']);
      left.placeCursor('one');
      left.insertText('!');
      right.placeCursor('two');
      right.insertText('?');
      expect(left.texts, ['one!', 'two?']);
      expect(right.json, left.json);
    });

    test('merges offline edits after reconnecting', () {
      final first = peer();
      final second = peer();
      var disconnect = LocalSync.connectLocalPeers([first, second]);
      final left = editor(first);
      final right = editor(second);
      left.setContent(CollaborationSchema.document([CollaborationSchema.paragraph('base')]));
      disconnect();
      left.placeCursor('base', 0);
      left.insertText('L-');
      right.placeCursor('base');
      right.insertText('-R');
      expect(left.texts, ['L-base']);
      expect(right.texts, ['base-R']);
      disconnect = LocalSync.connectLocalPeers([first, second]);
      cleanups.add(disconnect);
      expect(left.texts, ['L-base-R']);
      expect(right.texts, ['L-base-R']);
      expect(right.json, left.json);
    });

    test('round-trips marks, attrs, object and array attrs, null attrs and block ids', () {
      final first = peer();
      final second = peer();
      cleanups.add(LocalSync.connectLocalPeers([first, second]));
      final left = editor(first);
      final right = editor(second);
      left.setContent(richDocument);
      expect(left.json, richDocument);
      expect(right.json, richDocument);
      final fragment = second.document.getXmlFragment('doc');
      final chart = fragment.get(2) as YXmlElement;
      expect(chart.nodeName, 'chart');
      expect(chart.getAttribute('series'), (richDocument['content'] as List)[2]['attrs']['series']);
      expect((fragment.get(4) as YXmlElement).getAttributes(), isEmpty);
      final text = (fragment.get(1) as YXmlElement).get(0) as YXmlText;
      final keys = [for (final delta in text.toDelta()) ...((delta['attributes'] as Map?)?.keys ?? const [])];
      expect(keys.where((key) => '$key'.startsWith('comment--')).length, 2);
      expect(keys, containsAll(['bold', 'link']));
      right.placeCursor('item');
      right.insertText('s');
      expect(left.state.doc.child(3).child(0).attrs['id'], 'b-05');
      expect(left.state.doc.child(3).child(0).child(0).attrs['id'], 'b-06');
      expect(left.texts[3], 'items');
    });

    test('marks remote transactions with the sync plugin meta', () {
      final first = peer();
      final second = peer();
      cleanups.add(LocalSync.connectLocalPeers([first, second]));
      final left = editor(first);
      final right = editor(second);
      left.setContent(CollaborationSchema.document([CollaborationSchema.paragraph('remote')]));
      final remote = right.view.dispatched.last;
      expect(SyncPlugin.isChangeOrigin(remote), isTrue);
      expect((remote.getMeta(SyncPlugin.key) as SyncMeta).isChangeOrigin, isTrue);
      expect(remote.getMeta('addToHistory'), isFalse);
      expect(SyncPlugin.key.getState(right.state)!.isChangeOrigin, isTrue);
      right.placeCursor('remote');
      right.insertText('!');
      expect(SyncPlugin.isChangeOrigin(right.view.dispatched.last), isFalse);
      expect(SyncPlugin.key.getState(right.state)!.isChangeOrigin, isFalse);
      expect(left.texts, ['remote!']);
    });

    test('never deletes shared content that a client cannot render and blocks its local edits', () {
      final first = peer();
      final second = peer();
      cleanups.add(LocalSync.connectLocalPeers([first, second]));
      final errors = <Object>[];
      final modern = editor(first);
      final legacy = editor(second, legacy: true, onContentError: errors.add);
      modern.setContent(
        CollaborationSchema.document([
          CollaborationSchema.paragraph('before'),
          {
            'type': 'chart',
            'attrs': {
              'series': [1, 2],
            },
          },
          CollaborationSchema.paragraph('after'),
        ]),
      );
      expect(errors, isNotEmpty);
      expect(legacy.view.editable, isFalse);
      expect(legacy.collaboration.editable, isFalse);
      expect(legacy.texts, ['before', 'after']);
      legacy.view.dispatch(legacy.state.transaction..insertText('!', 1));
      expect(legacy.texts, ['before', 'after']);
      expect(modern.texts, ['before', '', 'after']);
      expect(modern.state.doc.child(1).attrs['series'], [1, 2]);
      final fragment = second.document.getXmlFragment('doc');
      expect(fragment.toArray().whereType<YXmlElement>().map((element) => element.nodeName), ['paragraph', 'chart', 'paragraph']);
      expect(legacy.collaboration.undo(legacy.state, legacy.view.dispatch, legacy.view), isFalse);
      modern.placeCursor('before');
      modern.insertText('?');
      expect(legacy.texts, ['before?', 'after']);
      expect(errors, hasLength(1));
      modern.view.dispatch(modern.state.transaction..delete(9, 10));
      expect(modern.texts, ['before?', 'after']);
      expect(legacy.view.editable, isTrue);
      legacy.placeCursor('after');
      legacy.insertText('!');
      expect(modern.texts, ['before?', 'after!']);
    });

    test('restores a persisted document into the same JSON', () {
      final first = peer();
      final original = editor(first);
      original.setContent(richDocument);
      final update = YUpdate.encodeStateAsUpdate(first.document);
      final restoredPeer = peer();
      YUpdate.applyUpdate(restoredPeer.document, update);
      final restored = editor(restoredPeer);
      expect(restored.json, original.json);
      expect(restored.json, richDocument);
      expect(YConvert.fragmentToNode(restoredPeer.document.getXmlFragment('doc'), CollaborationSchema.modern).toJson(), richDocument);
    });

    test('remounts on a new document without leaking the previous one', () {
      final first = peer();
      final original = editor(first);
      original.setContent(CollaborationSchema.document([CollaborationSchema.paragraph('first doc')]));
      original.destroy();
      final fragment = first.document.getXmlFragment('doc');
      expect(fragment.deepEventHandler.listeners, isEmpty);
      expect(first.document.onBeforeAllTransactions.listeners, isEmpty);
      expect(first.document.onAfterAllTransactions.listeners, isEmpty);
      expect(first.document.onAfterTransaction.listeners, isEmpty);
      expect(first.awareness.onChange.listeners, isEmpty);
      final second = peer();
      final next = editor(second);
      expect(next.texts, ['']);
      next.insertText('x');
      expect(next.texts, ['x']);
      expect(fragment.toString(), isNot(contains('x')));
      expect(second.document.getXmlFragment('doc').toString(), contains('x'));
    });

    test('hashes overlapping marks like lib0', () {
      final digest = Sha256.digest(Uint8List.fromList(utf8.encode('abc')));
      expect(
        digest.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(YConvert.markName('comment--AbCd+/9='), 'comment');
      expect(YConvert.markName('bold'), 'bold');
    });
  });
}
