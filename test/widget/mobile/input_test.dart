import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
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

    mobileTest('dragging a handle into the next block selects text across both blocks', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world', 'second line']));
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      final handle = await tester.startGesture(tester.getCenter(find.byKey(FotionKeys.selectionHandleEnd)));
      await handle.moveTo(harness.offsetOf('second line', offset: 3));
      await handle.up();
      await tester.pump();
      await tester.pump();
      final selection = harness.editor.state.selection;
      expect(selection, isA<pm.TextSelection>());
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to, ' '), 'brave world sec');
      expect(find.byKey(FotionKeys.selectionHandleStart), findsOneWidget);
      expect(find.byKey(FotionKeys.selectionHandleEnd), findsOneWidget);
      expect(harness.textBlockContaining('hello brave world').paintData.selectionStart, 6);
      expect(harness.textBlockContaining('second line').paintData.selectionStart, 0);
      expect(harness.textBlockContaining('second line').paintData.selectionEnd, 3);
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
    });

    mobileTest('dragging a handle from a paragraph into a list selects across both', (tester) async {
      final harness = await pumpPlain(tester, {
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'Scanned medicines:'},
            ],
          },
          {
            'type': 'bulletList',
            'content': [
              {
                'type': 'listItem',
                'content': [
                  {
                    'type': 'paragraph',
                    'content': [
                      {'type': 'text', 'text': 'Polsart 40 mg'},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      });
      await harness.doubleTouch(harness.offsetOf('Scanned medicines:', offset: 2));
      final handle = await tester.startGesture(tester.getCenter(find.byKey(FotionKeys.selectionHandleEnd)));
      await handle.moveTo(harness.offsetOf('Polsart 40 mg', offset: 7));
      await handle.up();
      await tester.pump();
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to, ' '), 'Scanned medicines: Polsart');
      expect(harness.textBlockContaining('Polsart 40 mg').paintData.selectionEnd, 7);
    });

    mobileTest('dragging the start handle into the block above selects text across both blocks', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world', 'second line']));
      await harness.doubleTouch(harness.offsetOf('second line', offset: 8));
      final handle = await tester.startGesture(tester.getCenter(find.byKey(FotionKeys.selectionHandleStart)));
      await handle.moveTo(harness.offsetOf('hello brave world', offset: 3));
      await handle.up();
      await tester.pump();
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to, ' '), 'lo brave world second line');
    });

    mobileTest('backspace from the keyboard deletes a selection across blocks and joins them', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world', 'middle', 'second line']));
      await harness.touchText('hello brave world', offset: 1);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, harness.positionOf('hello brave world', 6), harness.positionOf('second line', 7))));
      await tester.pump();
      await harness.deleteBackward();
      expect(harness.texts, ['hello line']);
    });

    mobileTest('backspace deletes a selection over custom lines above a locked pinned block', (tester) async {
      final line = FotionBlock(name: 'speakerLine', content: BlockContent.inline, widgetBuilder: (context, block) => const FotionBlockContent());
      final recorder = FotionBlock(name: 'recorder', placement: BlockPlacement.pinnedEnd, locked: true, selectable: false, widgetBuilder: (context, block) => const SizedBox(height: 80));
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: {
            'type': 'doc',
            'content': [
              ...FotionTester.paragraphs(['tes '])['content']! as List,
              for (final text in ['Raz, dwa, trzy.', 'straty rzadko'])
                {
                  'type': 'speakerLine',
                  'content': [
                    {'type': 'text', 'text': text},
                  ],
                },
              {'type': 'recorder'},
            ],
          },
          blocks: [line, recorder],
          services: FotionTester.services,
        ),
        surface: phone,
      );
      await harness.doubleTouch(harness.offsetOf('tes ', offset: 1));
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, harness.positionOf('tes ', 0), harness.positionOf('straty rzadko', 13))));
      await tester.pump();
      await harness.deleteBackward();
      expect(harness.editor.state.doc.textContent, isNot(contains('rzadk')));
      expect(harness.editor.state.doc.textContent, isNot(startsWith('tes')));
    });

    mobileTest('a composing backspace from the keyboard deletes a selection across blocks', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world', 'straty rzadko']));
      await harness.touchText('hello brave world', offset: 1);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, harness.positionOf('hello brave world', 6), harness.positionOf('straty rzadko', 13))));
      await tester.pump();
      final value = harness.view.input.value;
      final head = value.selection.baseOffset;
      await harness.sendDeltas([EditorHarness.delta(value.text, '', head - 1, head, selection: head - 1, composing: TextRange(start: head - 6, end: head - 1))]);
      expect(harness.texts, ['hello ']);
    });

    mobileTest('double tap on a trailing space selects the word before it', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['tes ']));
      final block = harness.textBlockContaining('tes ');
      final space = block.caretRect(3);
      final end = block.caretRect(4);
      await harness.doubleTouch(block.localToGlobal(Offset((space.left + end.left) / 2 + 1, space.center.dy)));
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'tes');
    });

    mobileTest('the end handle stands on the end of the selection highlight', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world']));
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      await tester.pump();
      final block = harness.textBlockContaining('hello brave world');
      final highlight = block.selectionRects(6, 11).last.shift(block.localToGlobal(Offset.zero));
      final handle = tester.getRect(find.byKey(FotionKeys.selectionHandleEnd));
      expect(handle.center.dx, closeTo(highlight.right, 0.5));
      final start = tester.getRect(find.byKey(FotionKeys.selectionHandleStart));
      expect(start.center.dx, closeTo(block.selectionRects(6, 11).first.shift(block.localToGlobal(Offset.zero)).left, 0.5));
    });

    mobileTest('dragging a handle down over lines wins against the page scroll', (tester) async {
      final harness = await pumpEditor(
        tester,
        value: FotionTester.paragraphs([for (var index = 0; index < 40; index++) 'line $index']),
        surface: phone,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      );
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      scroll.jumpTo(100);
      await tester.pump();
      await harness.touchText('line 8', offset: 1);
      await harness.doubleTouch(harness.offsetOf('line 8', offset: 1));
      final handle = await tester.startGesture(tester.getCenter(find.byKey(FotionKeys.selectionHandleEnd)), kind: PointerDeviceKind.touch);
      final target = harness.offsetOf('line 11', offset: 3);
      final from = tester.getCenter(find.byKey(FotionKeys.selectionHandleEnd));
      for (var step = 1; step <= 10; step++) {
        await handle.moveTo(Offset.lerp(from, target, step / 10)!);
        await tester.pump();
      }
      await handle.up();
      await tester.pump();
      expect(scroll.pixels, 100);
      expect(harness.view.focusNode.hasPrimaryFocus, isTrue);
      expect(harness.editor.state.selection.to, harness.positionOf('line 11', 3));
    });

    mobileTest('the end handle of a selection ending at a soft wrap stays on the wrapped line', (tester) async {
      const text = 'first words of a wrapped paragraph that continues below';
      final harness = await pumpPlain(tester, FotionTester.paragraphs([text]));
      final block = harness.textBlockContaining(text);
      final wrap = block.offsetAt(Offset(0, block.caretRect(0).bottom + 4));
      expect(wrap, greaterThan(0));
      await harness.doubleTouch(harness.offsetOf(text, offset: 1));
      final start = harness.positionOf(text, 0);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, start, start + wrap)));
      await tester.pump();
      await tester.pump();
      final handle = tester.getRect(find.byKey(FotionKeys.selectionHandleEnd));
      final firstLine = block.caretRect(0).shift(block.localToGlobal(Offset.zero));
      expect(handle.center.dy, lessThan(firstLine.bottom));
      expect(handle.center.dx, greaterThan(firstLine.left + 40));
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

    mobileTest('hides the context menu after copy and keeps the selection', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world']));
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      final selection = harness.editor.state.selection;
      await harness.touchKey(FotionKeys.contextAction('copy'));
      await tester.pump();
      expect(FotionTester.clipboard.text, 'brave');
      expect(find.byKey(FotionKeys.contextMenu), findsNothing);
      expect(harness.editor.state.selection.eq(selection), isTrue);
      await harness.doubleTouch(harness.offsetOf('world', offset: 2));
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
    });

    mobileTest('a tap on the selection opens the keyboard and keeps the selection', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello brave world']));
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      await harness.touchKey(FotionKeys.contextAction('copy'));
      final selection = harness.editor.state.selection;
      harness.view.focusNode.unfocus();
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.tapAt(harness.offsetOf('brave', offset: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(harness.view.focusNode.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(harness.editor.state.selection.eq(selection), isTrue);
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      await tester.tapAt(harness.offsetOf('world', offset: 3));
      await tester.pump(const Duration(milliseconds: 500));
      expect(harness.editor.state.selection.empty, isTrue);
    });

    mobileTest('long press in an empty block offers paste', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['hello', '']));
      FotionTester.clipboard = const FotionClipboardData(text: 'pasted');
      await tester.longPressAt(harness.offsetOf('hello') + const Offset(0, 40));
      await tester.pump();
      expect(harness.editor.state.selection.empty, isTrue);
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      expect(find.byKey(FotionKeys.contextAction('copy')), findsNothing);
      await harness.touchKey(FotionKeys.contextAction('paste'));
      await tester.pump();
      expect(harness.texts, ['hello', 'pasted']);
      expect(find.byKey(FotionKeys.contextMenu), findsNothing);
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

    mobileTest('pulling the page down past its top hides the keyboard like Notion while a scroll in the page keeps it', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs([for (var index = 0; index < 50; index++) 'line $index']));
      await harness.touchText('line 2', offset: 3);
      await tester.dragFrom(harness.offsetOf('line 8'), const Offset(0, -300));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.dragFrom(harness.offsetOf('line 12'), const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(harness.view.focusNode.hasPrimaryFocus, isTrue);
      await tester.dragFrom(harness.offsetOf('line 6'), const Offset(0, 600));
      await tester.pump(const Duration(milliseconds: 500));
      expect(harness.view.focusNode.hasPrimaryFocus, defaultTargetPlatform == TargetPlatform.iOS ? isFalse : isTrue);
    });
  });

  group('IME deltas', () {
    mobileTest('the space bar trackpad moves the caret within and across lines', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['abcdef', 'ghijkl']));
      await harness.touchText('abcdef', offset: 1);
      final start = harness.offsetOf('abcdef', offset: 1);
      const origin = Offset(100, 100);
      harness.view.input.updateFloatingCursor(RawFloatingCursorPoint(state: FloatingCursorDragState.Start, offset: origin));
      harness.view.input.updateFloatingCursor(RawFloatingCursorPoint(state: FloatingCursorDragState.Update, offset: origin + harness.offsetOf('abcdef', offset: 4) - start));
      await tester.pump();
      expect(harness.editor.state.selection.head, harness.positionOf('abcdef', 4));
      harness.view.input.updateFloatingCursor(RawFloatingCursorPoint(state: FloatingCursorDragState.Update, offset: origin + harness.offsetOf('ghijkl', offset: 2) - start));
      await tester.pump();
      expect(harness.editor.state.selection.head, harness.positionOf('ghijkl', 2));
      harness.view.input.updateFloatingCursor(RawFloatingCursorPoint(state: FloatingCursorDragState.End));
      await tester.pump();
      expect(harness.editor.state.selection.head, harness.positionOf('ghijkl', 2));
      await harness.typeText('x');
      expect(harness.texts, ['abcdef', 'ghxijkl']);
    });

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

    mobileTest('starts the keyboard text of a block on a new line so the first letter is capitalized', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['one', 'two']));
      await harness.touchText('two', offset: 0);
      harness.placeCursor('two', 0);
      await tester.pump();
      expect(harness.view.input.value.text, '\ntwo');
      expect(harness.view.input.configuration.textCapitalization, TextCapitalization.sentences);
    });

    mobileTest('lets the keyboard turn double hyphens into dashes and straight quotes into curly ones', (tester) async {
      final harness = await pumpPlain(tester, FotionTester.paragraphs(['one']));
      await harness.touchText('one', offset: 3);
      expect(harness.view.input.configuration.smartDashesType, SmartDashesType.enabled);
      expect(harness.view.input.configuration.smartQuotesType, SmartQuotesType.enabled);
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

    mobileTest('the mention menu opens from typing and selects by tap', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('@ada');
      await demo.settle(const Duration(milliseconds: 150));
      await demo.touchKey(FotionKeys.mentionItem('ada'));
      expect(demo.controller.nodes.findNodes('person'), hasLength(2));
    });
  });
}
