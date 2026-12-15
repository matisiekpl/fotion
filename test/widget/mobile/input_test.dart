import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/input.dart';

import '../support.dart';
import '../support_demo.dart';
import 'mobile_support.dart';

Future<EditorHarness> pumpPlain(WidgetTester tester, Map<String, Object?> value) => pumpEditor(tester, value: value, surface: phone);

Map<String, Object?> list(List<String> items) => {
  'type': 'doc',
  'content': [
    {
      'type': 'bulletList',
      'content': [
        for (final item in items)
          {
            'type': 'listItem',
            'content': [
              DemoContent.paragraph([if (item.isNotEmpty) DemoContent.text(item)]),
            ],
          },
      ],
    },
  ],
};

void main() {
  group('touch selection', () {
    mobileTest('double tap selects a word and shows only the context menu', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world', 'second line']));
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'brave');
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
      expect(harness.inside(find.byKey(FotionKeys.contextMenu)), isTrue);
    });

    mobileTest('dragging a handle across blocks turns on block selection', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world', 'second line']));
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      final handle = await tester.startGesture(tester.getCenter(find.byKey(FotionKeys.selectionHandleEnd)));
      await handle.moveTo(harness.offsetOf('second line', offset: 6) + const Offset(0, 12));
      await handle.up();
      await tester.pump();
      await tester.pump();
      expect(BlockSelection.spansBlocks(harness.editor.state), isTrue);
      expect(harness.view.rootClasses, contains(BlockSelection.contentClass));
    });

    mobileTest('the context menu hides while the page scrolls and returns after it stops', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs([for (var index = 0; index < 50; index++) 'line $index']));
      await harness.doubleTouch(harness.offsetOf('line 8', offset: 1));
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      final finger = await tester.startGesture(harness.offsetOf('line 14'), kind: PointerDeviceKind.touch);
      for (var step = 0; step < 5; step++) {
        await finger.moveBy(const Offset(0, -20));
        await tester.pump();
      }
      expect(find.byKey(FotionKeys.contextMenu), findsNothing);
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
    });

    mobileTest('copies, pastes and selects all from the context menu', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world']));
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      await harness.touchKey(FotionKeys.contextAction('copy'));
      expect(FotionTester.clipboard.text, 'brave');
      await harness.doubleTouch(harness.offsetOf('world', offset: 2));
      await harness.touchKey(FotionKeys.contextAction('paste'));
      await tester.pump();
      expect(harness.texts, ['hello brave brave']);
      await harness.doubleTouch(harness.offsetOf('hello', offset: 2));
      await harness.touchKey(FotionKeys.contextAction('selectAll'));
      final selection = harness.editor.state.selection;
      expect(selection.to - selection.from, harness.editor.state.doc.content.size);
    });

    mobileTest('a finger scroll does not change the selection', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs([for (var index = 0; index < 50; index++) 'line $index']));
      await harness.touchText('line 2', offset: 3);
      final before = harness.editor.state.selection;
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      await tester.dragFrom(harness.offsetOf('line 8'), const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 500));
      expect(scrollable.position.pixels, greaterThan(0));
      expect(harness.editor.state.selection.eq(before), isTrue);
    });
  });

  group('IME deltas', () {
    mobileTest('rebuilding the editor neither reattaches nor reshows the keyboard', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['one']));
      await harness.touchText('one', offset: 1);
      tester.testTextInput.log.clear();
      for (var index = 0; index < 3; index++) {
        tester.element(find.byType(FotionEditor)).markNeedsBuild();
        await tester.pump();
      }
      final methods = tester.testTextInput.log.map((call) => call.method);
      expect(methods, isNot(contains('TextInput.setClient')));
      expect(methods, isNot(contains('TextInput.show')));
    });

    mobileTest('scrolling the caret above an opening keyboard keeps focus in a drag dismissed scroll view', (tester) async {
      final harness = await pumpEditor(
        tester,
        value: FotionTester.paragraphs([for (var index = 0; index < 40; index++) 'line $index']),
        surface: phone,
        insetsRemoved: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      );
      await harness.touchText('line 24', offset: 2);
      tester.testTextInput.log.clear();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      await tester.pump();
      expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels, greaterThan(0));
      expect(harness.view.focusNode.hasPrimaryFocus, isTrue);
      final methods = tester.testTextInput.log.map((call) => call.method);
      expect(methods, isNot(contains('TextInput.hide')));
      expect(methods, isNot(contains('TextInput.clearClient')));
    });

    mobileTest('an opening keyboard reveals the lines below the caret in its block', (tester) async {
      const tail = 'tail paragraph that wraps over three lines';
      final harness = await pumpEditor(
        tester,
        value: FotionTester.paragraphs([for (var index = 0; index < 18; index++) 'line $index', tail]),
        surface: phone,
        insetsRemoved: true,
      );
      await harness.touchText(tail, offset: 1);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      await tester.pump();
      final block = harness.textBlockContaining(tail);
      final bottom = block.localToGlobal(Offset(0, block.size.height)).dy;
      expect(bottom, lessThanOrEqualTo(phone.height - harness.view.obscuredBottom));
    });

    mobileTest('composes Polish characters with marked text', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['za']));
      await harness.touchText('za', offset: 2);
      await harness.compose('z');
      expect(harness.editor.isComposing, isTrue);
      final prefix = EditorTextInput.sentinel.length;
      expect(harness.view.input.value.composing, TextRange(start: prefix + 2, end: prefix + 3));
      await harness.compose('żółć', commit: true);
      expect(harness.texts, ['zażółć']);
      expect(harness.editor.isComposing, isFalse);
    });

    mobileTest('applies autocorrect replacements', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['teh']));
      await harness.touchText('teh', offset: 3);
      final value = harness.view.input.value;
      final prefix = EditorTextInput.sentinel.length;
      await harness.sendDeltas([EditorHarness.delta(value.text, 'the', prefix, prefix + 3)]);
      expect(harness.texts, ['the']);
      expect(harness.editor.canUndo, isTrue);
    });

    mobileTest('backspace at the start of a block merges it with the previous one', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['one', 'two']));
      await harness.touchText('two', offset: 0);
      harness.placeCursor('two', 0);
      await tester.pump();
      expect(harness.view.input.value.selection.baseOffset, EditorTextInput.sentinel.length);
      await harness.deleteBackward();
      expect(harness.texts, ['onetwo']);
    });

    mobileTest('backspace in an empty block removes it', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['one', '']));
      await harness.touchText('one', offset: 3);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.Selection.atEnd(harness.editor.state.doc)));
      await tester.pump();
      expect(harness.view.input.value.text, EditorTextInput.sentinel);
      await harness.deleteBackward();
      expect(harness.texts, ['one']);
    });

    mobileTest('backspace in an empty list item exits the list', (tester) async {
      final listed = await pumpPlain(tester, list(['first', '']));
      await listed.touchText('first', offset: 5);
      listed.editor.dispatch(listed.editor.state.transaction.setSelection(pm.Selection.atEnd(listed.editor.state.doc)));
      await tester.pump();
      await listed.deleteBackward();
      expect(listed.types, ['bulletList', 'paragraph']);
    });

    mobileTest('the soft keyboard enter splits the block once from a newline delta followed by its action', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['abcd']));
      await harness.touchText('abcd', offset: 2);
      await harness.typeText('\n');
      expect(harness.texts, ['ab', 'cd']);
      await tester.testTextInput.receiveAction(TextInputAction.newline);
      await tester.pump();
      expect(harness.texts, ['ab', 'cd']);
    });

    for (final (typed, type) in [('- ', 'bulletList'), ('[] ', 'taskList'), ('## ', 'heading')]) {
      mobileTest('typing "$typed" from deltas creates $type', (tester) async {
        final harness = await pumpPlain(tester, FotionTester.paragraphs(['']));
        await harness.touch(tester.getCenter(find.byKey(FotionKeys.content)) - const Offset(0, 100));
        await harness.typeText('${typed}text');
        expect(harness.types.first, type);
        expect(harness.editor.state.doc.textContent, 'text');
      });
    }

    mobileTest('slash and mention menus open from typing and select by tap', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('/quo');
      await demo.settle();
      await demo.touchKey(FotionKeys.command('quote'));
      expect(demo.topLevelTypes, contains('blockquote'));
      await demo.typeText('@ada');
      await demo.settle(const Duration(milliseconds: 150));
      await demo.touchKey(FotionKeys.mentionItem('ada'));
      expect(demo.controller.nodes.findNodes('person'), hasLength(2));
    });
  });
}
