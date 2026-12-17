import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

import '../mobile/mobile_support.dart';
import '../support.dart';
import '../support_demo.dart';
import 'monkey_support.dart';

void main() {
  mobileTest('typing scrolls the caret back into view', (tester) async {
    final demo = await pumpPhone(tester);
    await demo.touchText('Weekly sync', offset: 2);
    await tester.dragFrom(const Offset(200, 600), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(demo.view.coordsAtPos(demo.editor.state.selection.head)!.top, lessThan(0));
    await demo.typeText('x');
    await demo.settle();
    expect(demo.view.coordsAtPos(demo.editor.state.selection.head)!.top, greaterThanOrEqualTo(0));
  });

  mobileTest('a soft keyboard Backspace that unwraps a toggle scrolls the caret back into view', (tester) async {
    final monkey = Monkey(tester, 0, false);
    await monkey.start();
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    monkey.demo.controller.focus(monkey.demo.controller.nodes.findNodes('details').last.position + 2);
    await monkey.demo.settle();
    await monkey.keyboard();
    position.jumpTo(0);
    await tester.pump();
    double caret() => monkey.demo.view.coordsAtPos(monkey.editor.state.selection.head)!.bottom;
    expect(caret(), greaterThan(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).top));
    await monkey.demo.deleteBackward();
    await monkey.demo.settle();
    expect(monkey.demo.controller.nodes.findNodes('details'), hasLength(1));
    expect(caret(), lessThanOrEqualTo(tester.getRect(find.byKey(FotionKeys.mobileToolbar)).top));
    await monkey.finish();
  });

  mobileTest('turning editing off while a toolbar panel is open does not rebuild the view during unmount', (tester) async {
    final demo = await pumpPhone(tester);
    await demo.touchText('Owner', offset: 2);
    await demo.touchKey(FotionKeys.toolbarButton('format'));
    expect(find.byKey(FotionKeys.toolbarPanel), findsOneWidget);
    await demo.update(DemoHarness.build(demo.demo, editable: false));
    expect(tester.takeException(), isNull);
  });

  for (final (command, query) in [('orderedList', 'ordered'), ('bulletList', 'bullet'), ('taskList', 'todo')]) {
    demoTest('the slash menu adds a $command below the first line of a callout', (tester) async {
      final demo = await pumpDemo(tester);
      final before = demo.controller.nodes.findNodes(command).length;
      demo.placeCursor('Drag blocks', 0);
      await demo.typeText('/$query');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      expect(tester.takeException(), isNull);
      expect(demo.controller.nodes.findNodes(command), hasLength(before + 1));
      final callout = demo.controller.nodes.findNodes('callout').single.node;
      expect(callout.firstChild!.type.name, 'paragraph');
      expect(callout.firstChild!.textContent, startsWith('Drag blocks'));
      expect(callout.child(1).type.name, command);
    });
  }

  mobileTest('the mention list opened from the insert panel replaces the panel and the toolbar', (tester) async {
    final demo = await pumpPhone(tester);
    await demo.touchText('Weekly sync', offset: 11);
    await demo.pressKey(LogicalKeyboardKey.enter);
    await demo.touchKey(FotionKeys.toolbarButton('slash'));
    await demo.touchKey(FotionKeys.toolbarButton('mention'));
    await demo.settle(const Duration(milliseconds: 150));
    expect(find.byKey(FotionKeys.toolbarPanel), findsNothing);
    expect(find.byKey(FotionKeys.mobileToolbar), findsNothing);
    expect(demo.inside(find.byKey(FotionKeys.mentionList)), isTrue);
  });

  demoTest('collapsing a toggle hides a slash menu opened inside it', (tester) async {
    final demo = await pumpDemo(tester);
    final toggle = FotionKeys.toggle(demo.controller.nodes.findNodes('details').first.node.attrs['id'] as String);
    await demo.tapKey(toggle);
    await tester.pump(const Duration(milliseconds: 200));
    demo.placeCursor('Ship the beta', 0);
    await demo.typeText('/');
    await demo.settle();
    expect(find.byKey(FotionKeys.slashMenu).hitTestable(), findsOneWidget);
    await demo.tapKey(toggle);
    await demo.settle();
    expect(find.byKey(FotionKeys.slashMenu).hitTestable(), findsNothing);
  });

  demoTest('the date picker flips above a chip near the bottom instead of overflowing', (tester) async {
    final demo = await pumpDemo(tester, surface: const Size(1280, 640));
    await demo.newLineAfter('Can we move');
    await demo.typeText('@today');
    await demo.settle();
    await demo.pressKey(LogicalKeyboardKey.enter);
    await demo.settle();
    final chip = find.byKey(FotionKeys.dateChip(demo.controller.nodes.findNodes('date').single.position));
    await demo.tapKey(chip.evaluate().single.widget.key!);
    await demo.settle();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byKey(FotionKeys.datePicker)).bottom, lessThanOrEqualTo(tester.getRect(chip).top));
  });

  mobileTest('Enter from the soft keyboard replaces a context-menu select-all', (tester) async {
    final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['First line', 'Second line']), surface: phone);
    await tester.longPressAt(harness.offsetOf('Second', offset: 3));
    await tester.pump(const Duration(milliseconds: 300));
    await harness.touchKey(FotionKeys.contextAction('selectAll'));
    await harness.typeText('\n');
    expect(tester.takeException(), isNull);
  });

  mobileTest('opening the emoji sheet closes the touch context menu', (tester) async {
    final demo = await pumpPhone(tester);
    await demo.touchText('Book a room', offset: 2);
    await tester.longPressAt(demo.offsetOf('Book a room', offset: 8));
    await demo.settle();
    expect(find.byKey(FotionKeys.contextMenu), findsOneWidget);
    await demo.touchKey(FotionKeys.calloutIcon(demo.controller.nodes.findNodes('callout').single.node.attrs['id'] as String));
    await demo.settle();
    expect(find.byKey(FotionKeys.emojiPicker), findsOneWidget);
    expect(find.byKey(FotionKeys.contextMenu), findsNothing);
  });

  demoTest('the emoji picker follows its callout when the page scrolls', (tester) async {
    final demo = await pumpDemo(tester, surface: const Size(1280, 500));
    final icon = find.byKey(FotionKeys.calloutIcon(demo.controller.nodes.findNodes('callout').single.node.attrs['id'] as String));
    await demo.tapKey(icon.evaluate().single.widget.key!);
    await demo.settle();
    final before = tester.getRect(find.byKey(FotionKeys.emojiPicker)).top - tester.getRect(icon).bottom;
    final pointer = TestPointer(1, PointerDeviceKind.mouse)..hover(const Offset(640, 300));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 80)));
    await demo.settle();
    expect(tester.getRect(find.byKey(FotionKeys.emojiPicker)).top - tester.getRect(icon).bottom, closeTo(before, 1));
  });

  demoTest('deleting content under a hovering mouse keeps the block handle working', (tester) async {
    final demo = await pumpDemo(tester);
    await demo.tapText('Owner', offset: 2);
    await demo.modKey(LogicalKeyboardKey.keyA);
    await demo.modKey(LogicalKeyboardKey.keyA);
    await demo.hoverBlock('Can we move');
    await demo.pressKey(LogicalKeyboardKey.backspace);
    expect(tester.takeException(), isNull);
  });

  demoTest('Enter in an empty last nested item followed by a paragraph in the parent item', (tester) async {
    final harness = await pumpEditor(
      tester,
      value: {
        'type': 'doc',
        'content': [
          {
            'type': 'bulletList',
            'content': [
              {
                'type': 'listItem',
                'content': [
                  DemoContent.paragraph([DemoContent.text('Engineering')]),
                  {
                    'type': 'bulletList',
                    'content': [
                      DemoContent.item('listItem', 'Frontend'),
                      {
                        'type': 'listItem',
                        'content': [DemoContent.paragraph([])],
                      },
                    ],
                  },
                  DemoContent.paragraph([DemoContent.text('Notes')]),
                ],
              },
            ],
          },
        ],
      },
    );
    await harness.tapText('Frontend', offset: 8);
    await harness.pressKey(LogicalKeyboardKey.arrowDown);
    await harness.pressKey(LogicalKeyboardKey.enter);
    expect(tester.takeException(), isNull);
  });

  mobileTest('the toolbar link panel shows when the editor card is scrolled away from the toolbar', (tester) async {
    final monkey = Monkey(tester, 0, true);
    await monkey.start();
    await tester.dragFrom(const Offset(200, 120), const Offset(0, -420));
    await tester.pumpAndSettle();
    await monkey.demo.touch(const Offset(200, 300));
    await monkey.demo.touchKey(FotionKeys.toolbarButton('format'));
    await monkey.demo.touchKey(FotionKeys.toolbarButton('link'));
    expect(find.byKey(FotionKeys.linkPopover).hitTestable(), findsOneWidget);
    await monkey.finish();
  });

  mobileTest('the turn-into submenu opens from the block menu sheet while the editor card is scrolled above it', (tester) async {
    final monkey = Monkey(tester, 0, true);
    await monkey.start();
    final outer = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    outer.jumpTo(320);
    await tester.pump();
    await tester.longPressAt(const Offset(6, 200));
    await monkey.demo.settle();
    expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
    await monkey.demo.touchKey(FotionKeys.blockAction('turnInto'));
    await monkey.demo.settle();
    expect(find.byKey(FotionKeys.blockSubmenu).hitTestable(), findsOneWidget);
    await monkey.finish();
  });

  mobileTest('picking a mention keeps the caret above the toolbar', (tester) async {
    final monkey = Monkey(tester, 0, false);
    await monkey.start();
    await monkey.demo.touchText('Can we move', offset: 34);
    await monkey.keyboard();
    double caret() => monkey.demo.view.coordsAtPos(monkey.editor.state.selection.head)!.bottom;
    final toolbar = tester.getRect(find.byKey(FotionKeys.mobileToolbar)).top;
    expect(caret(), lessThanOrEqualTo(toolbar));
    await monkey.demo.typeText(' @a');
    await monkey.demo.settle(const Duration(milliseconds: 150));
    await monkey.demo.pressKey(LogicalKeyboardKey.enter);
    await monkey.demo.settle();
    expect(caret(), lessThanOrEqualTo(toolbar));
    await monkey.finish();
  });
}
