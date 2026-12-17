import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/state/gap_cursor.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/blocks.dart';
import 'package:fotion/src/view/input.dart';
import 'package:fotion/src/view/render.dart';

import '../support.dart';

Map<String, Object?> paragraph(String text) => (FotionTester.paragraphs([text])['content'] as List).first as Map<String, Object?>;

Map<String, Object?> linked = {
  'type': 'doc',
  'content': [
    {
      'type': 'paragraph',
      'content': [
        {'type': 'text', 'text': 'see '},
        {
          'type': 'text',
          'text': 'example',
          'marks': [
            {
              'type': 'link',
              'attrs': {'href': 'https://example.com', 'title': null},
            },
          ],
        },
        {'type': 'text', 'text': ' now'},
      ],
    },
  ],
};

void main() {
  group('clipboard', () {
    testWidgets('copies the selection as html and text and pastes it back', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello', 'world']));
      await harness.focus();
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1, 6)));
      await tester.pump();
      await harness.modKey(LogicalKeyboardKey.keyC);
      expect(FotionTester.clipboard.text, 'hello');
      expect(FotionTester.clipboard.html, contains('<p'));
      harness.placeCursor('world');
      await tester.pump();
      await harness.modKey(LogicalKeyboardKey.keyV);
      await tester.pump();
      expect(harness.texts, ['hello', 'worldhello']);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1, 6)));
      await harness.modKey(LogicalKeyboardKey.keyX);
      expect(harness.texts, ['', 'worldhello']);
    });
  });

  group('links', () {
    testWidgets('editable clicks call the host first and only place the caret', (tester) async {
      FotionTester.launched.clear();
      final clicks = <String>[];
      final harness = await pumpEditor(tester, widget: FotionEditor(value: linked, services: FotionTester.services, onLinkClick: (href, preventDefault) => clicks.add(href)));
      await harness.tapText('example', offset: 3);
      expect(clicks, ['https://example.com']);
      expect(FotionTester.launched, isEmpty);
      expect(harness.editor.state.selection.head, harness.positionOf('example', 3));
    });

    testWidgets('read-only clicks open the link unless the host prevents it', (tester) async {
      FotionTester.launched.clear();
      var prevent = false;
      final harness = await pumpEditor(tester, widget: FotionEditor(value: linked, editable: false, services: FotionTester.services, onLinkClick: (href, preventDefault) => prevent ? preventDefault() : null));
      await harness.tapText('example', offset: 3);
      expect(FotionTester.launched, ['https://example.com']);
      prevent = true;
      await harness.tapText('example', offset: 3);
      expect(FotionTester.launched, ['https://example.com']);
    });

    testWidgets('modifier clicks open the link while editing', (tester) async {
      FotionTester.launched.clear();
      final harness = await pumpEditor(tester, value: linked);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await harness.tapText('example', offset: 3);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(FotionTester.launched, ['https://example.com']);
    });
  });

  group('cursors', () {
    testWidgets('renders the gap cursor between atoms', (tester) async {
      final harness = await pumpEditor(tester, value: {
        'type': 'doc',
        'content': [
          {'type': 'horizontalRule'},
          {'type': 'horizontalRule'},
          paragraph('end'),
        ],
      });
      await harness.focus();
      final document = harness.editor.state.doc;
      final position = document.firstChild!.nodeSize;
      expect(GapCursor.valid(document.resolve(position)), isTrue);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(GapCursor(document.resolve(position))));
      await tester.pump();
      expect(find.byKey(FotionKeys.gapCursor), findsOneWidget);
    });

    testWidgets('arrows skip a divider between text blocks', (tester) async {
      final harness = await pumpEditor(tester, value: {
        'type': 'doc',
        'content': [
          paragraph('above'),
          {'type': 'horizontalRule'},
          paragraph('below'),
        ],
      });
      await harness.tapText('above', offset: 5);
      await harness.pressKey(LogicalKeyboardKey.arrowDown);
      expect(harness.editor.state.selection, isA<pm.TextSelection>());
      expect(harness.editor.state.selection.resolvedHead.parent.textContent, 'below');
      await harness.pressKey(LogicalKeyboardKey.arrowUp);
      expect(harness.editor.state.selection.resolvedHead.parent.textContent, 'above');
    });

    testWidgets('shows the empty slash query hint', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['']));
      await harness.focus();
      await harness.typeText('/');
      await tester.pump();
      expect(find.byKey(FotionKeys.queryHint), findsOneWidget);
      expect(find.text('Type to search'), findsOneWidget);
      await harness.typeText('h');
      await tester.pump();
      expect(find.byKey(FotionKeys.queryHint), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('mirrors the block without a sentinel on desktop', (tester) async {
      await withPlatform(TargetPlatform.macOS, () async {
        final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['desk']));
        await harness.tapText('desk', offset: 2);
        expect(EditorTextInput.sentinel, '');
        expect(harness.view.input.value.text, 'desk');
        await tester.pumpWidget(const SizedBox());
      });
    });
  });

  group('block moves', () {
    testWidgets('alt shift arrow moves a block with a flip animation and keeps the caret', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['a', 'b', 'c']));
      await harness.tapText('a', offset: 1);
      await harness.pressKey(LogicalKeyboardKey.arrowDown, alt: true, shift: true);
      expect(harness.texts, ['b', 'a', 'c']);
      expect(harness.view.flip.active, isTrue);
      expect(harness.view.flip.moving, isNotEmpty);
      await tester.pump(const Duration(milliseconds: 250));
      expect(harness.view.flip.active, isFalse);
      await harness.typeText('!');
      expect(harness.texts, ['b', 'a!', 'c']);
    });

    testWidgets('drags a block to a new position with a drop cursor', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['a', 'b', 'c']));
      expect(harness.view.startBlockDrag(0), isTrue);
      final target = harness.offsetOf('c', offset: 1) + const Offset(0, 6);
      harness.view.updateBlockDrag(target);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.dropCursor), findsOneWidget);
      expect(harness.view.endBlockDrag(target), isTrue);
      await tester.pump();
      await tester.pump();
      expect(harness.texts, ['b', 'c', 'a']);
      expect(find.byKey(FotionKeys.dropCursor), findsNothing);
      harness.controller.undo();
      await tester.pump(const Duration(milliseconds: 250));
      expect(harness.texts, ['a', 'b', 'c']);
    });

    testWidgets('reports the hovered block for the handle and its rect', (tester) async {
      final harness = await pumpEditor(tester, value: {
        'type': 'doc',
        'content': [
          paragraph('alpha'),
          {
            'type': 'bulletList',
            'content': [
              {
                'type': 'listItem',
                'content': [paragraph('one')],
              },
            ],
          },
        ],
      });
      final gesture = await harness.hover(harness.offsetOf('one', offset: 1));
      addTearDown(gesture.removePointer);
      expect(harness.view.hover.value, isNotNull);
      final hovered = harness.view.blockAt(harness.view.hover.value!)!;
      expect(hovered.node.type.name, 'listItem');
      expect(hovered.rect.height, greaterThan(0));
      expect(harness.view.blockRects.length, greaterThan(3));
    });
  });

  group('scrolling', () {
    testWidgets('scrolls the selection into view', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs([for (var index = 0; index < 60; index++) 'line $index']), surface: const Size(800, 400));
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.pixels, 0);
      harness.controller.focus(harness.positionOf('line 59'));
      await tester.pump();
      await tester.pump();
      expect(scrollable.position.pixels, greaterThan(0));
    });
  });

  group('custom block wrappers', () {
    testWidgets('exposes block classes for sticky blocks', (tester) async {
      final banner = FotionBlock(name: 'banner', sticky: BlockSticky.top, widgetBuilder: (context, block) => const SizedBox(height: 30, child: Text('Banner')));
      await pumpEditor(tester, widget: FotionEditor(
        value: {
          'type': 'doc',
          'content': [
            {'type': 'banner'},
            paragraph('text'),
          ],
        },
        blocks: [banner],
        services: FotionTester.services,
      ));
      final wrapper = tester.widget<FotionBlockWrapper>(find.byType(FotionBlockWrapper));
      expect(wrapper.classes, containsAll(['votion-block', 'votion-block--banner', 'votion-sticky', 'votion-sticky--top']));
      expect(find.byType(StickyBlock), findsOneWidget);
      expect(tester.renderObject(find.byType(StickyBlock)), isA<RenderStickyBlock>());
    });

    testWidgets('selecting a custom atom marks its wrapper selected', (tester) async {
      final card = FotionBlock(name: 'card', widgetBuilder: (context, block) => SizedBox(height: 40, child: Text('card:${block.selected}')));
      final harness = await pumpEditor(tester, widget: FotionEditor(
        value: {
          'type': 'doc',
          'content': [
            paragraph('before'),
            {'type': 'card'},
            paragraph('after'),
          ],
        },
        blocks: [card],
        services: FotionTester.services,
      ));
      await tester.tapAt(tester.getCenter(find.text('card:false')), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(harness.editor.state.selection, isA<pm.NodeSelection>());
      expect(find.text('card:true'), findsOneWidget);
      expect(tester.widget<FotionBlockWrapper>(find.byType(FotionBlockWrapper)).classes, contains('votion-block--selected'));
    });
  });

  group('hooks', () {
    testWidgets('callout icon and date chip report their block and anchor', (tester) async {
      final callouts = <FotionBlockController>[];
      final dates = <FotionBlockController>[];
      await pumpEditor(
        tester,
        widget: FotionEditor(
          value: FotionTester.fixture(),
          services: FotionTester.services,
          today: FotionTester.today,
          hooks: FotionViewHooks(onCalloutIcon: (block, anchor) => callouts.add(block), onDateChip: (block, anchor) => dates.add(block)),
        ),
      );
      await tester.tap(find.byKey(FotionKeys.calloutIcon('b-26')));
      await tester.pump();
      expect(callouts.single.attrs['icon'], '⚠️');
      callouts.single.update({'icon': '🚀'});
      await tester.pump();
      expect(find.text('🚀'), findsOneWidget);
      await tester.tap(find.text('@Jan 10, 2027', findRichText: true));
      await tester.pump();
      expect(dates.single.attrs['date'], '2027-01-10');
    });

    testWidgets('a pending upload box opens its hook when it mounts', (tester) async {
      final opened = <String>[];
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: FotionTester.paragraphs(['']),
          upload: (file, context) async => const UploadResult(src: 'x'),
          services: FotionTester.services,
          hooks: FotionViewHooks(onMediaUpload: (box, anchor) => opened.add(box.id)),
        ),
      );
      UiStorage.of(harness.editor).pendingUpload = 'fresh';
      harness.editor.chain().insertContentAt(0, {
        'type': 'mediaUpload',
        'attrs': {'id': 'fresh', 'kind': 'image'},
      }).run();
      await tester.pump();
      await tester.pump();
      expect(opened, ['fresh']);
      expect(UiStorage.of(harness.editor).pendingUpload, isNull);
    });

    testWidgets('the hidden file picker inserts uploads in place of the range', (tester) async {
      final pending = <UploadFile>[];
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: FotionTester.paragraphs(['/x']),
          upload: (file, context) {
            pending.add(file);
            return Completer<UploadResult>().future;
          },
          services: FotionServices(
            launcher: FotionTester.launch,
            imageProvider: FotionTester.image,
            filePicker: (kind) async => const [UploadFile(name: 'photo.png', size: 1, mimeType: 'image/png')],
          ),
        ),
      );
      UiStorage.of(harness.editor).pickFiles!(UploadKind.image, (from: 1, to: 3));
      await tester.pump();
      await tester.pump();
      expect(harness.texts, ['']);
      expect(pending.single.name, 'photo.png');
      expect(find.byKey(FotionKeys.uploadPlaceholder), findsOneWidget);
    });

    testWidgets('keys pressed inside the header do not reach the document', (tester) async {
      final headerFocus = FocusNode();
      addTearDown(headerFocus.dispose);
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: {
            'type': 'doc',
            'content': [
              {
                'type': 'heading',
                'attrs': {'level': 1},
                'content': [
                  {'type': 'text', 'text': 'Visit'},
                ],
              },
              paragraph('body'),
            ],
          },
          withTitle: true,
          services: FotionTester.services,
          headerBuilder: (context, controller) => Focus(focusNode: headerFocus, child: const Text('field')),
        ),
      );
      expect(find.byKey(FotionKeys.header), findsOneWidget);
      await harness.tapText('body', offset: 4);
      headerFocus.requestFocus();
      await tester.pump();
      await harness.pressKey(LogicalKeyboardKey.enter);
      expect(harness.texts, ['Visit', 'body']);
    });

    testWidgets('paints the caret and the text selection in the focused block', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello', 'world']));
      await harness.tapText('hello', offset: 2);
      final block = harness.textBlockContaining('hello');
      expect(block.paintData.caret, 2);
      expect(harness.textBlockContaining('world').paintData.caret, isNull);
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 2, 5)));
      await tester.pump();
      expect([harness.textBlockContaining('hello').paintData.selectionStart, harness.textBlockContaining('hello').paintData.selectionEnd], [1, 4]);
      expect(harness.textBlockContaining('hello').paintData.caret, isNull);
    });

    testWidgets('emits html only when listened to', (tester) async {
      final html = <String>[];
      final harness = await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['a']), services: FotionTester.services, onHtmlChanged: html.add));
      await harness.tapText('a', offset: 1);
      await harness.typeText('b');
      expect(html.last, contains('ab'));
    });
  });
}
