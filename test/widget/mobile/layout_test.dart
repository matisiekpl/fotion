import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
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
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('/');
      await demo.settle();
      expect(demo.inside(find.byKey(FotionKeys.slashMenu)), isTrue);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      await demo.touch(tester.getCenter(find.byType(DemoPersonChip).first));
      expect(demo.inside(find.byKey(const ValueKey('person-popover'))), isTrue);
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

    mobileTest('a long press on text selects the word instead of opening the block menu', (tester) async {
      final demo = await pumpPhone(tester);
      await tester.longPressAt(demo.offsetOf('Book a room', offset: 8));
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
      final selection = demo.editor.state.selection;
      expect(demo.editor.state.doc.textBetween(selection.from, selection.to), 'room');
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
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

    mobileTest('applies marks, turn into, undo and redo as single steps', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      for (final mark in ['bold', 'italic', 'underline', 'strike', 'code']) {
        demo.editor.dispatch(demo.editor.state.transaction.setSelection(TextSelectionOf.word(demo, 'Owner')));
        await demo.settle();
        await demo.touchKey(FotionKeys.toolbarButton('format'));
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
        'moveUp': [...before.sublist(0, owner - 1), before[owner], before[owner - 1], ...before.sublist(owner + 1)],
        'moveDown': [...before.sublist(0, owner), before[owner + 1], before[owner], ...before.sublist(owner + 2)],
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
