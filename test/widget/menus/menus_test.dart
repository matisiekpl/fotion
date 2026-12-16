import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/menus/date.dart';
import 'package:fotion/src/menus/emoji.dart';
import 'package:fotion/src/menus/floating.dart';
import 'package:fotion/src/state/state.dart' as pm;

import '../support.dart';
import '../support_demo.dart';

Finder input(Key key) => find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

Map<String, Object?> codeDocument() => {
      'type': 'doc',
      'content': [
        {
          'type': 'codeBlock',
          'content': [
            {'type': 'text', 'text': 'const value = 1'},
          ],
        },
        ...(FotionTester.paragraphs(['plain   text'])['content'] as List),
      ],
    };

void main() {
  group('floating layout', () {
    Future<Rect> place(WidgetTester tester, Rect anchor, FloatingPlacement placement, Size size, {Size area = const Size(400, 300)}) async {
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: area,
            child: FloatingLayout(anchor: anchor, placement: placement, offset: 6, child: SizedBox.fromSize(size: size, key: const ValueKey('floating'))),
          ),
        ),
      ));
      return tester.getRect(find.byKey(const ValueKey('floating')));
    }

    testWidgets('places below the anchor at its start', (tester) async {
      final rect = await place(tester, const Rect.fromLTWH(50, 20, 40, 20), FloatingPlacement.bottomStart, const Size(100, 50));
      expect(rect.topLeft, const Offset(50, 46));
    });

    testWidgets('flips above when there is no room below', (tester) async {
      final rect = await place(tester, const Rect.fromLTWH(50, 250, 40, 20), FloatingPlacement.bottomStart, const Size(100, 120));
      expect(rect.bottom, 244);
    });

    testWidgets('shifts inside the area with padding', (tester) async {
      final rect = await place(tester, const Rect.fromLTWH(360, 20, 30, 20), FloatingPlacement.bottomStart, const Size(100, 50));
      expect(rect.right, 392);
    });

    testWidgets('aligns the end for bottom-end and limits the height to the available space', (tester) async {
      final end = await place(tester, const Rect.fromLTWH(100, 20, 60, 20), FloatingPlacement.bottomEnd, const Size(80, 40));
      expect(end.right, 160);
      final tall = await place(tester, const Rect.fromLTWH(100, 20, 60, 20), FloatingPlacement.bottomStart, const Size(80, 1000));
      expect(tall.height, 300 - 8 - 46);
    });

    testWidgets('opens submenus to the right and to the left when needed', (tester) async {
      final right = await place(tester, const Rect.fromLTWH(10, 10, 100, 28), FloatingPlacement.rightStart, const Size(120, 60));
      expect(right.left, 116);
      final left = await place(tester, const Rect.fromLTWH(250, 10, 100, 28), FloatingPlacement.rightStart, const Size(120, 60));
      expect(left.right, 244);
    });
  });

  group('bubble menu', () {
    demoTest('stays hidden for whitespace, code blocks and node selections', (tester) async {
      final harness = await pumpEditor(tester, value: codeDocument());
      await harness.focus();
      final whitespace = harness.positionOf('plain   text', 5);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, whitespace, whitespace + 3)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1, 6)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.NodeSelection.create(harness.editor.state.doc, 0)));
      await tester.pump();
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
      final word = harness.positionOf('plain', 0);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, word, word + 5)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.bubbleMenu), findsOneWidget);
    });

    demoTest('respects the color limits and closes panels on escape', (tester) async {
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(value: FotionTester.paragraphs(['hello world']), textColors: const [ColorToken.defaultColor, ColorToken.red], highlightColors: const [ColorToken.yellow], services: FotionTester.services),
      );
      await harness.focus();
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1, 6)));
      await tester.pump();
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.bubbleButton('color'))));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.colorOption('text', 'red')), findsOneWidget);
      expect(find.byKey(FotionKeys.colorOption('text', 'blue')), findsNothing);
      expect(find.byKey(FotionKeys.colorOption('background', 'yellow')), findsOneWidget);
      await harness.pressKey(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(FotionKeys.colorPicker), findsNothing);
      expect(find.byKey(FotionKeys.bubbleMenu), findsOneWidget);
    });

    demoTest('removes and opens links from the link panel', (tester) async {
      FotionTester.launched.clear();
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello world']));
      await harness.focus();
      harness.editor.chain().setTextSelection(1, 6).setLink('https://a.pl').run();
      await tester.pump();
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.bubbleButton('link'))));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<EditableText>(input(FotionKeys.linkInput)).controller.text, 'https://a.pl');
      await harness.click(tester.getCenter(find.byKey(FotionKeys.linkOpen)));
      expect(FotionTester.launched, ['https://a.pl']);
      await harness.click(tester.getCenter(find.byKey(FotionKeys.linkRemove)));
      await tester.pump();
      expect(harness.editor.state.doc.rangeHasMark(1, 6, harness.editor.schema.marks['link']!), isFalse);
      expect(harness.editor.canUndo, isTrue);
    });

    demoTest('can be replaced by a host builder', (tester) async {
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(value: FotionTester.paragraphs(['hello']), services: FotionTester.services, bubbleMenuBuilder: (context, controller) => const Text('host bubble')),
      );
      await harness.focus();
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1, 6)));
      await tester.pump();
      await tester.pump();
      expect(find.text('host bubble'), findsOneWidget);
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
    });
  });

  group('slash menu', () {
    demoTest('wraps the selection, selects with tab and closes from the footer', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/');
      await demo.settle();
      MenuItem selected() => tester.widgetList<MenuItem>(find.descendant(of: find.byKey(FotionKeys.slashMenu), matching: find.byType(MenuItem))).firstWhere((item) => item.selected);
      expect(selected().key, FotionKeys.command('text'));
      await demo.pressKey(LogicalKeyboardKey.arrowUp);
      expect(selected().key, isNot(FotionKeys.command('text')));
      await demo.pressKey(LogicalKeyboardKey.arrowDown);
      expect(selected().key, FotionKeys.command('text'));
      await demo.typeText('quo');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.tab);
      await demo.settle();
      expect(demo.topLevelTypes, contains('blockquote'));
      await demo.typeText('/');
      await demo.settle();
      await demo.tapKey(FotionKeys.slashFooter);
      await demo.settle();
      expect(find.byKey(FotionKeys.slashMenu), findsNothing);
    });

    demoTest('runs a command when an item is clicked', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/div');
      await demo.settle();
      await demo.tapKey(FotionKeys.command('divider'));
      expect(demo.topLevelTypes, contains('horizontalRule'));
      expect(demo.texts, isNot(contains('/div')));
    });
  });

  group('mention list', () {
    demoTest('shows a loading state, groups and initials', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('@a');
      await tester.pump();
      await tester.pump();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('…')), findsOneWidget);
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('People')), findsOneWidget);
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('AL')), findsOneWidget);
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('— Engineering')), findsOneWidget);
      await demo.typeText('zzz');
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('No results')), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.enter);
      expect(demo.texts.where((text) => text.contains('@azzz')), isNotEmpty);
    });
  });

  group('block handle and menu', () {
    demoTest('adds a block above with alt', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.hoverBlock('Owner');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await demo.tapKey(FotionKeys.handleAdd);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      final owner = demo.texts.indexWhere((text) => text.startsWith('Owner'));
      expect(demo.texts[owner - 1], '/');
    });

    demoTest('navigates the block menu with the keyboard and opens submenus', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.hoverBlock('Owner');
      await demo.tapKey(FotionKeys.handleGrip);
      await demo.settle();
      MenuItem active() => tester.widgetList<MenuItem>(find.descendant(of: find.byKey(FotionKeys.blockMenu), matching: find.byType(MenuItem))).firstWhere((item) => item.selected);
      expect(active().key, FotionKeys.blockAction('turnInto'));
      await demo.pressKey(LogicalKeyboardKey.arrowRight);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockSubmenu), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.arrowLeft);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockSubmenu), findsNothing);
      await demo.pressKey(LogicalKeyboardKey.arrowUp);
      expect(active().key, FotionKeys.blockAction('delete'));
      await demo.pressKey(LogicalKeyboardKey.arrowDown);
      await demo.pressKey(LogicalKeyboardKey.arrowDown);
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockSubmenu), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockSubmenu), findsNothing);
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
    });

    demoTest('opens the block menu of the current block with Mod-/', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Can we move');
      await demo.modKey(LogicalKeyboardKey.slash);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
    });

    demoTest('sets the callout background from the color submenu', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.hoverBlock('Drag blocks');
      await demo.tapKey(FotionKeys.handleGrip);
      await demo.settle();
      final gesture = await demo.hover(tester.getCenter(find.byKey(FotionKeys.blockAction('color'))));
      await demo.settle();
      await gesture.removePointer();
      await demo.tapKey(FotionKeys.colorOption('background', 'green'));
      expect(demo.controller.nodes.findNodes('callout').single.node.attrs['color'], 'green');
    });

    demoTest('runs custom menu actions of a block', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/dropzone');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      final box = demo.view.registry.frameAt(demo.controller.nodes.findNodes('uploadBox').single.position)!.globalRect;
      final gesture = await demo.hover(Offset(box.left + 10, box.center.dy));
      await demo.settle();
      await gesture.removePointer();
      await demo.tapKey(FotionKeys.handleGrip);
      await demo.settle();
      await demo.tapKey(FotionKeys.blockAction('toParagraph'));
      expect(demo.controller.nodes.findNodes('uploadBox'), isEmpty);
    });

    demoTest('hides the handle for locked blocks and narrow editors', (tester) async {
      final harness = await pumpEditor(tester, widget: FotionEditor(value: {'type': 'doc', 'content': [{'type': 'horizontalRule'}, ...(FotionTester.paragraphs(['text'])['content'] as List)]}, lockedNodes: const ['horizontalRule'], services: FotionTester.services));
      final rule = harness.view.registry.frameAt(0)!.globalRect;
      final gesture = await harness.hover(rule.center);
      await tester.pump();
      expect(find.byKey(FotionKeys.blockHandle), findsNothing);
      await gesture.moveTo(harness.offsetOf('text'));
      await tester.pump();
      expect(find.byKey(FotionKeys.blockHandle), findsOneWidget);
      await gesture.removePointer();
      tester.view.physicalSize = const Size(600, 1200);
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(600, 1200)),
        child: Directionality(textDirection: TextDirection.ltr, child: Overlay(initialEntries: [OverlayEntry(builder: (context) => FotionEditor(value: FotionTester.paragraphs(['text']), services: FotionTester.services))])),
      ));
      final narrow = await harness.hover(tester.getCenter(find.text('text', findRichText: true)));
      await tester.pump();
      expect(find.byKey(FotionKeys.blockHandle), findsNothing);
      await narrow.removePointer();
    });

    demoTest('opens the block menu as a bottom sheet on a long press in the gutter', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello brave world']), surface: const Size(400, 800));
      final line = harness.textBlockContaining('hello');
      await tester.longPressAt(line.localToGlobal(Offset(-10, line.size.height / 2)));
      await tester.pump();
      await tester.pump();
      final menu = find.byKey(FotionKeys.blockMenu);
      expect(menu, findsOneWidget);
      expect(tester.getRect(menu).width, 400);
      expect(tester.getRect(menu).bottom, closeTo(800, 1));
      await tester.pumpWidget(const SizedBox());
    }, platform: TargetPlatform.android);

    demoTest('reorders blocks with a long press drag from the gutter', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['first', 'second', 'third']), surface: const Size(400, 800));
      final line = harness.textBlockContaining('first');
      final start = line.localToGlobal(Offset(-10, line.size.height / 2));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 600));
      final target = harness.offsetOf('third', offset: 3) + const Offset(0, 8);
      for (var step = 1; step <= 8; step++) {
        await gesture.moveTo(Offset.lerp(start, target, step / 8)!);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(harness.texts, ['second', 'third', 'first']);
      await tester.pumpWidget(const SizedBox());
    }, platform: TargetPlatform.android);
  });

  group('mobile', () {
    demoTest('shows a keyboard toolbar whose buttons are single undo steps', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello', '']), surface: const Size(400, 800));
      await harness.tapText('hello', offset: 5, kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(find.byKey(FotionKeys.mobileToolbar), findsOneWidget);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1, 6)));
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('format'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('bold'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(harness.editor.state.doc.rangeHasMark(1, 6, harness.editor.schema.marks['bold']!), isTrue);
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('back'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('undo'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(harness.editor.state.doc.rangeHasMark(1, 6, harness.editor.schema.marks['bold']!), isFalse);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 8)));
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('slash'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.toolbarPanel), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, platform: TargetPlatform.iOS);

    demoTest('indents and outdents list items', (tester) async {
      final harness = await pumpEditor(tester, value: {
        'type': 'doc',
        'content': [
          {
            'type': 'bulletList',
            'content': [
              DemoContent.item('listItem', 'one'),
              DemoContent.item('listItem', 'two'),
            ],
          },
        ],
      }, surface: const Size(400, 800));
      await harness.tapText('two', offset: 3, kind: PointerDeviceKind.touch);
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('blockActions'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('indent'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(harness.editor.state.doc.firstChild!.childCount, 1);
      await harness.click(tester.getCenter(find.byKey(FotionKeys.toolbarButton('outdent'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(harness.editor.state.doc.firstChild!.childCount, 2);
      await tester.pumpWidget(const SizedBox());
    }, platform: TargetPlatform.android);

    demoTest('selects the paragraph text or every block from the touch context menu', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello brave world', 'second line']), surface: const Size(400, 800));
      final point = harness.offsetOf('brave', offset: 2);
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point);
      await tester.pump();
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.contextAction('selectParagraph'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      var selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'hello brave world');
      expect(BlockSelection.spansBlocks(harness.editor.state), isFalse);
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point);
      await tester.pump();
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.contextAction('selectAll'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      selection = harness.editor.state.selection;
      expect(selection.to - selection.from, harness.editor.state.doc.content.size);
      expect(BlockSelection.spansBlocks(harness.editor.state), isTrue);
      await tester.pumpWidget(const SizedBox());
    }, platform: TargetPlatform.android);

    demoTest('offers copy, paste and select all for touch selections', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello brave world']), surface: const Size(400, 800));
      final point = harness.offsetOf('brave', offset: 2);
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
      await harness.click(tester.getCenter(find.byKey(FotionKeys.contextAction('copy'))), kind: PointerDeviceKind.touch);
      expect(FotionTester.clipboard.text, 'brave');
      await tester.pump();
      expect(find.byKey(FotionKeys.contextMenu), findsNothing);
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point);
      await tester.pump();
      await tester.pump();
      await harness.click(tester.getCenter(find.byKey(FotionKeys.contextAction('selectAll'))), kind: PointerDeviceKind.touch);
      await tester.pump();
      expect(harness.editor.state.selection.to - harness.editor.state.selection.from, harness.editor.state.doc.content.size);
      await tester.pumpWidget(const SizedBox());
    }, platform: TargetPlatform.android);
  });

  group('standalone pickers', () {
    Widget host(Widget child) => MediaQuery(
          data: const MediaQueryData(size: Size(800, 900)),
          child: Directionality(textDirection: TextDirection.ltr, child: Overlay(initialEntries: [OverlayEntry(builder: (context) => Align(alignment: Alignment.topLeft, child: child))])),
        );

    testWidgets('date picker parses typed dates, navigates and lists weekdays', (tester) async {
      final changes = <(String, String?)>[];
      await tester.pumpWidget(host(FotionDatePicker(date: '2026-11-28', today: FotionTester.today, onChange: (date, time) => changes.add((date, time)))));
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(find.text('Mo'), findsOneWidget);
      expect(find.byType(DateCell), findsNWidgets(42));
      expect(tester.widget<DateCell>(find.byKey(FotionKeys.dateCell('2026-11-01'))).outside, isFalse);
      expect(tester.widget<DateCell>(find.byKey(FotionKeys.dateCell('2026-10-26'))).outside, isTrue);
      expect(tester.widget<DateCell>(find.byKey(FotionKeys.dateCell('2026-11-28'))).today, isTrue);
      await tester.tap(find.byKey(FotionKeys.datePrevious));
      await tester.pump();
      expect(find.text('Oct 2026'), findsOneWidget);
      await tester.tap(find.byKey(FotionKeys.dateToday));
      await tester.pump();
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(changes, isEmpty);
      await tester.enterText(input(FotionKeys.dateInput), 'dec 5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(changes.last, ('2026-12-05', null));
      await tester.tap(find.byKey(FotionKeys.dateTimeSwitch));
      expect(changes.last, ('2026-11-28', '09:00'));
    });

    testWidgets('date picker uses Polish month and weekday names', (tester) async {
      await tester.pumpWidget(host(FotionDatePicker(date: '2026-11-28', locale: 'pl', labels: const FotionLabels.of(FotionLocale.pl), today: FotionTester.today, onChange: (date, time) {})));
      expect(find.text('lis 2026'), findsOneWidget);
      expect(find.text('Dzisiaj'), findsOneWidget);
    });

    testWidgets('emoji picker shows category tabs, search results and an empty state', (tester) async {
      final selected = <String>[];
      await tester.pumpWidget(host(SizedBox(width: 408, child: FotionEmojiPicker(services: DemoHarness.services(DemoState()), onSelect: selected.add))));
      await tester.pump();
      for (final category in ['people', 'nature', 'food', 'activity', 'travel', 'objects', 'symbols', 'flags']) {
        expect(find.byKey(FotionKeys.emojiTab(category)), findsOneWidget);
      }
      await tester.tap(find.byKey(FotionKeys.emojiTab('flags')));
      await tester.pump();
      expect(tester.state<FotionEmojiPickerState>(find.byType(FotionEmojiPicker)).active, EmojiCategory.flags);
      await tester.enterText(input(FotionKeys.emojiSearch), 'grinning face');
      await tester.pump();
      expect(find.byKey(FotionKeys.emojiTab('people')), findsNothing);
      expect(tester.state<FotionEmojiPickerState>(find.byType(FotionEmojiPicker)).sections.first.emojis.first.emoji, '😀');
      await tester.enterText(input(FotionKeys.emojiSearch), 'qqqqqq');
      await tester.pump();
      expect(find.text('No emoji found'), findsOneWidget);
    });

    testWidgets('keeps at most 24 deduplicated recent emoji', (tester) async {
      final store = MemoryPreferences();
      store.values[EmojiData.recentKey] = '["😀","😀","🚀"]';
      expect(EmojiData.decodeRecent(store.values[EmojiData.recentKey]), ['😀', '😀', '🚀']);
      expect(EmojiData.decodeRecent('[${List.filled(30, '"x"').join(',')}]'), hasLength(24));
      expect(EmojiData.decodeRecent('broken'), isEmpty);
    });
  });

  group('floating behaviour', () {
    demoTest('popups follow scrolling and hide when the anchor leaves the view', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['a', 'b', 'c', 'd', 'e', 'f', '', for (var index = 0; index < 60; index++) 'line $index']), surface: const Size(1000, 700));
      await harness.focus();
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 19)));
      await tester.pump();
      await harness.typeText('/');
      await tester.pump();
      await tester.pump();
      final menu = find.byKey(FotionKeys.slashMenu);
      final before = tester.getRect(menu);
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      scrollable.position.jumpTo(40);
      await tester.pump();
      await tester.pump();
      expect(tester.getRect(menu).top, closeTo(before.top - 40, 1));
      expect(menu.hitTestable(), findsOneWidget);
      scrollable.position.jumpTo(400);
      await tester.pump();
      await tester.pump();
      expect(harness.view.coordsAtPos(19)!.bottom, lessThan(0));
      expect(menu.hitTestable(), findsNothing);
      scrollable.position.jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(menu.hitTestable(), findsOneWidget);
    });

    demoTest('the bubble menu hides on blur but stays while its link panel has focus', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.selectText('Type');
      expect(find.byKey(FotionKeys.bubbleMenu), findsOneWidget);
      await demo.tapKey(FotionKeys.bubbleButton('link'));
      await demo.settle();
      expect(find.byKey(FotionKeys.linkPopover), findsOneWidget);
      expect(demo.view.focusNode.hasPrimaryFocus, isFalse);
      expect(find.byKey(FotionKeys.bubbleMenu), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(FotionKeys.bubbleMenu), findsOneWidget);
      demo.controller.blur();
      await demo.settle();
      expect(find.byKey(FotionKeys.bubbleMenu), findsNothing);
    });

    demoTest('shows slash item descriptions as a hover tooltip after a delay', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/');
      await demo.settle();
      final gesture = await demo.hover(tester.getCenter(find.byKey(FotionKeys.command('heading1'))));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(FotionKeys.tooltip), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();
      expect(find.descendant(of: find.byKey(FotionKeys.tooltip), matching: find.text(FotionLabels.of(FotionLocale.en)[LabelKey.blockHeading1Description])), findsOneWidget);
      await gesture.moveTo(const Offset(5, 5));
      await tester.pump();
      expect(find.byKey(FotionKeys.tooltip), findsNothing);
      await gesture.removePointer();
    });

    demoTest('does not show tooltips on touch platforms', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/');
      await demo.settle();
      final gesture = await demo.hover(tester.getCenter(find.byKey(FotionKeys.command('heading1'))));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.byKey(FotionKeys.tooltip), findsNothing);
      await gesture.removePointer();
    }, platform: TargetPlatform.android);
  });
}
