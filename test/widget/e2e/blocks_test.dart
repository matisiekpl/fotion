import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/menus/emoji.dart';
import 'package:fotion/src/state/state.dart' as pm;

import '../support_demo.dart';

extension DemoBlocksHelpers on DemoHarness {
  Future<void> openGrip(String text) async {
    await hoverBlock(text);
    await tapKey(FotionKeys.handleGrip);
    await settle();
  }

  int indexOfBlock(bool Function(String text) test) => texts.indexWhere(test);
}

void main() {
  group('block handle', () {
    demoTest('adds a block below with the plus button and opens the slash menu', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.hoverBlock('Owner');
      expect(find.byKey(FotionKeys.blockHandle), findsOneWidget);
      await demo.tapKey(FotionKeys.handleAdd);
      await demo.settle();
      expect(find.byKey(FotionKeys.slashMenu), findsOneWidget);
      await demo.typeText('quote');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('Quoted text');
      expect(demo.indexOfBlock((text) => text == 'Quoted text'), demo.indexOfBlock((text) => text.startsWith('Owner')) + 1);
    });

    demoTest('highlights the block when the grip is clicked', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.openGrip('Owner');
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      final selected = BlockSelection.selectedBlocks(demo.editor.state);
      expect(selected, hasLength(1));
      expect(selected.single.node.textContent, startsWith('Owner'));
    });

    demoTest('opens the block menu and duplicates, moves and deletes', (tester) async {
      final demo = await pumpDemo(tester);
      int count() => demo.texts.where((text) => text.startsWith('Can we move')).length;
      await demo.openGrip('Can we move');
      await demo.tapKey(FotionKeys.blockAction('duplicate'));
      expect(count(), 2);
      await demo.openGrip('Can we move');
      await demo.tapKey(FotionKeys.blockAction('delete'));
      expect(count(), 1);
      await demo.openGrip('Owner');
      await demo.tapKey(FotionKeys.blockAction('moveUp'));
      final types = demo.topLevelTypes;
      expect(types.indexOf('callout'), greaterThan(demo.texts.indexWhere((text) => text.startsWith('Owner'))));
    });

    demoTest('closes the block menu on escape and outside click', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.openGrip('Owner');
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
      await demo.openGrip('Owner');
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      await demo.click(const Offset(5, 2300));
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsNothing);
    });

    demoTest('turns a block into a to-do list from the block menu', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.openGrip('Type');
      final gesture = await demo.hover(tester.getCenter(find.byKey(FotionKeys.blockAction('turnInto'))));
      addTearDown(gesture.removePointer);
      await demo.settle();
      expect(find.byKey(FotionKeys.blockSubmenu), findsOneWidget);
      await gesture.removePointer();
      await demo.tapKey(FotionKeys.command('taskList'));
      expect(demo.controller.nodes.findNodes('taskItem', (node) => node.textContent.startsWith('Type')), hasLength(1));
    });

    demoTest('drags a block to a new position with the mouse', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.hoverBlock('Owner');
      final grip = tester.getCenter(find.byKey(FotionKeys.handleGrip));
      final title = demo.view.registry.frameAt(0)!.globalRect;
      final gesture = await tester.startGesture(grip, kind: PointerDeviceKind.mouse);
      final target = Offset(title.left + 40, title.bottom - 2);
      for (var step = 1; step <= 12; step++) {
        await gesture.moveTo(Offset.lerp(grip, target, step / 12)!);
        await tester.pump();
      }
      await gesture.up();
      await gesture.removePointer();
      await demo.settle(const Duration(milliseconds: 300));
      expect(demo.indexOfBlock((text) => text.startsWith('Owner')), 1);
    });
  });

  group('keyboard block moves', () {
    demoTest('moves blocks with alt+shift+arrows, animates and keeps the caret', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Can we move');
      final index = demo.indexOfBlock((text) => text.contains('Can we move'));
      await demo.pressKey(LogicalKeyboardKey.arrowUp, alt: true, shift: true);
      expect(demo.view.flip.active, isTrue);
      expect(demo.indexOfBlock((text) => text.contains('Can we move')), index - 1);
      await tester.pump(const Duration(milliseconds: 300));
      await demo.typeText('!');
      expect(demo.texts, contains('Can we move the review to Tuesday?!'));
      await demo.pressKey(LogicalKeyboardKey.arrowDown, alt: true, shift: true);
      expect(demo.indexOfBlock((text) => text.contains('Can we move')), index);
    });

    demoTest('stops at the title and at the end of the document', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Type');
      await demo.pressKey(LogicalKeyboardKey.arrowUp, alt: true, shift: true);
      expect(demo.texts.first, 'Weekly sync');
      demo.editor.dispatch(demo.editor.state.transaction.setSelection(pm.Selection.atEnd(demo.editor.state.doc)));
      await demo.typeText('last');
      await demo.pressKey(LogicalKeyboardKey.arrowDown, alt: true, shift: true);
      expect(demo.texts.last, 'last');
    });

    demoTest('moves nested list items inside their list', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Design');
      await demo.pressKey(LogicalKeyboardKey.arrowDown, alt: true, shift: true);
      final list = demo.controller.nodes.findNodes('bulletList').first.node;
      expect(list.child(0).textContent, startsWith('Engineering'));
      expect(list.child(1).textContent, 'Design');
    });
  });

  group('toggle and callout', () {
    demoTest('expands a toggle and keeps the state out of the document', (tester) async {
      final demo = await pumpDemo(tester);
      final details = demo.controller.nodes.findNodes('details').first.node;
      expect(find.text('Ship the beta on Friday.', findRichText: true), findsNothing);
      await demo.tapKey(FotionKeys.toggle(details.attrs['id'] as String));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Ship the beta on Friday.', findRichText: true), findsOneWidget);
      expect(jsonEncode(demo.controller.getJson()), isNot(contains('"open"')));
    });

    demoTest('changes the callout icon', (tester) async {
      final demo = await pumpDemo(tester);
      final callout = demo.controller.nodes.findNodes('callout').first.node;
      await demo.tapKey(FotionKeys.calloutIcon(callout.attrs['id'] as String));
      await demo.settle();
      expect(find.byKey(FotionKeys.emojiPicker), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(FotionKeys.emoji('warning')), 200, scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first);
      await demo.tapKey(FotionKeys.emoji('warning'));
      await demo.settle();
      expect(demo.controller.nodes.findNodes('callout').first.node.attrs['icon'], '⚠️');
      expect(find.byKey(FotionKeys.emojiPicker), findsNothing);
      expect(jsonEncode(demo.demo.json), contains('"icon":"⚠️"'));
    });
  });

  group('read-only', () {
    demoTest('disables editing, handles and menus', (tester) async {
      final demo = await pumpDemo(tester, editable: false);
      expect(demo.editor.editable, isFalse);
      await demo.hoverBlock('Owner');
      expect(find.byKey(FotionKeys.blockHandle), findsNothing);
      expect(demo.state.rootClasses, contains('votion--readonly'));
    });
  });

  group('block menu search and layout', () {
    demoTest('filters actions and turns the block into another type from search', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.openGrip('Type');
      final search = find.descendant(of: find.byKey(FotionKeys.blockMenuSearch), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(search).focusNode.hasFocus, isTrue);
      await tester.enterText(search, 'quote');
      await demo.settle();
      expect(find.byKey(FotionKeys.blockAction('turnInto:quote')), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(demo.controller.nodes.findNodes('blockquote', (node) => node.textContent.startsWith('Type')), hasLength(1));
    });

    demoTest('keeps the turn-into submenu inside the viewport', (tester) async {
      final demo = await pumpDemo(tester, surface: const Size(1280, 600));
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      final line = demo.textBlockContaining('Can we move');
      scrollable.position.jumpTo(line.localToGlobal(Offset.zero).dy + scrollable.position.pixels - 450);
      await demo.settle();
      await demo.openGrip('Can we move');
      final gesture = await demo.hover(tester.getCenter(find.byKey(FotionKeys.blockAction('turnInto'))));
      await demo.settle();
      final box = tester.getRect(find.byKey(FotionKeys.blockSubmenu));
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.bottom, lessThanOrEqualTo(600));
      await gesture.removePointer();
    });

    demoTest('aligns task checkboxes with the first text line', (tester) async {
      final demo = await pumpDemo(tester);
      final item = demo.controller.nodes.findNodes('taskItem')[1];
      final checkbox = tester.getRect(find.byKey(FotionKeys.checkbox(item.node.attrs['id'] as String)));
      final paragraph = demo.view.registry.frameAt(item.position + 1)!.globalRect;
      expect((checkbox.center.dy - (paragraph.top + 3 + 12)).abs(), lessThanOrEqualTo(1.5));
    });

    demoTest('keeps menus working after switching the locale', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.update(DemoHarness.build(demo.demo, value: demo.controller.getJson(), locale: FotionLocale.pl));
      await demo.selectText('formatting');
      expect(find.byKey(FotionKeys.bubbleMenu), findsOneWidget);
      expect(find.descendant(of: find.byKey(FotionKeys.bubbleMenu), matching: find.text('Link')), findsOneWidget);
    });
  });

  demoTest('aligns the speaker role chip with the block edge and text line', (tester) async {
    final demo = await pumpDemo(tester);
    final role = tester.getRect(find.byKey(const ValueKey('demo-role')));
    final text = demo.textBlockContaining('Can we move');
    final textTop = text.localToGlobal(Offset.zero).dy;
    final paragraph = demo.view.registry.frameAt(demo.textBlockContaining('Type').position)!.globalRect;
    expect((role.left - paragraph.left).abs(), lessThanOrEqualTo(1));
    expect((role.center.dy - (textTop + 12)).abs(), lessThanOrEqualTo(1));
  });

  group('callout icon', () {
    demoTest('picks an emoji by search, remembers it as recent and closes on escape', (tester) async {
      final demo = await pumpDemo(tester);
      final id = demo.controller.nodes.findNodes('callout').first.node.attrs['id'] as String;
      String icon() => '${demo.controller.nodes.findNodeById(id)!.node.attrs['icon']}';
      await demo.tapKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      final search = find.descendant(of: find.byKey(FotionKeys.emojiSearch), matching: find.byType(EditableText));
      await tester.enterText(search, 'rocket');
      await demo.settle();
      final picker = tester.state<FotionEmojiPickerState>(find.byType(FotionEmojiPicker));
      expect(picker.sections.first.emojis.first.emoji, '🚀');
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(icon(), '🚀');
      expect(find.byKey(FotionKeys.emojiPicker), findsNothing);
      await demo.tapKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      final reopened = tester.state<FotionEmojiPickerState>(find.byType(FotionEmojiPicker));
      expect(reopened.sections.first.category, EmojiCategory.recent);
      expect(reopened.sections.first.emojis.first.emoji, '🚀');
      await demo.tapKey(FotionKeys.emojiTab('food'));
      await tester.scrollUntilVisible(find.byKey(FotionKeys.emoji('grapes')), 100, scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first);
      await demo.tapKey(FotionKeys.emoji('grapes'));
      await demo.settle();
      expect(icon(), '🍇');
      await demo.tapKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(FotionKeys.emojiPicker), findsNothing);
    });

    demoTest('searches emoji names in the editor locale', (tester) async {
      final demo = await pumpDemo(tester, locale: FotionLocale.pl);
      final id = demo.controller.nodes.findNodes('callout').first.node.attrs['id'] as String;
      await demo.tapKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.emojiSearch), matching: find.text('Szukaj emoji…')), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byKey(FotionKeys.emojiSearch), matching: find.byType(EditableText)), 'rakieta');
      await demo.settle();
      expect(tester.state<FotionEmojiPickerState>(find.byType(FotionEmojiPicker)).sections.first.emojis.first.emoji, '🚀');
    });
  });
}
