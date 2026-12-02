import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/convert.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/model/model.dart';

import 'support.dart';

void main() {
  List<(int, int)> textblocks(Node document) {
    final ranges = <(int, int)>[];
    document.descendants((node, position, parent, index) {
      if (node.isTextblock) ranges.add((position + 1, position + 1 + node.content.size));
      return true;
    });
    return ranges;
  }

  void randomEdit(PeerEditor editor, Random random) {
    final state = editor.state;
    final blocks = textblocks(state.doc);
    final (start, end) = blocks[random.nextInt(blocks.length)];
    final from = start + random.nextInt(end - start + 1);
    final to = from + random.nextInt(end - from + 1);
    final transaction = state.transaction;
    switch (random.nextInt(8)) {
      case 0:
      case 1:
        transaction.insertText(String.fromCharCode(97 + random.nextInt(26)) * (1 + random.nextInt(3)), from);
      case 2:
        transaction.delete(from, to);
      case 3:
        transaction.split(from);
      case 4:
        if (to > from) transaction.addMark(from, to, state.schema.mark('bold'));
      case 5:
        editor.undo();
        return;
      case 6:
        editor.redo();
        return;
      default:
        transaction.setNodeAttribute(start - 1, 'id', 'id-${random.nextInt(100)}');
    }
    editor.view.dispatch(transaction);
  }

  test('random offline edits, undo and redo converge after reconnecting', () {
    final random = Random(7);
    final first = LocalSync.createLocalPeer(startTimer: false);
    final second = LocalSync.createLocalPeer(startTimer: false);
    var disconnect = LocalSync.connectLocalPeers([first, second]);
    final left = PeerEditor.create(first);
    final right = PeerEditor.create(second);
    left.setContent(
      CollaborationSchema.document([
        CollaborationSchema.paragraph('alpha beta', 'a'),
        CollaborationSchema.paragraph('gamma', 'b'),
        (CollaborationSchema.rich['content'] as List)[3] as Map<String, Object?>,
      ]),
      addToHistory: false,
    );
    for (var round = 0; round < 40; round++) {
      disconnect();
      for (var step = 0; step < 1 + random.nextInt(4); step++) {
        randomEdit(left, random);
        randomEdit(right, random);
      }
      disconnect = LocalSync.connectLocalPeers([first, second]);
      expect(right.json, left.json, reason: 'round $round');
      expect(YConvert.fragmentToNode(first.document.getXmlFragment('doc'), CollaborationSchema.modern).toJson(), left.json);
      randomEdit(left, random);
      expect(right.json, left.json, reason: 'connected round $round');
    }
    disconnect();
    left.destroy();
    right.destroy();
    first.awareness.destroy();
    second.awareness.destroy();
  });
}
