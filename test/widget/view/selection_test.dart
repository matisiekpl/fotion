import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/render.dart';

import '../support.dart';

Map<String, Object?> paragraph(String text) => {
      'type': 'paragraph',
      'content': [
        {'type': 'text', 'text': text},
      ],
    };

final Map<String, Object?> mixed = {
  'type': 'doc',
  'content': [
    paragraph('alpha'),
    {
      'type': 'callout',
      'attrs': {'id': 'callout', 'icon': '💡', 'color': 'blue'},
      'content': [paragraph('inside')],
    },
    {
      'type': 'bulletList',
      'content': [
        {
          'type': 'listItem',
          'content': [paragraph('one')],
        },
        {
          'type': 'listItem',
          'content': [paragraph('two')],
        },
      ],
    },
    paragraph('omega'),
  ],
};

RenderBlockFrame frameOf(WidgetTester tester, String id) {
  return tester.renderObject<RenderBlockFrame>(find.descendant(of: find.byKey(FotionKeys.block(id)), matching: find.byType(BlockFrame)).first);
}

void main() {
  group('mouse selection', () {
    testWidgets('drag across blocks highlights whole blocks', (tester) async {
      final harness = await pumpEditor(tester, value: mixed);
      await harness.dragSelect('alpha', 'two');
      final state = harness.editor.state;
      expect(BlockSelection.spansBlocks(state), isTrue);
      expect(harness.view.rootClasses, contains(BlockSelection.contentClass));
      expect(BlockSelection.selectedBlocks(state).map((block) => block.node.type.name).toList(), ['paragraph', 'callout', 'listItem', 'listItem']);
      expect(frameOf(tester, 'callout').highlight, FotionThemeData.light.blockSelection);
      final insideId = state.doc.child(1).firstChild!.attrs['id'] as String;
      expect(frameOf(tester, insideId).highlight, isNull);
    });

    testWidgets('keeps a text selection inside one block', (tester) async {
      final harness = await pumpEditor(tester, value: mixed);
      await harness.dragSelect('omega', 'omega', toOffset: 3);
      expect(harness.editor.state.selection.empty, isFalse);
      expect(BlockSelection.spansBlocks(harness.editor.state), isFalse);
      expect(harness.view.rootClasses, isNot(contains(BlockSelection.contentClass)));
    });

    testWidgets('shift click extends the selection', (tester) async {
      final harness = await pumpEditor(tester, value: mixed);
      await harness.tapText('alpha', offset: 1);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await harness.tapText('omega', offset: 2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      final selection = harness.editor.state.selection;
      expect([selection.anchor, selection.head], [harness.positionOf('alpha', 1), harness.positionOf('omega', 2)]);
    });

    testWidgets('double click selects a word and triple click the block', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello brave world']));
      final point = harness.offsetOf('brave', offset: 2);
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump();
      var selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'brave');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump();
      selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'hello brave world');
    });
  });

  group('atoms', () {
    for (final id in ['b-30', 'b-31', 'b-34', 'b-35']) {
      testWidgets('tapping block $id selects it', (tester) async {
        final harness = await pumpEditor(tester, value: FotionTester.fixture());
        await tester.tapAt(tester.getCenter(find.byKey(FotionKeys.block(id))) + const Offset(-40, 0), kind: PointerDeviceKind.mouse);
        await tester.pump();
        final selection = harness.editor.state.selection;
        expect(selection, isA<pm.NodeSelection>());
        expect(selection.from, harness.controller.nodes.findNodeById(id)!.position);
        final selected = BlockSelection.selectedBlocks(harness.editor.state);
        expect(selected.length, 1);
        expect(harness.view.rootClasses, contains(BlockSelection.contentClass));
      });
    }

    testWidgets('double tapping a file downloads it', (tester) async {
      FotionTester.launched.clear();
      await pumpEditor(tester, value: FotionTester.fixture());
      final point = tester.getCenter(find.text('report.pdf'));
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(FotionTester.launched, ['https://example.com/report.pdf']);
    });

    testWidgets('dragging the right image handle changes the width attribute', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.fixture());
      final image = harness.controller.nodes.findNodeById('b-30')!;
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.NodeSelection.create(harness.editor.state.doc, image.position)));
      await tester.pump();
      final handle = find.byKey(FotionKeys.resizeHandle('right'));
      final gesture = await tester.startGesture(tester.getCenter(handle), kind: PointerDeviceKind.mouse);
      for (var step = 1; step <= 4; step++) {
        await gesture.moveBy(const Offset(-20, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
      final attrs = harness.controller.nodes.findNodeById('b-30')!.node.attrs;
      expect(attrs['width'], 560);
      expect(attrs['height'], 420);
      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.nodes.findNodeById('b-30')!.node.attrs['width'], 640);
    });
  });

  group('touch', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('double tap selects a word and shows handles on ${platform.name}', (tester) async {
        await withPlatform(platform, () async {
          final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello brave world']));
          final point = harness.offsetOf('brave', offset: 2);
          await tester.tapAt(point, kind: PointerDeviceKind.touch);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tapAt(point, kind: PointerDeviceKind.touch);
          await tester.pump();
          await tester.pump();
          final selection = harness.editor.state.selection;
          expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'brave');
          expect(find.byKey(FotionKeys.selectionHandleStart), findsOneWidget);
          expect(find.byKey(FotionKeys.selectionHandleEnd), findsOneWidget);
          final handle = await tester.startGesture(tester.getCenter(find.byKey(FotionKeys.selectionHandleEnd)), kind: PointerDeviceKind.touch);
          await handle.moveTo(harness.offsetOf('world', offset: 5) + const Offset(0, 12));
          await handle.up();
          await tester.pump();
          final extended = harness.editor.state.selection;
          expect(harness.editor.state.doc.textBetween(extended.from, extended.to), 'brave world');
          await tester.pumpWidget(const SizedBox());
        });
      });
    }

    testWidgets('long press selects a word and calls the hook', (tester) async {
      final presses = <FotionLongPress>[];
      await withPlatform(TargetPlatform.android, () async {
        final harness = await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['hello brave world']), services: FotionTester.services, hooks: FotionViewHooks(onLongPress: presses.add)));
        await tester.longPressAt(harness.offsetOf('brave', offset: 2));
        await tester.pump();
        final selection = harness.editor.state.selection;
        expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'brave');
        expect(presses.single.position, inInclusiveRange(harness.positionOf('brave', 0), harness.positionOf('brave')));
        await tester.pumpWidget(const SizedBox());
      });
    });
  });
}
