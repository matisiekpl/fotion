import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

class ManualClock {
  int now = 0;

  int read() => now;
}

void main() {
  group('Awareness', () {
    test('the initial empty state with clock 0 is not applied remotely, like y-protocols', () {
      final first = Awareness(Doc(clientID: 1), startTimer: false);
      final second = Awareness(Doc(clientID: 2), startTimer: false);
      second.applyAwarenessUpdate(first.encodeAwarenessUpdate([1]), 'socket');
      expect(second.getStates().containsKey(1), isFalse);
    });

    test('exchanges local states between peers', () {
      final first = Awareness(Doc(clientID: 1), startTimer: false);
      final second = Awareness(Doc(clientID: 2), startTimer: false);
      final changes = <AwarenessChange>[];
      second.onChange.add(changes.add);
      first.setLocalState({
        'user': {'name': 'Ada', 'color': '#ff0000'},
      });
      first.setLocalStateField('cursor', {'anchor': 1, 'head': 3});
      second.applyAwarenessUpdate(first.encodeAwarenessUpdate([1]), 'socket');
      expect(second.getStates()[1], {
        'user': {'name': 'Ada', 'color': '#ff0000'},
        'cursor': {'anchor': 1, 'head': 3},
      });
      expect(changes.single.added, [1]);
      expect(changes.single.origin, 'socket');
      first.setLocalStateField('cursor', {'anchor': 2, 'head': 2});
      second.applyAwarenessUpdate(first.encodeAwarenessUpdate([1]), 'socket');
      expect(changes.last.updated, [1]);
      second.applyAwarenessUpdate(first.encodeAwarenessUpdate([1]), 'socket');
      expect(changes.length, 2);
      first.applyAwarenessUpdate(second.encodeAwarenessUpdate([2]), 'socket');
      expect(first.getStates().keys.toSet(), {1});
      second.setLocalStateField('user', {'name': 'Grace'});
      first.applyAwarenessUpdate(second.encodeAwarenessUpdate([2]), 'socket');
      expect(first.getStates().keys.toSet(), {1, 2});
    });

    test('update event fires for unchanged state while change does not', () {
      final awareness = Awareness(Doc(clientID: 1), startTimer: false);
      final changes = <AwarenessChange>[];
      final updates = <AwarenessChange>[];
      awareness.onChange.add(changes.add);
      awareness.onUpdate.add(updates.add);
      awareness.setLocalState({'a': 1});
      awareness.setLocalState({'a': 1});
      expect(changes.length, 1);
      expect(updates.length, 2);
      expect(updates.last.updated, [1]);
    });

    test('removing local state propagates as removal', () {
      final first = Awareness(Doc(clientID: 1), startTimer: false);
      final second = Awareness(Doc(clientID: 2), startTimer: false);
      first.setLocalState({'user': 'Ada'});
      second.applyAwarenessUpdate(first.encodeAwarenessUpdate([1]), 'socket');
      expect(second.getStates().containsKey(1), isTrue);
      first.setLocalState(null);
      final changes = <AwarenessChange>[];
      second.onChange.add(changes.add);
      second.applyAwarenessUpdate(first.encodeAwarenessUpdate([1]), 'socket');
      expect(second.getStates().containsKey(1), isFalse);
      expect(changes.single.removed, [1]);
    });

    test('outdated remote states are removed and the local state is renewed', () {
      final clock = ManualClock();
      final first = Awareness(Doc(clientID: 1), startTimer: false, clock: clock.read, outdatedTimeout: 1000);
      final second = Awareness(Doc(clientID: 2), startTimer: false, clock: clock.read, outdatedTimeout: 1000);
      first.setLocalState({'user': 'Ada'});
      second.applyAwarenessUpdate(first.encodeAwarenessUpdate([1]), 'socket');
      final changes = <AwarenessChange>[];
      second.onChange.add(changes.add);
      clock.now = 600;
      second.checkOutdated();
      expect(second.meta[2]!.clock, 1);
      expect(second.getStates().containsKey(1), isTrue);
      clock.now = 1000;
      second.checkOutdated();
      expect(second.getStates().containsKey(1), isFalse);
      expect(changes.single.removed, [1]);
      expect(changes.single.origin, 'timeout');
    });

    test('removeAwarenessStates bumps the local clock', () {
      final awareness = Awareness(Doc(clientID: 5), startTimer: false);
      final before = awareness.meta[5]!.clock;
      awareness.removeAwarenessStates([5], 'test');
      expect(awareness.getLocalState(), isNull);
      expect(awareness.meta[5]!.clock, before + 1);
    });

    test('destroying the document destroys awareness', () {
      final document = Doc(clientID: 9);
      final awareness = Awareness(document, startTimer: false);
      document.destroy();
      expect(awareness.getLocalState(), isNull);
    });
  });
}
