import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/view/blocks.dart';

import '../support.dart';

import '../support_demo.dart';

Finder rich(String text) => find.text(text, findRichText: true);

void main() {
  group('slash menu', () {
    demoTest('opens on slash, filters, and turns the line into a heading', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/');
      await demo.settle();
      expect(find.byKey(FotionKeys.slashMenu), findsOneWidget);
      expect(find.descendant(of: find.byKey(FotionKeys.slashMenu), matching: find.byType(MenuGroupTitle)).evaluate().first.widget, isA<MenuGroupTitle>().having((title) => title.text, 'text', 'Basic blocks'));
      await demo.typeText('head');
      await demo.settle();
      MenuItem selected() => tester.widgetList<MenuItem>(find.descendant(of: find.byKey(FotionKeys.slashMenu), matching: find.byType(MenuItem))).firstWhere((item) => item.selected);
      expect(selected().key, FotionKeys.command('heading1'));
      await demo.pressKey(LogicalKeyboardKey.arrowDown);
      expect(selected().key, FotionKeys.command('heading2'));
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(find.byKey(FotionKeys.slashMenu), findsNothing);
      await demo.typeText('Plan');
      final heading = demo.editor.state.doc.child(demo.editor.state.doc.childCount - 2);
      expect([heading.type.name, heading.attrs['level'], heading.textContent], ['heading', 2, 'Plan']);
    });

    demoTest('closes on escape and keeps the typed text', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/quo');
      await demo.settle();
      expect(find.byKey(FotionKeys.slashMenu), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(FotionKeys.slashMenu), findsNothing);
      expect(demo.texts, contains('/quo'));
    });

    demoTest('does not swallow enter when nothing matches', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/qqqq');
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.slashMenu), matching: find.byKey(FotionKeys.menuEmpty)), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('next line');
      expect(demo.texts, containsAllInOrder(['/qqqq', 'next line']));
    });

    demoTest('inserts a toggle and a callout', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/toggle');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('Summary line');
      expect(demo.controller.nodes.findNodes('detailsSummary').map((found) => found.node.textContent), contains('Summary line'));
      await demo.clickEndOf('Can we move');
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('/callout');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('Important');
      expect(demo.controller.nodes.findNodes('callout').map((found) => found.node.textContent), contains('Important'));
    });
  });

  group('text formatting', () {
    demoTest('bubble menu applies marks and colors as single undo steps', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.selectText('Type');
      expect(find.byKey(FotionKeys.bubbleMenu), findsOneWidget);
      await demo.tapKey(FotionKeys.bubbleButton('bold'));
      bool hasMark(String name, [String? color]) {
        final found = demo.controller.nodes.findNodes(null, (node) => node.isText && node.text == 'Type').single.node;
        return found.marks.any((mark) => mark.type.name == name && (color == null || mark.attrs['color'] == color));
      }

      expect(hasMark('bold'), isTrue);
      await demo.tapKey(FotionKeys.bubbleButton('color'));
      await demo.tapKey(FotionKeys.colorOption('text', 'purple'));
      expect(hasMark('textColor', 'purple'), isTrue);
      await demo.modKey(LogicalKeyboardKey.keyZ);
      expect(hasMark('textColor'), isFalse);
      expect(hasMark('bold'), isTrue);
    });

    demoTest('adds a link with the keyboard shortcut', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.selectText('Type');
      await demo.modKey(LogicalKeyboardKey.keyK);
      await demo.settle();
      expect(find.byKey(FotionKeys.linkPopover), findsOneWidget);
      final input = find.descendant(of: find.byKey(FotionKeys.linkInput), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      await tester.enterText(input, 'example.com');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await demo.settle();
      final text = demo.controller.nodes.findNodes(null, (node) => node.isText && node.text == 'Type').single.node;
      expect(text.marks.singleWhere((mark) => mark.type.name == 'link').attrs['href'], 'https://example.com');
    });

    demoTest('turns a block into another type from the bubble menu', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.selectText('review');
      await demo.tapKey(FotionKeys.bubbleButton('turnInto'));
      await demo.tapKey(FotionKeys.command('heading3'));
      final heading = demo.controller.nodes.findNodes('heading', (node) => node.textContent.startsWith('Can we move')).single.node;
      expect(heading.attrs['level'], 3);
    });
  });

  group('block boundaries', () {
    demoTest('enter splits a block and gives the new block its own id', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.tapText('Owner', offset: 0);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      final ids = [for (final block in demo.blocks) (block['attrs'] as Map?)?['id']].whereType<String>().toList();
      expect(ids.toSet().length, ids.length);
    });

    demoTest('backspace at the start merges with the previous block and undo restores it', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('one');
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('two');
      await tester.pump(const Duration(milliseconds: 600));
      final before = demo.texts;
      demo.placeCursor('two', 0);
      await demo.pressKey(LogicalKeyboardKey.backspace);
      expect(demo.texts, contains('onetwo'));
      await demo.modKey(LogicalKeyboardKey.keyZ);
      expect(demo.texts, before);
    });

    demoTest('backspace after a callout appends the block to its last line', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.tapText('Owner', offset: 0);
      await demo.pressKey(LogicalKeyboardKey.backspace);
      expect(demo.topLevelTypes.where((type) => type == 'callout').length, 1);
      expect(demo.texts.where((text) => text.startsWith('Owner')), isEmpty);
      expect(demo.controller.nodes.findNodes('callout', (node) => node.textContent.contains('Owner')), hasLength(1));
    });

    demoTest('markdown shortcuts create blocks', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('## Shortcut');
      expect(demo.controller.nodes.findNodes('heading', (node) => node.attrs['level'] == 2 && node.textContent == 'Shortcut'), hasLength(1));
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('- bullet');
      expect(demo.controller.nodes.findNodes('listItem', (node) => node.textContent == 'bullet'), hasLength(1));
      await demo.pressKey(LogicalKeyboardKey.backspace);
      expect(demo.topLevelTypes, contains('bulletList'));
    });
  });

  group('notion behaviours', () {
    demoTest('creates a to-do item from "- [ ] "', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('- [ ] Buy milk');
      expect(demo.controller.nodes.findNodes('taskItem', (node) => node.textContent == 'Buy milk'), hasLength(1));
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('- [x] Done already');
      expect(demo.controller.nodes.findNodes('taskItem', (node) => node.textContent == 'Done already' && node.attrs['checked'] == true), hasLength(1));
    });

    demoTest('keeps a partial text selection when dragging across blocks', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.dragSelect('Type', 'Book a room', toOffset: 4);
      expect(demo.view.rootClasses, isNot(contains('votion-content--blocks-selected')));
      expect(BlockSelectionProbe.selected(demo), isEmpty);
      final selection = demo.editor.state.selection;
      expect([selection.from, selection.to], [demo.positionOf('Type', 0), demo.positionOf('Book a room', 4)]);
      expect(demo.editor.state.doc.textBetween(selection.from, selection.to, '|'), contains('Drag blocks with the handle'));
    });

    demoTest('selects the block text on the first Cmd+A and every block on the second', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Can we move');
      await demo.modKey(LogicalKeyboardKey.keyA);
      expect(demo.view.rootClasses, isNot(contains('votion-content--blocks-selected')));
      final selection = demo.editor.state.selection;
      expect(demo.editor.state.doc.textBetween(selection.from, selection.to), 'Can we move the review to Tuesday?');
      await demo.modKey(LogicalKeyboardKey.keyA);
      expect(demo.view.rootClasses, contains('votion-content--blocks-selected'));
      expect(BlockSelectionProbe.positions(demo), isNot(contains(0)));
      expect(BlockSelectionProbe.selected(demo).length, greaterThan(5));
    });

    demoTest('selects every block with Cmd+A in an empty block', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.modKey(LogicalKeyboardKey.keyA);
      expect(demo.view.rootClasses, contains('votion-content--blocks-selected'));
      expect(BlockSelectionProbe.positions(demo), isNot(contains(0)));
      expect(BlockSelectionProbe.selected(demo).length, greaterThan(5));
    });

    for (final level in [1, 2, 3]) {
      demoTest('centers the block handle on the first line of heading $level', (tester) async {
        final demo = await pumpDemo(tester);
        await demo.newLineAfter('Can we move');
        await demo.typeText('${'#' * level} Heading');
        await demo.settle();
        final frame = BlockSelectionProbe.frame(demo, demo.textBlockContaining('Heading').position);
        final gesture = await demo.hover(frame.center);
        addTearDown(gesture.removePointer);
        await demo.settle();
        final grip = tester.getRect(find.byKey(FotionKeys.handleGrip));
        final lineHeight = 16 * const [1.875, 1.5, 1.25][level - 1] * 1.3;
        expect((grip.center.dy - (frame.top + 3 + lineHeight / 2)).abs(), lessThanOrEqualTo(1.5));
      });
    }

    demoTest('centers the block handle on file and upload blocks', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('file', const UploadFile(name: 'report.pdf', size: 8, mimeType: 'application/pdf'));
      await demo.settle(const Duration(milliseconds: 700));
      expect(find.text('report.pdf'), findsOneWidget);
      await demo.newLineAfter('Type');
      await demo.typeText('/image');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      for (final type in ['file', 'mediaUpload']) {
        final found = demo.controller.nodes.findNodes(type).single;
        final rect = BlockSelectionProbe.frame(demo, found.position);
        final gesture = await demo.hover(Offset(rect.right - 40, rect.center.dy));
        await demo.settle();
        final grip = tester.getRect(find.byKey(FotionKeys.handleGrip));
        expect((grip.center.dy - rect.center.dy).abs(), lessThanOrEqualTo(1), reason: type);
        await gesture.removePointer();
      }
    });

    demoTest('undoes typed lines one at a time', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('first line');
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('second line');
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('third line');
      await demo.modKey(LogicalKeyboardKey.keyZ);
      expect(demo.texts, isNot(contains('third line')));
      expect(demo.texts, contains('second line'));
      await demo.modKey(LogicalKeyboardKey.keyZ);
      expect(demo.texts, isNot(contains('second line')));
      expect(demo.texts, contains('first line'));
    });

    demoTest('highlights every block after select all', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Can we move');
      await demo.modKey(LogicalKeyboardKey.keyA);
      await demo.modKey(LogicalKeyboardKey.keyA);
      expect(demo.view.rootClasses, contains('votion-content--blocks-selected'));
      final paragraph = BlockSelectionProbe.frame(demo, demo.textBlockContaining('Type').position);
      final content = tester.getRect(find.byKey(FotionKeys.content));
      expect(paragraph.width, greaterThan(content.width * 0.8 - 116));
      final selected = BlockSelectionProbe.selected(demo);
      expect(BlockSelectionProbe.positions(demo), isNot(contains(0)));
      expect(selected.length, greaterThan(5));
      expect(tester.widgetList<FotionBlockWrapper>(find.byType(FotionBlockWrapper)).where((wrapper) => wrapper.selected && !wrapper.highlighted), isEmpty);
    });

    demoTest('keeps the title when deleting everything selected in the content', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Can we move');
      await demo.modKey(LogicalKeyboardKey.keyA);
      await demo.modKey(LogicalKeyboardKey.keyA);
      await demo.pressKey(LogicalKeyboardKey.backspace);
      expect(demo.texts.first, 'Weekly sync');
      expect(demo.editor.state.doc.textContent, isNot(contains('Can we move')));
    });

    demoTest('shows the placeholder of an empty document without focus', (tester) async {
      final demoState = DemoState();
      await pumpEditor(tester, widget: DemoHarness.build(demoState, value: {'type': 'doc', 'content': [{'type': 'paragraph'}]}, withTitle: false));
      expect(find.textContaining('Press / to insert blocks', findRichText: true), findsOneWidget);
    });

    demoTest('starts a document without a title with any block', (tester) async {
      final demoState = DemoState();
      final harness = await pumpEditor(tester, widget: DemoHarness.build(demoState, value: {'type': 'doc', 'content': [{'type': 'paragraph'}]}, withTitle: false));
      await harness.focus();
      await harness.typeText('# Agenda');
      final first = harness.editor.state.doc.firstChild!;
      expect([first.type.name, first.attrs['level'], first.textContent], ['heading', 1, 'Agenda']);
    });

    demoTest('selects only the title with select all in the title', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.tapText('Weekly sync', offset: 3);
      await demo.modKey(LogicalKeyboardKey.keyA);
      expect(demo.view.rootClasses, isNot(contains('votion-content--blocks-selected')));
      final selection = demo.editor.state.selection;
      expect(demo.editor.state.doc.textBetween(selection.from, selection.to), 'Weekly sync');
      await demo.typeText('Retro');
      expect(demo.texts.first, 'Retro');
      expect(demo.texts.any((text) => text.startsWith('Type')), isTrue);
    });

    demoTest('keeps equal gaps between selected blocks', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Can we move');
      await demo.modKey(LogicalKeyboardKey.keyA);
      await demo.modKey(LogicalKeyboardKey.keyA);
      final rects = [for (final position in BlockSelectionProbe.positions(demo)) BlockSelectionProbe.frame(demo, position)].skip(1).toList();
      final gaps = {for (var index = 1; index < rects.length; index++) (rects[index].top - rects[index - 1].bottom).round()};
      expect(gaps, {2});
    });

    demoTest('aligns checkboxes and toggles with the text line', (tester) async {
      final demo = await pumpDemo(tester);
      final task = demo.controller.nodes.findNodes('taskItem').first;
      final checkbox = tester.getRect(find.byKey(FotionKeys.checkbox(task.node.attrs['id'] as String)));
      final taskText = demo.textBlockContaining('Draft agenda');
      final taskLine = taskText.caretRect(0).shift(taskText.localToGlobal(Offset.zero));
      expect((checkbox.center.dy - taskLine.center.dy).abs(), lessThanOrEqualTo(0.5));
      final details = demo.controller.nodes.findNodes('details').first;
      final toggle = tester.getRect(find.byKey(FotionKeys.toggle(details.node.attrs['id'] as String)));
      final summary = demo.textBlockContaining('Decisions');
      final summaryLine = summary.caretRect(0).shift(summary.localToGlobal(Offset.zero));
      expect((toggle.center.dy - summaryLine.center.dy).abs(), lessThanOrEqualTo(0.5));
    });

    demoTest('aligns the callout icon with the first text line', (tester) async {
      final demo = await pumpDemo(tester);
      final callout = demo.controller.nodes.findNodes('callout').first;
      final icon = tester.getRect(find.byKey(FotionKeys.calloutIcon(callout.node.attrs['id'] as String)));
      final text = BlockSelectionProbe.frame(demo, demo.textBlockContaining('Drag blocks').position);
      expect((icon.center.dy - (text.top + 1 + 12)).abs(), lessThanOrEqualTo(1));
    });
  });
}

class BlockSelectionProbe {
  static List<int> positions(DemoHarness demo) => [for (final block in BlockSelection.selectedBlocks(demo.editor.state)) block.position];

  static List<String> selected(DemoHarness demo) => [for (final block in BlockSelection.selectedBlocks(demo.editor.state)) block.node.type.name];

  static Rect frame(DemoHarness demo, int position) => demo.view.registry.frameAt(position)!.globalRect;
}
