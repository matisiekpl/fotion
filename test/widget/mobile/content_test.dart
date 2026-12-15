import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/collaboration/undo.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/editor_view.dart';
import 'package:fotion/src/view/media.dart';

import '../support.dart';
import '../support_demo.dart';
import 'mobile_support.dart';

extension PhoneUploads on DemoHarness {
  Future<void> insertMediaByToolbar(String command, UploadFile file) async {
    await touchText('Can we move', offset: 34);
    await touchKey(FotionKeys.toolbarButton('slash'));
    await touchPanelItem(FotionKeys.insertItem(command));
    await settle();
    DemoFiles.queue.add(file);
    await click(tester.getCenter(find.byKey(FotionKeys.mediaChoose)), kind: PointerDeviceKind.touch);
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  group('chips and popovers', () {
    mobileTest('a person chip opens its popover without moving the caret into it', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Owner', offset: 2);
      final before = demo.editor.state.selection;
      await demo.touch(tester.getCenter(find.byType(DemoPersonChip).first));
      expect(find.byKey(const ValueKey('person-popover')), findsOneWidget);
      expect(demo.editor.state.selection.eq(before), isTrue);
      expect(demo.inside(find.byKey(const ValueKey('person-popover'))), isTrue);
    });

    mobileTest('the date picker opens as a bottom sheet', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('@today');
      await demo.settle(const Duration(milliseconds: 150));
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      final position = demo.controller.nodes.findNodes('date').single.position;
      final before = demo.editor.state.selection;
      await demo.touchKey(FotionKeys.dateChip(position));
      await demo.settle();
      final picker = find.byKey(FotionKeys.datePicker);
      expect(picker, findsOneWidget);
      expect(demo.inside(picker), isTrue);
      expect(tester.getRect(picker).bottom, closeTo(phone.height, 1));
      expect(demo.editor.state.selection.eq(before), isTrue);
    });

    mobileTest('opening the date picker closes the toolbar link panel', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.touchText('Can we move', offset: 34);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.typeText('@today');
      await demo.settle(const Duration(milliseconds: 150));
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      await demo.touchKey(FotionKeys.toolbarButton('format'));
      await demo.touchKey(FotionKeys.toolbarButton('link'));
      expect(find.byKey(FotionKeys.linkPopover), findsOneWidget);
      await demo.touchKey(FotionKeys.dateChip(demo.controller.nodes.findNodes('date').single.position));
      await demo.settle();
      expect(find.byKey(FotionKeys.datePicker), findsOneWidget);
      expect(find.byKey(FotionKeys.linkPopover), findsNothing);
      expect(demo.toolbarVisible, isFalse);
    });

    mobileTest('the emoji picker opens as a bottom sheet', (tester) async {
      final demo = await pumpPhone(tester);
      final id = demo.controller.nodes.findNodes('callout').single.node.attrs['id'] as String;
      await demo.touchKey(FotionKeys.calloutIcon(id));
      await demo.settle();
      final picker = find.byKey(FotionKeys.emojiPicker);
      expect(tester.getRect(picker).width, greaterThanOrEqualTo(phone.width - 2));
      expect(demo.inside(picker), isTrue);
    });
  });

  group('media', () {
    mobileTest('tapping image, file, video and the upload box selects the block', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.fixture(), surface: const Size(390, 4000));
      for (final id in ['b-30', 'b-31', 'b-34', 'b-35']) {
        await harness.touch(tester.getCenter(find.byKey(FotionKeys.block(id))) + const Offset(-40, 0));
        final selection = harness.editor.state.selection;
        expect(selection, isA<pm.NodeSelection>(), reason: id);
        expect(BlockSelection.selectedBlocks(harness.editor.state).single.node.attrs['id'], id);
      }
    });

    mobileTest('uploads from the toolbar insert panel with progress and cancel', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.insertMediaByToolbar('image', const UploadFile(name: 'photo.png', size: 8, mimeType: 'image/png'));
      expect(tester.state<MediaUploadViewState>(find.byType(MediaUploadView)).task!.progress.value, greaterThan(0));
      await demo.settle(const Duration(milliseconds: 800));
      expect(demo.controller.nodes.findNodes('image'), hasLength(1));
      await demo.insertMediaByToolbar('file', const UploadFile(name: 'big.pdf', size: 8, mimeType: 'application/pdf'));
      final box = demo.controller.nodes.findNodes('mediaUpload').single.node.attrs['id'] as String;
      await demo.touchKey(FotionKeys.mediaUploadCancel(box));
      await demo.settle();
      expect(demo.demo.uploadErrors.first, 'big.pdf: aborted');
    });

    mobileTest('pastes files and text through the clipboard reader', (tester) async {
      final demo = await pumpPhone(tester);
      await demo.doubleTouch(demo.offsetOf('Owner', offset: 2));
      FotionTester.clipboard = const FotionClipboardData(text: 'Pasted');
      await demo.touchKey(FotionKeys.contextAction('paste'));
      await tester.pump();
      expect(demo.texts.any((text) => text.startsWith('Pasted:')), isTrue);
      await demo.doubleTouch(demo.offsetOf('Pasted', offset: 2));
      FotionTester.clipboard = const FotionClipboardData(
        files: [UploadFile(name: 'clip.pdf', size: 8, mimeType: 'application/pdf')],
      );
      await demo.touchKey(FotionKeys.contextAction('paste'));
      await tester.pump();
      expect(find.byKey(FotionKeys.uploadPlaceholder), findsOneWidget);
      await demo.settle(const Duration(milliseconds: 800));
      expect(demo.controller.nodes.findNodes('file'), hasLength(1));
      FotionTester.clipboard = const FotionClipboardData();
    });
  });

  group('inline field', () {
    mobileTest('soft keyboard enter submits and hides the keyboard', (tester) async {
      final (fields, harness) = await pumpFields(tester, surface: phone);
      final note = FieldHarness(tester, harness.widget, 'note');
      await note.touch(tester.getRect(find.descendant(of: note.field, matching: find.byType(EditorView))).centerLeft + const Offset(20, 0));
      expect(tester.testTextInput.isVisible, isTrue);
      await note.typeText('First');
      await note.typeText('\n');
      await tester.pump();
      expect(fields.submitted, 'Note: 1 nodes');
      expect(note.view.focusNode.hasPrimaryFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    mobileTest('tapping the empty due field opens the date picker', (tester) async {
      final (fields, harness) = await pumpFields(tester, surface: phone);
      final due = FieldHarness(tester, harness.widget, 'due');
      await due.touch(tester.getRect(find.descendant(of: due.field, matching: find.byType(EditorView))).centerLeft + const Offset(20, 0));
      final picker = find.byKey(FotionKeys.datePicker);
      expect(picker, findsOneWidget);
      expect(due.inside(picker), isTrue);
      await due.touchKey(FotionKeys.dateCell('2026-11-29'));
      expect(find.descendant(of: due.field, matching: find.text('@Tomorrow', findRichText: true)), findsOneWidget);
      expect(fields.values['due'], isNotNull);
    });
  });

  group('collaboration', () {
    mobileTest('renders remote carets and undoes only own changes from the toolbar', (tester) async {
      final first = LocalSync.createLocalPeer(startTimer: false);
      final second = LocalSync.createLocalPeer(startTimer: false);
      addTearDown(LocalSync.connectLocalPeers([first, second]));
      final anna = EditorConfig(
        collaboration: CollaborationOptions(
          document: first.document,
          awareness: first.awareness,
          field: 'demo',
          user: const CollaborationUser(name: 'Anna', color: '#2383e2', kind: 'WEB'),
        ),
      ).createEditor();
      addTearDown(anna.destroy);
      final demo = DemoState();
      final harness = await pumpEditor(
        tester,
        surface: phone,
        widget: DemoHarness.build(
          demo,
          withTitle: false,
          collaboration: CollaborationOptions(
            document: second.document,
            awareness: second.awareness,
            field: 'demo',
            user: const CollaborationUser(name: 'Anna', color: '#d9730d', kind: 'PHONE'),
          ),
        ),
      );
      await harness.touch(tester.getTopLeft(find.byKey(FotionKeys.content)) + const Offset(60, 20));
      await harness.typeText('mine');
      UndoPlugin.stopCapturing(harness.editor.state);
      anna.focus();
      anna.dispatch(anna.state.transaction.insertText('theirs ', 1));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('Anna · WEB'), findsOneWidget);
      expect(harness.editor.state.doc.textContent, 'theirs mine');
      await harness.touchKey(FotionKeys.toolbarButton('undo'));
      expect(harness.editor.state.doc.textContent, 'theirs ');
      expect(anna.state.doc.textContent, 'theirs ');
    });
  });
}
