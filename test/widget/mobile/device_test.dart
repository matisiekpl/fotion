import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/menus/emoji.dart';
import 'package:fotion/src/menus/input.dart';
import 'package:fotion/src/menus/mobile.dart';
import 'package:fotion/src/view/editor_view.dart';
import 'package:fotion/src/view/overlay.dart';

import '../support.dart';
import '../support_demo.dart';
import 'mobile_support.dart';

class KeyboardProbe {
  static String appearance(WidgetTester tester) {
    final call = tester.testTextInput.log.lastWhere((call) => call.method == 'TextInput.setClient');
    return '${((call.arguments as List)[1] as Map)['keyboardAppearance']}';
  }

  static bool focused(WidgetTester tester, Key key) => tester.widget<EditableText>(find.descendant(of: find.byKey(key), matching: find.byType(EditableText))).focusNode.hasFocus;
}

class DatedDocument {
  static Map<String, Object?> value() => {
    'type': 'doc',
    'content': [
      DemoContent.paragraph([
        DemoContent.text('Due '),
        {
          'type': 'date',
          'attrs': {'date': '2026-11-28'},
        },
      ]),
    ],
  };

  static Future<EditorHarness> open(WidgetTester tester, {Size surface = phone, EdgeInsets padding = EdgeInsets.zero}) async {
    final harness = await pumpEditor(tester, value: value(), surface: surface, padding: padding);
    final chip = find.byKey(FotionKeys.dateChip(harness.controller.nodes.findNodes('date').single.position));
    await harness.click(tester.getCenter(chip), kind: EditorViewState.touchPlatform ? PointerDeviceKind.touch : PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    return harness;
  }

  static Finder get surface => find.ancestor(of: find.byKey(FotionKeys.datePicker), matching: find.byType(MenuSurface));

  static Finder get decoration => find.descendant(of: surface, matching: find.byType(DecoratedBox)).first;
}

void main() {
  group('selection handles', () {
    mobileTest('are styled per platform with a 44 wide touch target', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello brave world', 'second line']), surface: phone);
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      final line = harness.view.coordsAtPos(harness.editor.state.selection.from)!;
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      for (final (key, start) in [(FotionKeys.selectionHandleStart, true), (FotionKeys.selectionHandleEnd, false)]) {
        final rect = tester.getRect(find.byKey(key));
        expect(rect.width, SelectionHandle.touchSize);
        final paint = find.descendant(of: find.byKey(key), matching: find.byType(CustomPaint));
        final painter = tester.widget<CustomPaint>(paint).painter! as SelectionHandlePainter;
        expect(painter.apple, ios);
        expect(painter.lineHeight, closeTo(line.height, 0.01));
        expect(rect.top, closeTo(line.top - painter.offsetTop, 0.01));
        if (ios) {
          final knob = start ? painter.offsetTop - 4 : painter.offsetTop + painter.lineHeight + 4;
          expect(
            paint,
            paints
              ..rect(rect: Rect.fromLTWH(21, painter.offsetTop, 2, painter.lineHeight))
              ..circle(x: 22, y: knob, radius: 5),
          );
        } else {
          expect(painter.offsetTop, 0);
          expect(
            paint,
            paints
              ..circle(x: start ? 11 : 33, y: painter.lineHeight + 11, radius: 11)
              ..rect(rect: Rect.fromLTWH(start ? 11 : 22, painter.lineHeight, 11, 11)),
          );
        }
      }
    });

    mobileTest('dragging a handle keeps the offset of the finger', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello brave world', 'second line']), surface: phone);
      await harness.doubleTouch(harness.offsetOf('brave', offset: 2));
      final before = harness.editor.state.selection;
      final handle = tester.getRect(find.byKey(FotionKeys.selectionHandleEnd));
      final gesture = await tester.startGesture(handle.bottomCenter - const Offset(0, 3));
      await gesture.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(harness.editor.state.selection.eq(before), isTrue);
      await gesture.moveBy(Offset(harness.offsetOf('world', offset: 5).dx - handle.center.dx - 2, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'brave world');
    });
  });

  group('floating menus', () {
    mobileTest('a portal built in the same frame as a document change measures its anchor after layout', (tester) async {
      final probe = FotionBlock(
        name: 'caretProbe',
        widgetBuilder: (context, block) => FloatingPortal(
          anchor: () {
            final view = EditorViewScope.maybeOf(context)!;
            return view.coordsAtPos(view.editor.state.selection.head);
          },
          builder: (context) => const SizedBox(key: ValueKey('probe-popup'), width: 10, height: 10),
        ),
      );
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: {
            'type': 'doc',
            'content': [
              DemoContent.paragraph([DemoContent.text('hello')]),
              {'type': 'caretProbe'},
            ],
          },
          blocks: [probe],
          services: FotionTester.services,
        ),
        surface: phone,
      );
      await harness.touchText('hello', offset: 5);
      await harness.typeText('/');
      expect(tester.takeException(), isNull);
      await tester.pump();
      final caret = harness.view.coordsAtPos(harness.editor.state.selection.head)!;
      expect(tester.getRect(find.byKey(const ValueKey('probe-popup'))).topLeft, offsetMoreOrLessEquals(caret.bottomLeft + const Offset(0, 4), epsilon: 0.5));
    });

    mobileTest('the slash menu flips above the caret inside the safe area and the toolbar strip', (tester) async {
      final demo = await pumpPhone(tester, viewInsets: const EdgeInsets.only(bottom: 300), padding: const EdgeInsets.only(top: 47));
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('/');
      await demo.settle();
      final menu = tester.getRect(find.byKey(FotionKeys.slashMenu));
      expect(menu.bottom, lessThanOrEqualTo(demo.view.coordsAtPos(demo.editor.state.selection.head)!.top));
      expect(menu.top, greaterThanOrEqualTo(47 + 8));
      expect(menu.bottom, lessThanOrEqualTo(phone.height - 300 - KeyboardToolbar.reservedHeight));
    });

    mobileTest('the slash menu opened near the top stops above the toolbar strip', (tester) async {
      final demo = await pumpPhone(tester, viewInsets: const EdgeInsets.only(bottom: 300), padding: const EdgeInsets.only(top: 47));
      await demo.touchText('Weekly sync', offset: 11);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('/');
      await demo.settle();
      final menu = tester.getRect(find.byKey(FotionKeys.slashMenu));
      expect(menu.top, greaterThanOrEqualTo(demo.view.coordsAtPos(demo.editor.state.selection.head)!.bottom));
      expect(menu.bottom, lessThanOrEqualTo(phone.height - 300 - KeyboardToolbar.reservedHeight));
    });

    mobileTest('the slash menu has no footer on touch', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('/');
      await demo.settle();
      expect(find.byKey(FotionKeys.slashMenu), findsOneWidget);
      expect(find.byKey(FotionKeys.slashFooter), findsNothing);
    });

    demoTest('the slash menu shows its footer on desktop', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/');
      await demo.settle();
      expect(find.byKey(FotionKeys.slashFooter), findsOneWidget);
    });
  });

  group('keyboard', () {
    mobileTest('the hide keyboard button unfocuses the editor and closes the input', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      expect(demo.view.input.attached, isTrue);
      await demo.touchKey(FotionKeys.toolbarButton('hideKeyboard'));
      await demo.settle();
      expect(demo.view.focusNode.hasFocus, isFalse);
      expect(demo.view.input.attached, isFalse);
      expect(tester.testTextInput.hasAnyClients, isFalse);
      expect(demo.toolbarVisible, isFalse);
    });

    mobileTest('the editor keyboard follows the theme', (tester) async {
      for (final (mode, appearance) in [(FotionThemeMode.dark, 'Brightness.dark'), (FotionThemeMode.light, 'Brightness.light')]) {
        await tester.pumpWidget(const SizedBox());
        tester.testTextInput.log.clear();
        final harness = await pumpEditor(
          tester,
          widget: FotionEditor(value: FotionTester.paragraphs(['hello']), theme: mode, services: FotionTester.services),
          surface: phone,
        );
        await harness.touchText('hello', offset: 2);
        expect(KeyboardProbe.appearance(tester), appearance);
      }
    });

    testWidgets('the menu input keyboard follows the theme', (tester) async {
      for (final (data, appearance) in [(FotionThemeData.dark, 'Brightness.dark'), (FotionThemeData.light, 'Brightness.light')]) {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: FotionTheme(
              key: UniqueKey(),
              data: data,
              child: MenuInput(controller: controller),
            ),
          ),
        );
        tester.testTextInput.log.clear();
        await tester.showKeyboard(find.byType(EditableText));
        expect(KeyboardProbe.appearance(tester), appearance);
      }
    });

    mobileTest('opening the person popover blurs the editor', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      expect(demo.toolbarVisible, isTrue);
      await demo.touch(tester.getCenter(find.byType(DemoPersonChip).first));
      expect(find.byKey(const ValueKey('person-popover')), findsOneWidget);
      expect(demo.view.focusNode.hasFocus, isFalse);
      expect(demo.toolbarVisible, isFalse);
    });
  });

  group('pickers', () {
    mobileTest('the emoji picker releases the keyboard and picking does not refocus the editor', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      final id = demo.controller.nodes.findNodes('callout').single.node.attrs['id'] as String;
      await demo.touchKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      expect(demo.view.focusNode.hasFocus, isFalse);
      expect(KeyboardProbe.focused(tester, FotionKeys.emojiSearch), isFalse);
      await demo.touchKey(FotionKeys.emoji('grinning face'));
      await demo.settle();
      expect(demo.controller.nodes.findNodes('callout').single.node.attrs['icon'], '😀');
      expect(find.byKey(FotionKeys.emojiPicker), findsNothing);
      expect(demo.view.focusNode.hasFocus, isFalse);
      expect(demo.toolbarVisible, isFalse);
    });

    mobileTest('the date picker releases the keyboard', (tester) async {
      final harness = await pumpEditor(tester, value: DatedDocument.value(), surface: phone);
      await harness.touchText('Due', offset: 2);
      expect(harness.view.focusNode.hasFocus, isTrue);
      await harness.touchKey(FotionKeys.dateChip(harness.controller.nodes.findNodes('date').single.position));
      expect(find.byKey(FotionKeys.datePicker), findsOneWidget);
      expect(harness.view.focusNode.hasFocus, isFalse);
    });

    mobileTest('the block menu releases the keyboard and does not focus its search', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 3);
      await demo.touchKey(FotionKeys.toolbarButton('blockActions'));
      await demo.touchKey(FotionKeys.toolbarButton('more'));
      await demo.settle();
      expect(find.byKey(FotionKeys.blockMenu), findsOneWidget);
      expect(demo.view.focusNode.hasFocus, isFalse);
      expect(KeyboardProbe.focused(tester, FotionKeys.blockMenuSearch), isFalse);
    });

    demoTest('the emoji and block menu searches are focused on desktop', (tester) async {
      final demo = await pumpDemo(tester);
      final id = demo.controller.nodes.findNodes('callout').single.node.attrs['id'] as String;
      await demo.tapKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      expect(KeyboardProbe.focused(tester, FotionKeys.emojiSearch), isTrue);
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      await demo.hoverBlock('Owner');
      await demo.tapKey(FotionKeys.handleGrip);
      await demo.settle();
      expect(KeyboardProbe.focused(tester, FotionKeys.blockMenuSearch), isTrue);
    });
  });

  group('sheets', () {
    mobileTest('reach the screen bottom, dim the page, show a grabber and dismiss from the barrier', (tester) async {
      final harness = await DatedDocument.open(tester, padding: const EdgeInsets.only(top: 47, bottom: 34));
      final surface = tester.getRect(DatedDocument.decoration);
      expect(surface.bottom, phone.height);
      expect(tester.getRect(find.byKey(FotionKeys.datePicker)).bottom, lessThanOrEqualTo(phone.height - 34));
      final grabber = find.descendant(
        of: DatedDocument.surface,
        matching: find.byWidgetPredicate((widget) => widget is Container && widget.constraints == const BoxConstraints.tightFor(width: 36, height: 5)),
      );
      expect(grabber, findsOneWidget);
      final barrier = find.byWidgetPredicate((widget) => widget is ColoredBox && widget.color == const Color(0x4D000000));
      expect(barrier, findsOneWidget);
      await harness.touch(Offset(phone.width - 10, surface.top - 10));
      expect(find.byKey(FotionKeys.datePicker), findsNothing);
      expect(barrier, findsNothing);
    });

    mobileTest('grow up to the top safe area minus 12', (tester) async {
      await DatedDocument.open(tester, surface: const Size(390, 600), padding: const EdgeInsets.only(top: 47, bottom: 34));
      expect(tester.getRect(DatedDocument.surface).top, closeTo(47 + 12, 0.01));
      expect(tester.takeException(), isNull);
    });

    mobileTest('the keyboard toolbar sheet has no barrier', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      expect(demo.toolbarVisible, isTrue);
      expect(find.byWidgetPredicate((widget) => widget is ColoredBox && widget.color == const Color(0x4D000000)), findsNothing);
    });
  });

  group('date sheet', () {
    mobileTest('shows the title, large cells and switch, and scrolls without overflow', (tester) async {
      await DatedDocument.open(tester, surface: const Size(390, 700), padding: const EdgeInsets.only(top: 47, bottom: 34));
      expect(tester.takeException(), isNull);
      expect(find.descendant(of: DatedDocument.surface, matching: find.text(const FotionLabels.of(FotionLocale.en)[LabelKey.dateGroup])), findsOneWidget);
      expect(tester.getSize(find.byKey(FotionKeys.dateCell('2026-11-28'))).height, 42);
      expect(tester.getSize(find.byKey(FotionKeys.dateTimeSwitch)), const Size(51, 31));
      final scrollable = find.ancestor(of: find.byKey(FotionKeys.datePicker), matching: find.byType(Scrollable)).first;
      expect(tester.state<ScrollableState>(scrollable).position.maxScrollExtent, greaterThan(0));
      await tester.scrollUntilVisible(find.byKey(FotionKeys.dateClear), 100, scrollable: scrollable);
      expect(tester.getRect(find.byKey(FotionKeys.dateClear)).bottom, lessThanOrEqualTo(700 - 34));
      expect(tester.takeException(), isNull);
    });

    demoTest('keeps the 252 wide popover on desktop', (tester) async {
      await DatedDocument.open(tester, surface: const Size(1000, 800));
      expect(tester.getSize(find.byKey(FotionKeys.datePicker)).width, 252);
      expect(tester.getSize(find.byKey(FotionKeys.dateCell('2026-11-28'))).height, 32);
      expect(tester.getSize(find.byKey(FotionKeys.dateTimeSwitch)), const Size(30, 18));
      expect(find.descendant(of: DatedDocument.surface, matching: find.text(const FotionLabels.of(FotionLocale.en)[LabelKey.dateGroup])), findsNothing);
    });
  });

  group('emoji sheet', () {
    mobileTest('uses large cells, a filled search field and tabs that fit', (tester) async {
      final demo = await pumpPhone(tester);
      final id = demo.controller.nodes.findNodes('callout').single.node.attrs['id'] as String;
      await demo.touchKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(FotionKeys.emoji('grinning face'))).height, 50);
      final search = tester.widget<MenuInput>(find.byKey(FotionKeys.emojiSearch));
      expect(search.filled, isTrue);
      expect(search.icon, FotionIcons.search);
      expect(find.descendant(of: find.byKey(FotionKeys.emojiSearch), matching: find.byType(FotionIcon)), findsOneWidget);
      for (final category in ['people', 'nature', 'food', 'activity', 'travel', 'objects', 'symbols', 'flags']) {
        final tab = find.byKey(FotionKeys.emojiTab(category));
        expect(find.ancestor(of: tab, matching: find.byType(Expanded)), findsWidgets);
        expect(demo.inside(tab), isTrue, reason: category);
      }
    });

    mobileTest('a tab scrolls its section title to the top', (tester) async {
      final demo = await pumpPhone(tester);
      final id = demo.controller.nodes.findNodes('callout').single.node.attrs['id'] as String;
      await demo.touchKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      final top = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      for (final category in ['food', 'travel', 'nature']) {
        await demo.touchKey(FotionKeys.emojiTab(category));
        await demo.settle();
        expect(
          tester.getTopLeft(find.descendant(of: find.byKey(FotionKeys.emojiSection(category)), matching: find.byType(SizedBox)).first).dy,
          closeTo(top, 1),
          reason: category,
        );
        expect(tester.state<FotionEmojiPickerState>(find.byType(FotionEmojiPicker)).active.name, category);
      }
    });
  });

  group('inline field', () {
    mobileTest('has no keyboard toolbar and no accessory inset', (tester) async {
      final (fields, harness) = await pumpFields(tester, surface: phone);
      final note = FieldHarness(tester, harness.widget, 'note');
      await note.touch(tester.getRect(find.descendant(of: note.field, matching: find.byType(EditorView))).centerLeft + const Offset(20, 0));
      expect(note.view.focusNode.hasPrimaryFocus, isTrue);
      expect(note.toolbarVisible, isFalse);
      expect(note.view.widget.keyboardAccessory, isFalse);
      expect(note.view.obscuredBottom, 0);
    });

    mobileTest('a dates only field never shows the keyboard and opens the date sheet', (tester) async {
      final (fields, harness) = await pumpFields(tester, surface: phone);
      final due = FieldHarness(tester, harness.widget, 'due');
      tester.testTextInput.log.clear();
      await due.touch(tester.getRect(find.descendant(of: due.field, matching: find.byType(EditorView))).centerLeft + const Offset(20, 0));
      expect(due.view.widget.softKeyboard, isFalse);
      expect(tester.testTextInput.log.map((call) => call.method), isNot(contains('TextInput.show')));
      expect(tester.widget<MenuSurface>(DatedDocument.surface).sheet, isTrue);
      expect(tester.getRect(DatedDocument.surface).width, phone.width);
      expect(tester.getRect(DatedDocument.decoration).bottom, phone.height);
    });
  });

  group('toolbar', () {
    mobileTest('the color button in color mode returns to format mode with the keyboard hidden', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      await demo.touchKey(FotionKeys.toolbarButton('format'));
      await demo.touchKey(FotionKeys.toolbarButton('color'));
      expect(find.byKey(FotionKeys.colorOption('text', 'blue')), findsOneWidget);
      await demo.touchKey(FotionKeys.toolbarButton('color'));
      expect(find.byKey(FotionKeys.colorOption('text', 'blue')), findsNothing);
      expect(find.byKey(FotionKeys.command('heading2')), findsOneWidget);
      expect(find.byKey(FotionKeys.toolbarButton('bold')), findsOneWidget);
      expect(find.byKey(FotionKeys.toolbarButton('slash')), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(demo.view.keyboardSuppressed.value, isTrue);
    });

    mobileTest('opening the insert panel keeps a caret that already fits above it in place', (tester) async {
      final demo = await pumpPhone(tester, viewInsets: const EdgeInsets.only(bottom: 300));
      await demo.touchText('Owner', offset: 2);
      final before = demo.view.coordsAtPos(demo.editor.state.selection.head)!.top;
      await demo.touchKey(FotionKeys.toolbarButton('slash'));
      await demo.settle();
      expect(find.byKey(FotionKeys.toolbarPanel), findsOneWidget);
      expect(demo.view.obscuredBottom, demo.view.accessoryExtent.value);
      expect(demo.view.coordsAtPos(demo.editor.state.selection.head)!.top, closeTo(before, 1));
    });
  });
}
