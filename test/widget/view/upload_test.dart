import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/media.dart';

import '../support.dart';

class PendingUpload {
  final UploadFile file;
  final Completer<UploadResult> completer;
  final UploadContext context;

  PendingUpload(this.file, this.completer, this.context);
}

class Uploads {
  final List<PendingUpload> pending = [];
  final List<UploadError> errors = [];

  Future<UploadResult> handle(UploadFile file, UploadContext context) {
    final completer = Completer<UploadResult>();
    context.signal.onCancel(() {
      if (!completer.isCompleted) completer.completeError(StateError('aborted'));
    });
    pending.add(PendingUpload(file, completer, context));
    return completer.future;
  }
}

Future<EditorHarness> pumpUploads(WidgetTester tester, Uploads uploads, {Map<String, Object?>? value, FotionViewHooks hooks = const FotionViewHooks()}) {
  return pumpEditor(
    tester,
    widget: FotionEditor(
      value: value ?? FotionTester.paragraphs(['a', '']),
      upload: uploads.handle,
      onUploadError: uploads.errors.add,
      services: FotionTester.services,
      hooks: hooks,
    ),
  );
}

void main() {
  const png = UploadFile(name: 'photo.png', size: 4, mimeType: 'image/png');

  testWidgets('shows the upload placeholder with progress and replaces the empty paragraph', (tester) async {
    final uploads = Uploads();
    final harness = await pumpUploads(tester, uploads);
    harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, harness.editor.state.doc.content.size - 1)));
    expect(harness.editor.handlePaste(const PasteEvent(files: [png])), isTrue);
    await tester.pump();
    expect(find.byKey(FotionKeys.uploadPlaceholder), findsOneWidget);
    expect(find.text('Uploading… photo.png'), findsOneWidget);
    uploads.pending.single.context.onProgress(0.5);
    await tester.pump();
    final bar = tester.widget<FractionallySizedBox>(find.descendant(of: find.byKey(FotionKeys.uploadProgress), matching: find.byType(FractionallySizedBox)));
    expect(bar.widthFactor, 0.5);
    uploads.pending.single.completer.complete(const UploadResult(src: 'https://example.com/photo.png', width: 10, height: 20));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(FotionKeys.uploadPlaceholder), findsNothing);
    expect(harness.types, ['paragraph', 'image', 'paragraph']);
    expect(harness.editor.state.doc.child(1).attrs['width'], 10);
    expect(find.byType(ImageBlockView), findsOneWidget);
  });

  testWidgets('cancels an upload from the placeholder', (tester) async {
    final uploads = Uploads();
    final harness = await pumpUploads(tester, uploads);
    harness.editor.handlePaste(const PasteEvent(files: [UploadFile(name: 'big.pdf', size: 4, mimeType: 'application/pdf')]));
    await tester.pump();
    await tester.tap(find.byKey(FotionKeys.uploadCancel));
    await tester.pump();
    await tester.pump();
    expect(uploads.pending.single.context.signal.cancelled, isTrue);
    expect(uploads.errors.single.reason, UploadErrorReason.aborted);
    expect(find.byKey(FotionKeys.uploadPlaceholder), findsNothing);
    expect(harness.types, ['paragraph', 'paragraph']);
  });

  testWidgets('renders an uploaded video as a video block', (tester) async {
    final uploads = Uploads();
    final harness = await pumpUploads(tester, uploads);
    harness.editor.handlePaste(const PasteEvent(files: [UploadFile(name: 'clip.mp4', size: 4, mimeType: 'video/mp4')]));
    await tester.pump();
    uploads.pending.single.completer.complete(const UploadResult(src: 'https://example.com/clip.mp4'));
    await tester.pump();
    await tester.pump();
    expect(harness.types, contains('video'));
    expect(find.byType(VideoBlockView), findsOneWidget);
    expect(find.text('clip.mp4'), findsOneWidget);
  });

  testWidgets('drops files from outside at the pointer position', (tester) async {
    final uploads = Uploads();
    final harness = await pumpUploads(tester, uploads, value: FotionTester.paragraphs(['first', 'second']));
    final point = harness.offsetOf('second');
    harness.view.updateExternalDrag(point);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(FotionKeys.dropCursor), findsOneWidget);
    expect(harness.view.dropFiles(point, const [png]), isTrue);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(FotionKeys.dropCursor), findsNothing);
    expect(find.byKey(FotionKeys.uploadPlaceholder), findsOneWidget);
    uploads.pending.single.completer.complete(const UploadResult(src: 'https://example.com/photo.png'));
    await tester.pump();
    expect(harness.types, ['paragraph', 'image', 'paragraph']);
    expect(harness.texts, ['first', '', 'second']);
  });

  testWidgets('the upload box opens its hook, shows progress and turns into a file block', (tester) async {
    final uploads = Uploads();
    final opened = <MediaUploadViewState>[];
    final harness = await pumpUploads(
      tester,
      uploads,
      hooks: FotionViewHooks(onMediaUpload: (box, anchor) => opened.add(box)),
      value: {
        'type': 'doc',
        'content': [
          {
            'type': 'mediaUpload',
            'attrs': {'id': 'box', 'kind': 'file'},
          },
          {'type': 'paragraph'},
        ],
      },
    );
    expect(find.text('Upload a file'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byKey(FotionKeys.block('box'))), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(opened.single.id, 'box');
    opened.single.startUpload(const UploadFile(name: 'doc.pdf', size: 4, mimeType: 'application/pdf'));
    await tester.pump();
    expect(find.text('Uploading… doc.pdf'), findsOneWidget);
    expect(find.byKey(FotionKeys.mediaUploadCancel('box')), findsOneWidget);
    uploads.pending.single.context.onProgress(0.4);
    await tester.pump();
    uploads.pending.single.completer.complete(const UploadResult(src: 'https://example.com/doc.pdf', size: 4));
    await tester.pump();
    await tester.pump();
    expect(harness.types.first, 'file');
    expect(find.text('doc.pdf'), findsOneWidget);
  });

  testWidgets('dragging a file over the upload box shows the drop hint', (tester) async {
    final uploads = Uploads();
    final harness = await pumpUploads(tester, uploads, value: {
      'type': 'doc',
      'content': [
        {
          'type': 'mediaUpload',
          'attrs': {'id': 'box', 'kind': 'image'},
        },
        {'type': 'paragraph'},
      ],
    });
    final center = tester.getCenter(find.byKey(FotionKeys.block('box')));
    harness.view.updateExternalDrag(center);
    await tester.pump();
    expect(find.text('Drop the file here'), findsOneWidget);
    expect(harness.view.dropIndicator, isNull);
    harness.view.dropFiles(center, const [png]);
    await tester.pump();
    expect(find.text('Uploading… photo.png'), findsOneWidget);
  });
}
