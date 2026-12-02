import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/local_sync.dart';

import 'support.dart';

void main() {
  final cleanups = <void Function()>[];
  var now = 1000;

  tearDown(() {
    for (final cleanup in cleanups.reversed) {
      cleanup();
    }
    cleanups.clear();
    now = 1000;
  });

  (PeerEditor, PeerEditor) pair(List<String> paragraphs) {
    final first = LocalSync.createLocalPeer(startTimer: false);
    final second = LocalSync.createLocalPeer(startTimer: false);
    cleanups
      ..add(first.awareness.destroy)
      ..add(second.awareness.destroy)
      ..add(LocalSync.connectLocalPeers([first, second]));
    final left = PeerEditor.create(first, clock: () => now);
    final right = PeerEditor.create(second, clock: () => now);
    cleanups
      ..add(left.destroy)
      ..add(right.destroy);
    left.setContent(
      CollaborationSchema.document([for (final text in paragraphs) CollaborationSchema.paragraph(text)]),
      addToHistory: false,
    );
    now += 1000;
    return (left, right);
  }

  group('undo', () {
    test('undoes only local changes and cannot undo remote changes', () {
      final (left, right) = pair(['one', 'two']);
      expect(right.collaboration.canUndo(right.state), isFalse);
      expect(right.undo(), isFalse);
      left.placeCursor('one');
      left.insertText('A');
      now += 1000;
      right.placeCursor('two');
      right.insertText('B');
      now += 1000;
      expect(left.texts, ['oneA', 'twoB']);
      expect(left.undo(), isTrue);
      expect(left.texts, ['one', 'twoB']);
      expect(right.texts, ['one', 'twoB']);
      expect(right.undo(), isTrue);
      expect(right.texts, ['one', 'two']);
      expect(right.collaboration.canUndo(right.state), isFalse);
      expect(right.undo(), isFalse);
      expect(left.texts, ['one', 'two']);
      expect(left.redo(), isTrue);
      expect(right.texts, ['oneA', 'two']);
    });

    test('keeps an undone local edit undone after a remote edit in the same block', () {
      final (left, right) = pair(['hello']);
      left.placeCursor('hello');
      left.insertText('X');
      now += 1000;
      right.placeCursor('hello', 0);
      right.insertText('Y');
      expect(left.texts, ['YhelloX']);
      expect(left.undo(), isTrue);
      expect(left.texts, ['Yhello']);
      expect(right.texts, ['Yhello']);
      right.placeCursor('Yhello');
      right.insertText('Z');
      expect(left.texts, ['YhelloZ']);
      expect(right.texts, ['YhelloZ']);
    });

    test('groups changes within the capture timeout and splits on stopCapturing', () {
      final (left, right) = pair(['']);
      left.insertText('a');
      now += 100;
      left.insertText('b');
      now += 1000;
      left.insertText('c');
      now += 10;
      left.collaboration.stopCapturing(left.state);
      left.insertText('d');
      expect(right.texts, ['abcd']);
      left.undo();
      expect(left.texts, ['abc']);
      left.undo();
      expect(left.texts, ['ab']);
      left.undo();
      expect(left.texts, ['']);
      expect(right.texts, ['']);
    });

    test('restores the selection from before the undone change', () {
      final (left, _) = pair(['hello world']);
      left.placeCursor('hello');
      final before = left.state.selection.head;
      left.insertText(' there');
      expect(left.state.selection.head, before + 6);
      left.placeCursor('world');
      left.undo();
      expect(left.texts, ['hello world']);
      expect(left.state.selection.head, before);
      expect(left.collaboration.canRedo(left.state), isTrue);
    });

    test('skips transactions marked addToHistory false', () {
      final (left, right) = pair(['base']);
      left.placeCursor('base');
      left.view.dispatch(
        left.state.transaction
          ..insertText('!')
          ..setMeta('addToHistory', false),
      );
      expect(right.texts, ['base!']);
      expect(left.collaboration.canUndo(left.state), isFalse);
    });
  });
}
