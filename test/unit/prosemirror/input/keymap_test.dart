import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/input/keymap.dart';
import 'package:fotion/src/input/platform.dart';
import 'package:fotion/src/state/state.dart';

import '../support/schema.dart';
import '../support/state.dart';

class Counter {
  int count = 0;

  bool call(EditorState state, void Function(Transaction transaction)? dispatch, EditorViewInterface? view) {
    count++;
    return true;
  }
}

void main() {
  final view = TestView(StateTesting.stateFor(doc(p('x'))));

  bool dispatchKey(Plugin map, String key, {bool shiftKey = false, bool altKey = false, bool ctrlKey = false, bool metaKey = false, String? baseKey}) {
    final event = EditorKeyEvent(key, shiftKey: shiftKey, altKey: altKey, ctrlKey: ctrlKey, metaKey: metaKey, baseKey: baseKey);
    return map.props.handleKeyDown!(view, event);
  }

  tearDown(() => KeyboardPlatformSettings.current = KeyboardPlatform.other);

  test('calls the correct handler', () {
    final first = Counter();
    final second = Counter();
    dispatchKey(Keymap.keymap({'KeyA': first.call, 'KeyB': second.call}), 'KeyA');
    expect(first.count, 1);
    expect(second.count, 0);
  });

  test('distinguishes between modifiers', () {
    final space = Counter();
    final controlSpace = Counter();
    final shiftControlSpace = Counter();
    final altSpace = Counter();
    final map = Keymap.keymap({
      'Space': space.call,
      'Control-Space': controlSpace.call,
      's-c-Space': shiftControlSpace.call,
      'alt-Space': altSpace.call,
    });
    dispatchKey(map, ' ', ctrlKey: true);
    dispatchKey(map, ' ', ctrlKey: true, shiftKey: true);
    expect(space.count, 0);
    expect(controlSpace.count, 1);
    expect(shiftControlSpace.count, 1);
    expect(altSpace.count, 0);
  });

  test('passes the state, dispatch, and view', () {
    var called = false;
    dispatchKey(
      Keymap.keymap({
        'X': (state, dispatch, commandView) {
          expect(identical(state, view.state), isTrue);
          expect(dispatch, view.dispatch);
          expect(identical(commandView, view), isTrue);
          called = true;
          return true;
        },
      }),
      'X',
    );
    expect(called, isTrue);
  });

  test('tries both shifted key and base with shift modifier', () {
    final percent = Counter();
    final shiftFive = Counter();
    dispatchKey(Keymap.keymap({'Ctrl-%': percent.call}), '%', shiftKey: true, ctrlKey: true, baseKey: '5');
    expect(percent.count, 1);
    dispatchKey(Keymap.keymap({'Ctrl-Shift-5': shiftFive.call}), '%', shiftKey: true, ctrlKey: true, baseKey: '5');
    expect(shiftFive.count, 1);
  });

  test('tries keyCode when modifier active', () {
    final count = Counter();
    dispatchKey(Keymap.keymap({'Shift-Alt-3': count.call}), '×', shiftKey: true, altKey: true, baseKey: '3');
    expect(count.count, 1);
  });

  test('tries keyCode for non-ASCII characters', () {
    final count = Counter();
    dispatchKey(Keymap.keymap({'Mod-s': count.call}), 'ы', ctrlKey: true, baseKey: 's');
    expect(count.count, 1);
  });

  test('skips the keyCode fallback for AltGr on Windows', () {
    final count = Counter();
    final map = Keymap.keymap({'Ctrl-Alt-q': count.call}, KeyboardPlatform.windows);
    expect(dispatchKey(map, '@', ctrlKey: true, altKey: true, baseKey: 'q'), isFalse);
    expect(count.count, 0);
  });

  test('returns false when the command does not apply', () {
    expect(dispatchKey(Keymap.keymap({'Enter': (state, dispatch, view) => false}), 'Enter'), isFalse);
    expect(dispatchKey(Keymap.keymap({'Enter': Counter().call}), 'Backspace'), isFalse);
  });

  test('normalizes legacy key names', () {
    final count = Counter();
    dispatchKey(Keymap.keymap({'ArrowLeft': count.call}), 'Left');
    expect(count.count, 1);
  });

  group('normalizeKeyName', () {
    test('orders modifiers', () {
      expect(Keymap.normalizeKeyName('Shift-Ctrl-a'), 'Shift-Ctrl-a');
      expect(Keymap.normalizeKeyName('Ctrl-Shift-Alt-Meta-a'), 'Shift-Meta-Ctrl-Alt-a');
      expect(Keymap.normalizeKeyName('cmd-m-x'), 'Meta-x');
    });

    test('resolves Mod per platform', () {
      expect(Keymap.normalizeKeyName('Mod-z', KeyboardPlatform.apple), 'Meta-z');
      expect(Keymap.normalizeKeyName('Mod-z', KeyboardPlatform.other), 'Ctrl-z');
      KeyboardPlatformSettings.current = KeyboardPlatform.apple;
      expect(Keymap.normalizeKeyName('Mod-z'), 'Meta-z');
    });

    test('keeps a trailing dash as the key', () {
      expect(Keymap.normalizeKeyName('Ctrl--'), 'Ctrl--');
      expect(Keymap.normalizeKeyName('-'), '-');
    });

    test('maps Space', () => expect(Keymap.normalizeKeyName('Shift-Space'), 'Shift- '));

    test('rejects unknown modifiers', () {
      expect(() => Keymap.normalizeKeyName('Hyper-a'), throwsArgumentError);
    });
  });

  test('uses the injected platform for Mod bindings', () {
    final count = Counter();
    final map = Keymap.keymap({'Mod-b': count.call}, KeyboardPlatform.apple);
    dispatchKey(map, 'b', ctrlKey: true);
    expect(count.count, 0);
    dispatchKey(map, 'b', metaKey: true);
    expect(count.count, 1);
  });
}
