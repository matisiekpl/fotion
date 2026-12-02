import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/collaboration/options.dart';
import 'package:fotion/src/state/state.dart';

import 'support.dart';

void main() {
  final cleanups = <void Function()>[];

  tearDown(() {
    for (final cleanup in cleanups.reversed) {
      cleanup();
    }
    cleanups.clear();
  });

  Future<void> tick() => Future<void>.delayed(Duration.zero);

  (PeerEditor, PeerEditor) pair() {
    final first = LocalSync.createLocalPeer(startTimer: false);
    final second = LocalSync.createLocalPeer(startTimer: false);
    cleanups
      ..add(first.awareness.destroy)
      ..add(second.awareness.destroy)
      ..add(LocalSync.connectLocalPeers([first, second]));
    final left = PeerEditor.create(first, name: 'Anna');
    final right = PeerEditor.create(second, name: 'Bob');
    cleanups
      ..add(left.destroy)
      ..add(right.destroy);
    return (left, right);
  }

  group('carets', () {
    test('shares caret positions through awareness', () async {
      final (left, right) = pair();
      left.setContent(CollaborationSchema.document([CollaborationSchema.paragraph('text'), CollaborationSchema.paragraph('more')]));
      left.placeCursor('text');
      await tick();
      final states = right.peer.awareness.getStates().values;
      expect(states.any((state) => (state['user'] as Map?)?['name'] == 'Anna' && state['cursor'] != null), isTrue);
      final anna = states.firstWhere((state) => (state['user'] as Map?)?['name'] == 'Anna');
      expect((anna['lastSelection'] as Map)['doc'], containsPair('focused', true));
      expect(right.carets, hasLength(1));
      final caret = right.carets.single;
      expect(caret.clientID, left.peer.document.clientID);
      expect(caret.name, 'Anna');
      expect(caret.color, '#2383e2');
      expect(caret.label, 'Anna · WEB');
      expect(caret.head, left.state.selection.head);
      left.view.dispatch(left.state.transaction..setSelection(TextSelection.create(left.state.doc, 2, 9)));
      await tick();
      expect((right.carets.single.anchor, right.carets.single.head), (2, 9));
      expect((right.carets.single.from, right.carets.single.to), (2, 9));
      right.placeCursor('more', 0);
      right.insertText('>');
      expect(right.carets.single.head, 10);
      expect(left.carets.single.name, 'Bob');
      expect(left.collaboration.carets!.users.map((user) => user['name']), containsAll(['Anna', 'Bob']));
    });

    test('releases the cursor when the editor loses focus', () async {
      final (left, right) = pair();
      left.setContent(CollaborationSchema.document([CollaborationSchema.paragraph('text')]));
      await tick();
      expect(right.carets, hasLength(1));
      left.collaboration.carets!.setFocused(false);
      await tick();
      expect(right.carets, isEmpty);
      final anna = right.peer.awareness.getStates()[left.peer.document.clientID]!;
      expect(anna['cursor'], isNull);
      expect((anna['lastSelection'] as Map)['doc'], containsPair('focused', false));
      left.collaboration.carets!.setFocused(true);
      await tick();
      expect(right.carets, hasLength(1));
    });

    test('renders caret labels with the device kind', () {
      expect(CaretLabel.text(const CollaborationUser(name: 'Anna', color: '#ff0000', kind: 'PHONE')), 'Anna · PHONE');
      expect(CaretLabel.text({'name': 'Bob', 'color': '#ff0000'}), 'Bob');
      expect(CollaborationUser.anonymous.toJson(), {'name': 'Anonymous', 'color': '#2383e2'});
    });

    test('waits for the synced signal before announcing sync', () async {
      final synced = SyncedSignal(false);
      final calls = <String>[];
      synced.listen(() => calls.add('synced'));
      await tick();
      expect(calls, isEmpty);
      synced.update(true);
      await tick();
      expect(calls, ['synced']);
      final late = SyncedSignal();
      late.listen(() => calls.add('immediate'));
      await tick();
      expect(calls, ['synced', 'immediate']);
      synced.destroy();
      late.destroy();
    });
  });
}
