import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/media.dart';

import '../support.dart';
import '../support_demo.dart';

extension DemoUploads on DemoHarness {
  Future<void> waitUpload() => settle(const Duration(milliseconds: 800));

  String? boxId() {
    final boxes = controller.nodes.findNodes('mediaUpload');
    return boxes.isEmpty ? null : boxes.single.node.attrs['id'] as String;
  }

  DemoPersonChip chip() => tester.widget<DemoPersonChip>(find.byType(DemoPersonChip).first);
}

Finder field(Key key) => find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

void main() {
  group('person chips', () {
    demoTest('inserts a person through the mention list and confirms it', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('Owner of release @grace');
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('Grace Hopper')), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      final chip = find.widgetWithText(DemoPersonChip, 'Grace Hopper');
      expect(tester.widget<DemoPersonChip>(chip).status, 'suggested');
      await demo.click(tester.getCenter(chip));
      await demo.settle();
      await demo.tapKey(const ValueKey('person-confirm'));
      await demo.settle();
      expect(tester.widget<DemoPersonChip>(find.widgetWithText(DemoPersonChip, 'Grace Hopper')).status, 'confirmed');
      expect(demo.demo.markdown, contains('Owner of release @Grace Hopper'));
    });

    demoTest('clicking a chip does not move the caret into it', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.clickEndOf('Type');
      await demo.click(tester.getCenter(find.byType(DemoPersonChip).first));
      await demo.settle();
      await demo.typeText('X');
      expect(find.byType(DemoPersonChip), findsOneWidget);
      expect(demo.chip().name, isNot(contains('X')));
    });
  });

  group('uploads', () {
    demoTest('uploads an image from the slash menu with a placeholder', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('image', const UploadFile(name: 'photo.png', size: 8, mimeType: 'image/png'));
      expect(tester.state<MediaUploadViewState>(find.byType(MediaUploadView)).busy, isTrue);
      await demo.waitUpload();
      final images = demo.controller.nodes.findNodes('image');
      expect(images, hasLength(1));
      expect(images.single.node.attrs['src'], startsWith('blob:'));
      expect(demo.boxId(), isNull);
      expect(demo.texts, isNot(contains('/image')));
    });

    demoTest('reports failed uploads and removes the busy state', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('file', const UploadFile(name: 'fail.pdf', size: 4, mimeType: 'application/pdf'));
      await demo.waitUpload();
      expect(demo.demo.uploadErrors.first, 'fail.pdf: failed');
      expect(find.byType(MediaUploadView), findsOneWidget);
      expect(tester.state<MediaUploadViewState>(find.byType(MediaUploadView)).busy, isFalse);
    });

    demoTest('cancels an upload from the placeholder', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('file', const UploadFile(name: 'big.pdf', size: 4, mimeType: 'application/pdf'));
      await demo.tapKey(FotionKeys.mediaUploadCancel(demo.boxId()!));
      await demo.settle();
      expect(demo.demo.uploadErrors.first, 'big.pdf: aborted');
      expect(demo.controller.nodes.findNodes('file'), isEmpty);
    });

    demoTest('uploads a file dropped on the upload box and closes the popover outside', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/file');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(find.byKey(FotionKeys.mediaPopover), findsOneWidget);
      await demo.click(const Offset(5, 5));
      await demo.settle();
      expect(find.byKey(FotionKeys.mediaPopover), findsNothing);
      final box = demo.view.registry.frameAt(demo.controller.nodes.findNodeById(demo.boxId()!)!.position)!.globalRect;
      demo.view.updateExternalDrag(demo.offsetOf('Can we move'));
      await demo.settle();
      expect(find.byKey(FotionKeys.dropCursor), findsOneWidget);
      demo.view.updateExternalDrag(box.center);
      await demo.settle();
      expect(find.text('Drop the file here'), findsOneWidget);
      expect(find.byKey(FotionKeys.dropCursor), findsNothing);
      demo.view.dropFiles(box.center, const [UploadFile(name: 'dropped.pdf', size: 8, mimeType: 'application/pdf')]);
      await demo.settle();
      expect(find.byKey(FotionKeys.dropCursor), findsNothing);
      await demo.waitUpload();
      expect(find.text('dropped.pdf'), findsOneWidget);
      expect(demo.boxId(), isNull);
      expect(demo.controller.nodes.findNodes('file'), hasLength(1));
    });

    demoTest('turns an upload box into a file block', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/dropzone');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      DemoFiles.queue.add(const UploadFile(name: 'report.pdf', size: 8, mimeType: 'application/pdf'));
      await demo.tapKey(const ValueKey('upload-box-input'));
      await demo.waitUpload();
      expect(find.text('report.pdf'), findsOneWidget);
    });
  });

  group('node popover slot', () {
    demoTest('opens host UI for a node and applies many actions', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.click(tester.getCenter(find.byType(DemoPersonChip).first));
      await demo.settle();
      expect(find.byKey(const ValueKey('person-popover')), findsOneWidget);
      await demo.tapKey(const ValueKey('person-role-Reviewer'));
      await tester.enterText(field(const ValueKey('person-search')), 'grace');
      await demo.settle();
      await demo.tapKey(const ValueKey('person-option-grace'));
      await demo.settle();
      expect(demo.chip().name, 'Grace Hopper');
      expect(jsonEncode(demo.demo.json), contains('"role":"Reviewer"'));
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      expect(find.byKey(const ValueKey('person-popover')), findsNothing);
    });

    demoTest('stays inside the viewport near the bottom of the page', (tester) async {
      final demo = await pumpDemo(tester, surface: const Size(1280, 520));
      final chip = find.byType(DemoPersonChip).first;
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).first);
      scrollable.position.jumpTo(tester.getRect(chip).top + scrollable.position.pixels - 480);
      await demo.settle();
      await demo.click(tester.getCenter(chip));
      await demo.settle();
      final box = tester.getRect(find.byKey(const ValueKey('person-popover')));
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.bottom, lessThanOrEqualTo(520));
    });
  });

  group('media', () {
    demoTest('uploads a video into a playable video block', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('video', const UploadFile(name: 'clip.mp4', size: 4, mimeType: 'video/mp4'));
      await demo.waitUpload();
      expect(find.byType(VideoBlockView), findsOneWidget);
      expect(demo.demo.markdown, contains('[clip.mp4](blob:'));
    });

    demoTest('resizes an image by dragging its handle', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('image', const UploadFile(name: 'wide.png', size: 8, mimeType: 'image/png'));
      await demo.waitUpload();
      final image = find.byType(ImageBlockView);
      final before = tester.getRect(image);
      final hover = await demo.hover(tester.getCenter(image));
      await demo.settle();
      final handle = tester.getCenter(find.byKey(FotionKeys.resizeHandle('right')));
      await hover.removePointer();
      final gesture = await tester.startGesture(handle, kind: PointerDeviceKind.mouse);
      for (var step = 1; step <= 8; step++) {
        await gesture.moveTo(handle - Offset(10.0 * step, 0));
        await tester.pump();
      }
      await gesture.up();
      await gesture.removePointer();
      await demo.settle();
      final after = tester.getRect(find.descendant(of: image, matching: find.byType(Image)));
      expect(after.width, lessThan(before.width - 40));
      expect(jsonEncode(demo.demo.json), contains('"width":'));
    });

    demoTest('covers a selected image with the selection highlight', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('image', const UploadFile(name: 'wide.png', size: 8, mimeType: 'image/png'));
      await demo.waitUpload();
      final id = demo.controller.nodes.findNodes('image').single.node.attrs['id'] as String;
      demo.placeCursor('Can we move');
      await demo.settle();
      expect(find.byKey(FotionKeys.selectionOverlay(id)), findsNothing);
      await demo.click(tester.getCenter(find.byType(ImageBlockView)));
      await demo.settle();
      final overlay = find.byKey(FotionKeys.selectionOverlay(id));
      expect(overlay, findsOneWidget);
      expect((tester.widget<Container>(overlay).decoration! as BoxDecoration).color, const Color.fromRGBO(35, 131, 226, 0.14));
      expect(tester.getRect(overlay), tester.getRect(find.descendant(of: find.byType(ImageBlockView), matching: find.byType(Image))));
      expect(BlockSelection.selectedBlocks(demo.editor.state).single.node.type.name, 'image');
      await demo.clickEndOf('Can we move');
      await demo.modKey(LogicalKeyboardKey.keyA);
      await demo.modKey(LogicalKeyboardKey.keyA);
      expect(find.byKey(FotionKeys.selectionOverlay(id)), findsOneWidget);
    });

    demoTest('highlights file, video and upload blocks on click', (tester) async {
      FotionTester.launched.clear();
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('file', const UploadFile(name: 'report.pdf', size: 8, mimeType: 'application/pdf'));
      await demo.waitUpload();
      await demo.newLineAfter('Can we move');
      await demo.insertMedia('video', const UploadFile(name: 'clip.mp4', size: 4, mimeType: 'video/mp4'));
      await demo.waitUpload();
      await demo.newLineAfter('Can we move');
      await demo.typeText('/image');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.escape);
      await demo.settle();
      final targets = {'file': find.text('report.pdf'), 'video': find.byType(VideoBlockView), 'mediaUpload': find.byType(MediaUploadView)};
      for (final entry in targets.entries) {
        await demo.clickEndOf('Type');
        await demo.click(tester.getCenter(entry.value));
        await demo.settle(const Duration(milliseconds: 400));
        expect(demo.view.rootClasses, contains('votion-content--blocks-selected'), reason: entry.key);
        final selected = BlockSelection.selectedBlocks(demo.editor.state);
        expect(selected.single.node.type.name, entry.key);
        await demo.pressKey(LogicalKeyboardKey.escape);
      }
      final name = tester.getCenter(find.text('report.pdf'));
      await demo.click(name);
      await tester.pump(const Duration(milliseconds: 50));
      await demo.click(name);
      await demo.settle();
      expect(FotionTester.launched, ['blob:report.pdf']);
    });

    demoTest('embeds a YouTube video from the link box', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('/youtube');
      await demo.settle();
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(find.text('Embed a YouTube video'), findsOneWidget);
      final input = field(FotionKeys.mediaLink);
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      await tester.enterText(input, 'https://example.com/video');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await demo.settle();
      expect(find.text('This is not a YouTube link.'), findsOneWidget);
      await tester.enterText(input, 'youtu.be/dQw4w9WgXcQ');
      await demo.settle();
      await demo.tapKey(FotionKeys.mediaEmbed);
      await demo.settle();
      expect(find.byKey(FotionKeys.mediaPopover), findsNothing);
      expect(demo.boxId(), isNull);
      expect(demo.controller.nodes.findNodes('youtube').single.node.attrs['src'], contains('dQw4w9WgXcQ'));
      expect(demo.editor.state.selection, isA<pm.Selection>());
    });
  });
}
