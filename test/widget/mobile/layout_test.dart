import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/menus/block.dart';
import 'package:fotion/src/menus/mobile.dart';
import 'package:fotion/src/menus/suggestions.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart' as pm;

import '../support_demo.dart';

import '../support.dart';
import 'mobile_support.dart';

void main() {
  group('layout', () {
    mobileTest('uses the narrow gutter and never shows the block handle', (tester) async {
      final demo = await pumpPhone(tester);
      final content = tester.getTopLeft(find.byKey(FotionKeys.content));
      final title = demo.view.registry.frameAt(0)!.globalRect;
      expect(title.left - content.dx, 24);
      await demo.touchText('Owner', offset: 2);
      expect(find.byKey(FotionKeys.blockHandle), findsNothing);
    });

    mobileTest('keeps menus and popovers inside the screen', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touch(tester.getCenter(find.byType(DemoPersonChip).first));
      expect(demo.inside(find.byKey(const ValueKey('person-popover'))), isTrue);
    });

    mobileTest('keeps the mention menu above the keyboard when the host removes the keyboard inset', (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      final demo = await pumpPhone(tester, insetsRemoved: true);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('@ada');
      await demo.settle(const Duration(milliseconds: 150));
      final menu = tester.getRect(find.byType(MentionMenuView));
      expect(menu.bottom, lessThanOrEqualTo(phone.height - 300));
      expect(menu.top, greaterThanOrEqualTo(0));
    });

    mobileTest('docks the mention list full width above the keyboard in place of the toolbar and keeps the caret line above it like Notion', (tester) async {
      final demo = await pumpPhone(tester, viewInsets: const EdgeInsets.only(bottom: 300));
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('@');
      await demo.settle(const Duration(milliseconds: 150));
      final menu = tester.getRect(find.byType(MentionMenuView));
      expect(find.byKey(FotionKeys.mobileToolbar), findsNothing);
      expect(menu.width, phone.width - KeyboardToolbar.margin * 2);
      expect(menu.bottom, phone.height - 300 - KeyboardToolbar.margin);
      expect(demo.view.coordsAtPos(demo.editor.state.selection.head)!.bottom, lessThanOrEqualTo(menu.top));
      await demo.touchKey(FotionKeys.mentionItem('ada'));
      expect(find.byType(MentionMenuView), findsNothing);
      expect(find.byKey(FotionKeys.mobileToolbar), findsOneWidget);
      expect(demo.view.accessoryExtent.value, KeyboardToolbar.reservedHeight);
    });
  });

  group('block menu', () {
    mobileTest('opens from the toolbar and duplicates, moves, colors, turns into and deletes', (tester) async {
      final demo = await pumpPhone(tester);
      int count() => demo.texts.where((text) => text.startsWith('Can we move')).length;
      Future<void> open() async {
        await demo.touchText('Can we move', offset: 3);
        await demo.touchKey(FotionKeys.toolbarButton('blockActions'));
        await demo.touchKey(FotionKeys.toolbarButton('more'));
        await demo.settle();
        expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
        expect(tester.getRect(find.byKey(FotionKeys.blockMenu)).width, phone.width);
      }

      await open();
      await demo.touchKey(FotionKeys.blockAction('duplicate'));
      expect(count(), 2);
      await open();
      await demo.touchKey(FotionKeys.blockAction('delete'));
      expect(count(), 1);
      final index = demo.texts.indexWhere((text) => text.startsWith('Can we move'));
      await open();
      await demo.touchKey(FotionKeys.blockAction('moveUp'));
      expect(demo.texts.indexWhere((text) => text.startsWith('Can we move')), index - 1);
      await open();
      await demo.touchKey(FotionKeys.blockAction('color'));
      await demo.settle();
      expect(demo.inside(find.byKey(FotionKeys.blockSubmenu)), isTrue);
      await demo.touchKey(FotionKeys.colorOption('text', 'blue'));
      final colored = demo.controller.nodes.findNodes(null, (node) => node.isText && node.text!.startsWith('Can we move')).single.node;
      expect(colored.marks.single.attrs['color'], 'blue');
      await demo.touchText('Owner', offset: 2);
      await demo.touchKey(FotionKeys.toolbarButton('blockActions'));
      await demo.touchKey(FotionKeys.toolbarButton('more'));
      await demo.settle();
      await demo.touchKey(FotionKeys.blockAction('turnInto'));
      await demo.settle();
      await demo.touchKey(FotionKeys.command('quote'));
      expect(demo.controller.nodes.findNodes('blockquote', (node) => node.textContent.startsWith('Owner')), hasLength(1));
    });

    mobileTest('opens from a long press on media and atom blocks', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('---');
      await demo.settle();
      final rule = demo.controller.nodes.findNodes('horizontalRule').single.position;
      await tester.longPressAt(demo.view.registry.frameAt(rule)!.globalRect.center);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      await demo.touchKey(FotionKeys.blockAction('delete'));
      expect(demo.controller.nodes.findNodes('horizontalRule'), isEmpty);
    });

    mobileTest('a long press on text outside the caret block opens the block menu on iOS and selects the word on Android', (tester) async {
      final demo = await pumpPhone(tester);
      await tester.longPressAt(demo.offsetOf('Book a room', offset: 8));
      await demo.settle();
      final selection = demo.editor.state.selection;
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
        expect(find.byKey(FotionKeys.contextMenu), findsNothing);
        await demo.touchKey(FotionKeys.blockAction('delete'));
        expect(demo.controller.nodes.findNodes('taskItem', (node) => node.textContent == 'Book a room'), isEmpty);
        return;
      }
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
      expect(demo.editor.state.doc.textBetween(selection.from, selection.to), 'room');
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
    });

    mobileTest('a long press in the caret block moves the caret and offers select on iOS', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Book a room', offset: 2);
      await tester.longPressAt(demo.offsetOf('Book a room', offset: 8));
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      final selection = demo.editor.state.selection;
      if (defaultTargetPlatform != TargetPlatform.iOS) {
        expect(demo.editor.state.doc.textBetween(selection.from, selection.to), 'room');
        return;
      }
      expect(selection.empty, isTrue);
      expect(selection.head, demo.positionOf('Book a room', 8));
      await demo.touchKey(FotionKeys.contextAction('select'));
      final word = demo.editor.state.selection;
      expect(demo.editor.state.doc.textBetween(word.from, word.to), 'room');
    });

    mobileTest('long press and drag on the gutter reorders list items and keeps ids', (tester) async {
      final demo = await pumpPhone(tester);
      final design = demo.controller.nodes.findNodes('listItem', (node) => node.textContent == 'Design').single.node.attrs['id'];
      await demo.longPressDrag(demo.gutterOf('Design'), demo.offsetOf('Frontend', offset: 8) + const Offset(0, 14));
      final list = demo.controller.nodes.findNodes('bulletList').first.node;
      expect(list.child(0).textContent, startsWith('Engineering'));
      final moved = demo.controller.nodes.findNodes('listItem', (node) => node.textContent == 'Design');
      expect(moved, hasLength(1));
      expect(moved.single.node.attrs['id'], design);
    });

    mobileTest('long press and drag on the text of a block outside the caret moves it on iOS and selects on Android', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.longPressDrag(demo.offsetOf('Design', offset: 3), demo.offsetOf('Frontend', offset: 8) + const Offset(0, 14));
      final list = demo.controller.nodes.findNodes('bulletList').first.node;
      expect(list.child(0).textContent, startsWith(defaultTargetPlatform == TargetPlatform.iOS ? 'Engineering' : 'Design'));
      expect(demo.controller.nodes.findNodes('listItem', (node) => node.textContent == 'Design'), hasLength(1));
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
    });

    mobileTest('dropping a text block on the lower half of a list item puts it after the item and splits the list', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.longPressDrag(demo.gutterOf('Owner'), demo.offsetOf('Design', offset: 3) + const Offset(0, 6));
      final types = demo.topLevelTypes;
      final start = types.indexOf('taskList');
      expect(types.sublist(start, start + 4), ['taskList', 'bulletList', 'paragraph', 'bulletList']);
      expect(demo.controller.nodes.findNodes('bulletList').first.node.textContent, 'Design');
    });

    mobileTest('dropping a text block on the upper half of the first list item puts it before the list', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.longPressDrag(demo.gutterOf('Owner'), demo.offsetOf('Design', offset: 3) - const Offset(0, 6));
      final types = demo.topLevelTypes;
      final start = types.indexOf('taskList');
      expect(types.sublist(start, start + 3), ['taskList', 'paragraph', 'bulletList']);
      expect(demo.controller.nodes.findNodes('bulletList').first.node.textContent, startsWith('DesignEngineering'));
    });

    mobileTest('locked blocks cannot be moved or opened in the block menu', (tester) async {
      final demo = await pumpPhone(tester, lockedNodes: const ['taskList']);
      final before = demo.topLevelTypes;
      final list = demo.controller.nodes.findNodes('taskList').single.position;
      final rect = demo.view.registry.frameAt(list)!.globalRect;
      await demo.longPressDrag(Offset(rect.left + 4, rect.center.dy), demo.offsetOf('Weekly sync'));
      expect(demo.topLevelTypes, before);
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
      expect(BlockSelection.selectedBlocks(demo.editor.state).where((block) => block.node.type.name == 'taskList'), isEmpty);
    });
  });

  group('keyboard toolbar', () {
    mobileTest('appears on focus and disappears on blur', (tester) async {
      final demo = await pumpPhone(tester);
      expect(demo.toolbarVisible, isFalse);
      await demo.touchText('Owner', offset: 2);
      expect(demo.toolbarVisible, isTrue);
      demo.controller.blur();
      await demo.settle();
      expect(demo.toolbarVisible, isFalse);
    });

    mobileTest('selecting text shows the format buttons and back keeps the selection with the main buttons', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      expect(find.byKey(FotionKeys.toolbarButton('bold')), findsNothing);
      demo.editor.dispatch(demo.editor.state.transaction.setSelection(TextSelectionOf.word(demo, 'Owner')));
      await demo.settle();
      expect(find.byKey(FotionKeys.toolbarButton('bold')), findsOneWidget);
      expect(find.byKey(FotionKeys.toolbarPanel), findsNothing);
      expect(tester.testTextInput.isVisible, isTrue);
      await demo.touchKey(FotionKeys.toolbarButton('back'));
      expect(find.byKey(FotionKeys.toolbarButton('bold')), findsNothing);
      expect(find.byKey(FotionKeys.toolbarButton('format')), findsOneWidget);
      expect(demo.editor.state.selection.empty, isFalse);
      demo.placeCursor('Owner', 1);
      await demo.settle();
      demo.editor.dispatch(demo.editor.state.transaction.setSelection(TextSelectionOf.word(demo, 'Owner')));
      await demo.settle();
      expect(find.byKey(FotionKeys.toolbarButton('bold')), findsOneWidget);
    });

    mobileTest('applies marks, turn into, undo and redo as single steps', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      for (final mark in ['bold', 'italic', 'underline', 'strike', 'code']) {
        demo.editor.dispatch(demo.editor.state.transaction.setSelection(TextSelectionOf.word(demo, 'Owner')));
        await demo.settle();
        await demo.touchKey(FotionKeys.toolbarButton(mark));
        expect(MarkProbe.has(demo, 'Owner', mark), isTrue, reason: mark);
        await demo.touchKey(FotionKeys.toolbarButton('back'));
        await demo.touchKey(FotionKeys.toolbarButton('undo'));
        expect(MarkProbe.has(demo, 'Owner', mark), isFalse, reason: mark);
        await demo.touchKey(FotionKeys.toolbarButton('redo'));
        expect(MarkProbe.has(demo, 'Owner', mark), isTrue, reason: mark);
        await demo.touchKey(FotionKeys.toolbarButton('undo'));
      }
      await demo.touchKey(FotionKeys.toolbarButton('format'));
      await demo.touchKey(FotionKeys.command('heading2'));
      expect(demo.controller.nodes.findNodes('heading', (node) => node.textContent.startsWith('Owner')), hasLength(1));
      await demo.touchKey(FotionKeys.toolbarButton('back'));
      await demo.touchKey(FotionKeys.toolbarButton('undo'));
      expect(demo.controller.nodes.findNodes('heading', (node) => node.textContent.startsWith('Owner')), isEmpty);
    });

    mobileTest('inserts slash and at, and indents list items', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      expect(find.byKey(FotionKeys.toolbarPanel), findsOneWidget);
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      expect(find.byKey(FotionKeys.toolbarPanel), findsNothing);
      await demo.touchKey(FotionKeys.toolbarButton('mention'));
      await demo.settle(const Duration(milliseconds: 150));
      expect(find.byKey(FotionKeys.mentionList), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      await demo.touchText('Design', offset: 6);
      await demo.touchKey(FotionKeys.toolbarButton('blockActions'));
      await demo.touchKey(FotionKeys.toolbarButton('outdent'));
      expect(demo.controller.nodes.findNodes('bulletList').first.node.childCount, 1);
      await demo.touchKey(FotionKeys.toolbarButton('back'));
      await demo.touchKey(FotionKeys.toolbarButton('undo'));
      await demo.touchKey(FotionKeys.toolbarButton('blockActions'));
      await demo.touchText('Engineering', offset: 3);
      await demo.touchKey(FotionKeys.toolbarButton('indent'));
      expect(demo.controller.nodes.findNodes('bulletList').first.node.childCount, 1);
    });

    mobileTest('shows outdent, indent and move buttons first in a list item like Notion', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      expect(find.byKey(FotionKeys.toolbarButton('indent')), findsNothing);
      await demo.touchText('Engineering', offset: 3);
      final buttons = [for (final name in ['outdent', 'indent', 'moveUp', 'moveDown', 'slash']) tester.getCenter(find.byKey(FotionKeys.toolbarButton(name))).dx];
      expect(buttons, orderedEquals([...buttons]..sort()));
      bool? enabled(String name) => tester.widget<Semantics>(find.ancestor(of: find.byKey(FotionKeys.toolbarButton(name)), matching: find.byType(Semantics)).first).properties.enabled;
      expect(enabled('indent'), isTrue);
      await demo.touchText('Design', offset: 3);
      expect(enabled('indent'), isFalse);
      expect(enabled('outdent'), isFalse);
      await demo.touchText('Engineering', offset: 3);
      await demo.touchKey(FotionKeys.toolbarButton('outdent'));
      Node list() => demo.controller.nodes.findNodes('bulletList').first.node;
      expect(list().childCount, 2);
      await demo.touchText('Frontend', offset: 3);
      await demo.touchKey(FotionKeys.toolbarButton('outdent'));
      expect(list().childCount, 3);
      await demo.touchKey(FotionKeys.toolbarButton('moveUp'));
      expect(list().child(1).textContent, 'Frontend');
      await demo.touchKey(FotionKeys.toolbarButton('indent'));
      expect(list().childCount, 2);
    });

    mobileTest('sits above the keyboard and keeps the caret visible', (tester) async {
      final demo = await pumpPhone(tester, viewInsets: const EdgeInsets.only(bottom: 300));
      await demo.touchText('Owner', offset: 2);
      final toolbar = tester.getRect(find.byKey(FotionKeys.mobileToolbar));
      expect(toolbar.bottom, closeTo(phone.height - 300 - 8, 1));
      demo.controller.focus(demo.editor.state.doc.content.size - 1);
      await demo.settle();
      final caret = demo.view.coordsAtPos(demo.editor.state.selection.head)!;
      expect(caret.bottom, lessThanOrEqualTo(toolbar.top));
    });

    mobileTest('sits above the keyboard when the host removes the keyboard inset', (tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      final demo = await pumpPhone(tester, insetsRemoved: true);
      await demo.touchText('Owner', offset: 2);
      final toolbar = tester.getRect(find.byKey(FotionKeys.mobileToolbar));
      expect(toolbar.bottom, closeTo(phone.height - 300 - 8, 1));
      demo.controller.focus(demo.editor.state.doc.content.size - 1);
      await demo.settle();
      final caret = demo.view.coordsAtPos(demo.editor.state.selection.head)!;
      expect(caret.bottom, lessThanOrEqualTo(toolbar.top));
    });

    mobileTest('an animating keyboard neither rebuilds the document nor lags the caret reveal', (tester) async {
      var builds = 0;
      final counter = FotionBlock(
        name: 'counter',
        widgetBuilder: (context, block) {
          builds++;
          return const SizedBox(height: 10);
        },
      );
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: {
            'type': 'doc',
            'content': [
              {'type': 'counter'},
              ...FotionTester.paragraphs([for (var index = 0; index < 40; index++) 'line $index'])['content']! as List,
            ],
          },
          blocks: [counter],
          padding: EdgeInsets.zero,
          services: FotionTester.services,
        ),
        surface: phone,
        insetsRemoved: true,
      );
      await harness.touchText('line 22', offset: 2);
      await tester.pumpAndSettle();
      final before = builds;
      for (var step = 1; step <= 10; step++) {
        tester.view.viewInsets = FakeViewPadding(bottom: 30.0 * step);
        await tester.pump();
        final caret = harness.view.coordsAtPos(harness.editor.state.selection.head)!;
        expect(caret.bottom, lessThanOrEqualTo(phone.height - harness.view.obscuredBottom + 4), reason: 'step $step');
      }
      expect(builds, before);
    });

    mobileTest('the toolbar waits for the keyboard to start opening before it shows', (tester) async {
      final demo = await pumpPhone(tester, insetsRemoved: true);
      await demo.click(demo.offsetOf('Owner', offset: 2), kind: PointerDeviceKind.touch);
      await tester.pump(const Duration(milliseconds: 16));
      expect(demo.view.focusNode.hasPrimaryFocus, isTrue);
      expect(find.byKey(FotionKeys.mobileToolbar), findsNothing);
      tester.view.viewInsets = const FakeViewPadding(bottom: 40);
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).bottom, closeTo(phone.height - 40 - KeyboardToolbar.margin, 1));
    });

    mobileTest('schedules a frame on every vsync while the keyboard height changes', (tester) async {
      final demo = await pumpPhone(tester, insetsRemoved: true);
      await demo.touchText('Owner', offset: 2);
      await demo.settle();
      for (var step = 1; step <= 5; step++) {
        tester.view.viewInsets = FakeViewPadding(bottom: 60.0 * step);
        await tester.pump(const Duration(microseconds: 8333));
      }
      await tester.pump(const Duration(microseconds: 8333));
      expect(tester.binding.hasScheduledFrame, isTrue);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    mobileTest('the toolbar shows without a soft keyboard after a short wait', (tester) async {
      final demo = await pumpPhone(tester, insetsRemoved: true);
      await demo.click(demo.offsetOf('Owner', offset: 2), kind: PointerDeviceKind.touch);
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(FotionKeys.mobileToolbar), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(FotionKeys.mobileToolbar), findsOneWidget);
    });

    mobileTest('a keyboard closed by the system blurs the editor and hides the toolbar', (tester) async {
      final demo = await pumpPhone(tester, insetsRemoved: true);
      await demo.touchText('Owner', offset: 2);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(demo.toolbarVisible, isTrue);
      tester.view.viewInsets = FakeViewPadding.zero;
      await demo.settle();
      expect(demo.view.focusNode.hasPrimaryFocus, isFalse);
      expect(demo.toolbarVisible, isFalse);
    });

    mobileTest('follows the keyboard opening after focus and returns after refocus', (tester) async {
      final demo = await pumpPhone(tester, insetsRemoved: true);
      await demo.touchText('Owner', offset: 2);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).bottom, closeTo(phone.height - 300 - 8, 1));
      demo.view.focusNode.unfocus();
      tester.view.viewInsets = FakeViewPadding.zero;
      await demo.settle();
      expect(demo.toolbarVisible, isFalse);
      await demo.touchText('Owner', offset: 2);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).bottom, closeTo(phone.height - 300 - 8, 1));
    });
  });

  group('toolbar modes', () {
    mobileTest('the insert panel replaces the keyboard and closes back to it', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      tester.testTextInput.log.clear();
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      expect(tester.testTextInput.log.map((call) => call.method), contains('TextInput.hide'));
      expect(tester.testTextInput.isVisible, isFalse);
      expect(demo.view.focusNode.hasPrimaryFocus, isTrue);
      expect(find.byKey(FotionKeys.toolbarPanel), findsOneWidget);
      expect(find.byKey(FotionKeys.insertItem('heading1')), findsOneWidget);
      await demo.touchKey(FotionKeys.toolbarButton('closePanel'));
      expect(find.byKey(FotionKeys.toolbarPanel), findsNothing);
      expect(find.byKey(FotionKeys.toolbarButton('hideKeyboard')), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      await demo.touchText('Book a room', offset: 4);
      expect(find.byKey(FotionKeys.toolbarPanel), findsNothing);
      expect(find.byKey(FotionKeys.toolbarButton('hideKeyboard')), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(demo.view.keyboardSuppressed.value, isFalse);
    });

    mobileTest('the insert panel opens in place of the hiding keyboard without moving the toolbar', (tester) async {
      final demo = await pumpPhone(tester, insetsRemoved: true);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await demo.touchText('Owner', offset: 2);
      await tester.pumpAndSettle();
      final top = tester.getRect(find.byKey(FotionKeys.mobileToolbar)).top;
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      for (var step = 9; step >= 0; step--) {
        tester.view.viewInsets = FakeViewPadding(bottom: 30.0 * step);
        await tester.pump();
        expect(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).top, closeTo(top, 1), reason: 'inset ${30 * step}');
      }
    });

    mobileTest('closing the insert panel brings the keyboard back with the system insets', (tester) async {
      final demo = await pumpPhone(tester, insetsRemoved: true);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await demo.touchText('Owner', offset: 2);
      await tester.pumpAndSettle();
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      for (var step = 9; step >= 0; step--) {
        tester.view.viewInsets = FakeViewPadding(bottom: 30.0 * step);
        await tester.pump();
      }
      await demo.touchKey(FotionKeys.toolbarButton('closePanel'));
      for (var step = 1; step <= 10; step++) {
        tester.view.viewInsets = FakeViewPadding(bottom: 30.0 * step);
        await tester.pump();
        expect(demo.view.focusNode.hasPrimaryFocus, isTrue, reason: 'inset ${30 * step}');
      }
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.byKey(FotionKeys.toolbarButton('hideKeyboard')), findsOneWidget);
      expect(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).bottom, closeTo(phone.height - 300 - KeyboardToolbar.margin, 1));
    });

    mobileTest('scrolling the insert panel or the toolbar keeps the keyboard of a page that hides it on drag', (tester) async {
      final demo = await pumpPhone(tester, keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag);
      await demo.touchText('Owner', offset: 2);
      await tester.drag(find.byKey(FotionKeys.toolbarButton('undo')), const Offset(-40, 0), kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(demo.view.focusNode.hasPrimaryFocus, isTrue);
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      await tester.drag(find.byKey(FotionKeys.insertItem('heading1')), const Offset(0, -60), kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(demo.view.focusNode.hasPrimaryFocus, isTrue);
      expect(find.byKey(FotionKeys.toolbarPanel), findsOneWidget);
    });

    mobileTest('the insert panel adds a block after a non-empty line and converts an empty one', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      final before = demo.texts;
      final owner = before.indexWhere((text) => text.startsWith('Owner'));
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      await demo.touchPanelItem(FotionKeys.insertItem('quote'));
      expect(demo.texts, [...before.sublist(0, owner + 1), '', ...before.sublist(owner + 1)]);
      expect(demo.types[owner + 1], 'blockquote');
      expect(demo.editor.isActive('blockquote'), isTrue);
      expect(find.byKey(FotionKeys.toolbarPanel), findsNothing);
      expect(tester.testTextInput.isVisible, isTrue);
      demo.controller.focus(demo.editor.state.doc.content.size - 1);
      await demo.settle();
      final types = demo.topLevelTypes;
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      await demo.touchPanelItem(FotionKeys.insertItem('bulletList'));
      expect(demo.topLevelTypes, [...types.sublist(0, types.length - 1), 'bulletList', 'paragraph']);
      expect(demo.editor.isActive('bulletList'), isTrue);
    });

    mobileTest('the space kept free for the caret matches the open insert panel after the keyboard height changes', (tester) async {
      KeyboardToolbarState.keyboardHeight = 150;
      final demo = await pumpPhone(tester, viewInsets: const EdgeInsets.only(bottom: 150));
      await demo.touchText('Owner', offset: 2);
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      await demo.settle();
      final panel = tester.getRect(find.byKey(FotionKeys.toolbarPanel));
      expect(demo.view.accessoryExtent.value, KeyboardToolbar.reservedHeight + panel.height);
      KeyboardToolbarState.keyboardHeight = 300;
    });

    mobileTest('the touch menu of a selection lists cut, copy and paste in the iOS order', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.doubleTouch(demo.offsetOf('Book a room', offset: 2));
      final positions = [for (final name in ['cut', 'copy', 'paste']) tester.getCenter(find.byKey(FotionKeys.contextAction(name))).dx];
      expect(positions, orderedEquals([...positions]..sort()));
    });

    mobileTest('coloring a to-do from the block menu selects only inside its text', (tester) async {
      final demo = await pumpPhone(tester);
      await tester.longPressAt(demo.gutterOf('Book a room'));
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      await demo.touchKey(FotionKeys.blockAction('color'));
      await demo.settle();
      final menu = tester.state<BlockMenuState>(find.byType(BlockMenu));
      final range = menu.textOf(menu.current!);
      expect(menu.current!.node.type.name, 'taskItem');
      expect(range.resolvedFrom.parent.inlineContent && range.resolvedTo.parent.inlineContent, isTrue);
      await demo.touchKey(FotionKeys.colorOption('text', 'blue'));
      final text = demo.controller.nodes.findNodes(null, (node) => node.isText && node.text == 'Book a room').single.node;
      expect(text.marks.single.attrs['color'], 'blue');
    });

    mobileTest('format mode turns the block into another type and applies colors', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      await demo.touchKey(FotionKeys.toolbarButton('format'));
      expect(find.byKey(FotionKeys.toolbarPanel), findsOneWidget);
      for (var attempt = 0; attempt < 2; attempt++) {
        await demo.touchPanelItem(FotionKeys.command('heading2'));
        expect(demo.controller.nodes.findNodes('heading', (node) => node.textContent.startsWith('Owner') && node.attrs['level'] == 2), hasLength(1));
      }
      demo.editor.dispatch(demo.editor.state.transaction.setSelection(TextSelectionOf.word(demo, 'Owner')));
      await demo.settle();
      await demo.touchKey(FotionKeys.toolbarButton('color'));
      await demo.touchPanelItem(FotionKeys.colorOption('text', 'blue'));
      await demo.touchPanelItem(FotionKeys.colorOption('background', 'yellow'));
      final owner = demo.controller.nodes.findNodes(null, (node) => node.isText && node.text!.startsWith('Owner')).single.node;
      expect({for (final mark in owner.marks) mark.type.name: mark.attrs['color']}, {'textColor': 'blue', 'highlight': 'yellow'});
    });

    mobileTest('block mode keeps the keyboard and moves, duplicates and deletes as single undo steps', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      final before = demo.texts;
      final owner = before.indexWhere((text) => text.startsWith('Owner'));
      final expectations = {
        'indent': before,
        'moveUp': [...before.sublist(0, owner - 1), before[owner - 1] + before[owner], ...before.sublist(owner + 1)],
        'moveDown': [...before.sublist(0, owner), 'Draft agenda', before[owner], 'Book a room', ...before.sublist(owner + 2)],
        'duplicate': [...before.sublist(0, owner + 1), before[owner], ...before.sublist(owner + 1)],
        'delete': [...before.sublist(0, owner), ...before.sublist(owner + 1)],
      };
      for (final MapEntry(key: action, value: expected) in expectations.entries) {
        await demo.touchKey(FotionKeys.toolbarButton('blockActions'));
        expect(find.byKey(FotionKeys.toolbarPanel), findsNothing);
        expect(tester.testTextInput.isVisible, isTrue);
        await demo.touchKey(FotionKeys.toolbarButton(action));
        expect(demo.texts, expected, reason: action);
        await demo.touchKey(FotionKeys.toolbarButton('back'));
        await demo.touchKey(FotionKeys.toolbarButton('undo'));
        expect(demo.texts, before, reason: action);
        demo.placeCursor('Owner', 2);
      }
    });

    mobileTest('the toolbar and its panel never cover the caret near the bottom', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      await demo.settle();
      double caretBottom() => demo.view.coordsAtPos(demo.editor.state.selection.head)!.bottom;
      expect(caretBottom(), lessThanOrEqualTo(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).top));
      await demo.touchPanelItem(FotionKeys.insertItem('callout'));
      await demo.settle();
      expect(caretBottom(), lessThanOrEqualTo(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).top));
    });
  });
}

class TextSelectionOf {
  static pm.Selection word(EditorHarness harness, String text) {
    final from = harness.positionOf(text, 0);
    return pm.TextSelection.create(harness.editor.state.doc, from, from + text.length);
  }
}

class MarkProbe {
  static bool has(EditorHarness harness, String text, String mark) {
    final from = harness.positionOf(text, 0);
    return harness.editor.state.doc.rangeHasMark(from, from + text.length, harness.editor.schema.marks[mark]!);
  }
}
