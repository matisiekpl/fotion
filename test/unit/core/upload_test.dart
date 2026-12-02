import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/core/decoration.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/extensions/ui.dart';
import 'package:fotion/src/extensions/upload.dart';

import 'helpers.dart';

void main() {
  const limits = UploadLimits(maxImageSize: 10, acceptFile: ['application/pdf', 'image/*']);

  EditorCore make(UploadHandler? handler, {void Function(UploadError error)? onError, Object? content}) {
    return TestEditor.create(content: content ?? TestEditor.paragraphs(['a', '']), upload: handler, onUploadError: onError, uploadLimits: limits);
  }

  UploadFile image([String name = 'photo.png', int size = 4]) => UploadFile(name: name, size: size, mimeType: 'image/png');

  const pdf = UploadFile(name: 'doc.pdf', size: 4, mimeType: 'application/pdf');

  List<Decoration> placeholderWidgets(EditorCore editor) => [
        for (final decoration in editor.decorations.decorations)
          if (decoration.payload is UploadPlaceholder) decoration,
      ];

  group('upload pipeline', () {
    test('shows a placeholder and replaces an empty paragraph with the image', () async {
      final handler = DeferredHandler();
      final editor = make(handler.handle);
      Uploader.of(editor).insertFile(image(), editor.state.doc.child(0).nodeSize + 1);
      expect(Uploader.placeholders(editor.state), hasLength(1));
      expect(placeholderWidgets(editor), hasLength(1));
      expect(TestEditor.types(editor), ['paragraph', 'paragraph']);
      handler.pending.first.progress(0.5);
      expect(Uploader.placeholders(editor.state).first.task.progress, 0.5);
      handler.pending.first.resolve(const UploadResult(src: 'https://cdn/photo.png', width: 10, height: 20));
      await TestEditor.tick();
      expect(Uploader.placeholders(editor.state), isEmpty);
      expect(editor.state.doc.child(1).type.name, 'image');
      final attrs = editor.state.doc.child(1).attrs;
      expect(attrs['src'], 'https://cdn/photo.png');
      expect(attrs['alt'], 'photo.png');
      expect(attrs['width'], 10);
      expect(attrs['height'], 20);
    });

    test('inserts non-images as file blocks with metadata', () async {
      final handler = DeferredHandler();
      final editor = make(handler.handle);
      Uploader.of(editor).insertFile(pdf, editor.state.doc.child(0).nodeSize + 1);
      handler.pending.first.resolve(const UploadResult(src: 'https://cdn/doc.pdf'));
      await TestEditor.tick();
      final attrs = NodeApi(editor).findNodes('file').first.node.attrs;
      expect(attrs['src'], 'https://cdn/doc.pdf');
      expect(attrs['name'], 'doc.pdf');
      expect(attrs['size'], 4);
      expect(attrs['mimeType'], 'application/pdf');
    });

    test('inserts videos as video blocks', () async {
      final handler = DeferredHandler();
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', '']), upload: handler.handle);
      Uploader.of(editor).insertFile(const UploadFile(name: 'clip.mp4', size: 1, mimeType: 'video/mp4'), editor.state.doc.child(0).nodeSize + 1);
      expect(handler.pending.first.file.name, 'clip.mp4');
      handler.pending.first.resolve(const UploadResult(src: 'https://cdn/clip.mp4'));
      await TestEditor.tick();
      final attrs = NodeApi(editor).findNodes('video').first.node.attrs;
      expect(attrs['src'], 'https://cdn/clip.mp4');
      expect(attrs['name'], 'clip.mp4');
      expect(attrs['mimeType'], 'video/mp4');
    });

    test('applies the video size limit', () {
      final errors = <UploadError>[];
      final editor = TestEditor.create(
        content: TestEditor.paragraphs(['a']),
        upload: DeferredHandler().handle,
        onUploadError: errors.add,
        uploadLimits: const UploadLimits(maxVideoSize: 1),
      );
      Uploader.of(editor).insertFile(const UploadFile(name: 'clip.mp4', size: 2, mimeType: 'video/mp4'), 2);
      expect(errors.single.kind, UploadKind.video);
      expect(errors.single.reason, UploadErrorReason.tooLarge);
    });

    test('follows document changes made while uploading', () async {
      final handler = DeferredHandler();
      final editor = make(handler.handle, content: TestEditor.paragraphs(['a', 'b']));
      TestEditor.placeCursor(editor, 'b');
      Uploader.of(editor).insertFile(image(), editor.state.selection.from);
      editor.chain().insertContentAt(0, TestEditor.paragraph('new first')).run();
      handler.pending.first.resolve(const UploadResult(src: 'https://cdn/photo.png'));
      await TestEditor.tick();
      expect(TestEditor.textOf(editor).sublist(0, 3), ['new first', 'a', 'b']);
      expect(editor.state.doc.child(3).type.name, 'image');
    });

    test('falls back to a mapped position when the anchor block is deleted', () async {
      final handler = DeferredHandler();
      final editor = make(handler.handle, content: TestEditor.paragraphs(['a', 'b', 'c']));
      TestEditor.placeCursor(editor, 'b');
      Uploader.of(editor).insertFile(image(), editor.state.selection.from);
      final second = editor.state.doc.child(0).nodeSize;
      editor.chain().deleteRange(second, second + editor.state.doc.child(1).nodeSize).run();
      handler.pending.first.resolve(const UploadResult(src: 'https://cdn/photo.png'));
      await TestEditor.tick();
      expect(NodeApi(editor).findNodes('image'), hasLength(1));
      expect(editor.getText(), contains('a'));
      expect(editor.getText(), contains('c'));
    });

    test('removes the placeholder and reports failures', () async {
      final handler = DeferredHandler();
      final errors = <UploadError>[];
      final editor = make(handler.handle, onError: errors.add);
      Uploader.of(editor).insertFile(image(), 3);
      handler.pending.first.reject(StateError('boom'));
      await TestEditor.tick();
      expect(Uploader.placeholders(editor.state), isEmpty);
      expect(errors.single.reason, UploadErrorReason.failed);
      expect(NodeApi(editor).findNodes('image'), isEmpty);
    });

    test('aborts an upload from the placeholder', () async {
      final handler = DeferredHandler();
      final errors = <UploadError>[];
      final editor = make(handler.handle, onError: errors.add);
      Uploader.of(editor).insertFile(image(), 3);
      (placeholderWidgets(editor).single.payload as UploadPlaceholder).task.abort();
      await TestEditor.tick();
      expect(handler.pending.first.context.signal.cancelled, isTrue);
      expect(errors.single.reason, UploadErrorReason.aborted);
      expect(Uploader.placeholders(editor.state), isEmpty);
    });

    test('rejects files over the size limit and unaccepted types', () {
      final handler = DeferredHandler();
      final errors = <UploadError>[];
      final editor = make(handler.handle, onError: errors.add);
      Uploader.of(editor).insertFile(image('big.png', 50), 3);
      Uploader.of(editor).insertFile(const UploadFile(name: 'a.zip', size: 1, mimeType: 'application/zip'), 3);
      expect(handler.pending, isEmpty);
      expect(errors.map((error) => error.reason), [UploadErrorReason.tooLarge, UploadErrorReason.notAccepted]);
    });

    test('does not swallow paste without a handler or when text is present', () {
      final editor = make(null);
      expect(editor.handlePaste(PasteEvent(files: [image()])), isFalse);
      final handler = DeferredHandler();
      final withHandler = make(handler.handle);
      withHandler.chain().setTextSelection(1).run();
      withHandler.handlePaste(PasteEvent(files: [image()], html: '<p>text</p>', text: 'text'));
      expect(handler.pending, isEmpty);
      expect(Uploader.placeholders(withHandler.state), isEmpty);
    });

    test('handles pasted files when a handler exists', () {
      final handler = DeferredHandler();
      final editor = make(handler.handle);
      expect(editor.handlePaste(PasteEvent(files: [image()])), isTrue);
      expect(handler.pending, hasLength(1));
    });

    test('handles dropped files at the drop position', () {
      final handler = DeferredHandler();
      final editor = make(handler.handle);
      expect(editor.handleDrop(DropEvent(position: 3, files: [image()])), isTrue);
      expect(Uploader.placeholders(editor.state).single.position, 3);
      expect(editor.handleDrop(DropEvent(position: 3, files: [image()], moved: true)), isFalse);
    });

    test('exposes progress to custom blocks', () async {
      final handler = DeferredHandler();
      final editor = make(handler.handle);
      final task = Uploader.of(editor).start(pdf, UploadKind.file);
      await TestEditor.tick();
      handler.pending.first.progress(0.4);
      expect(task.progress, 0.4);
      handler.pending.first.resolve(const UploadResult(src: 'x'));
      expect((await task.future).src, 'x');
      expect(task.progress, 1);
    });

    test('creates content from upload results', () {
      final editor = make(null);
      final uploader = Uploader.of(editor);
      expect(uploader.createContent(UploadKind.file, const UploadResult(src: 'https://cdn/files/report.pdf?x=1')), {
        'type': 'file',
        'attrs': {'src': 'https://cdn/files/report.pdf?x=1', 'name': 'report.pdf', 'size': null, 'mimeType': null},
      });
      expect(uploader.resolveKind(const UploadFile(name: 'a.svg', size: 1, mimeType: 'image/svg+xml')), UploadKind.image);
      expect(UploadLimits.matches('image/png', ['image/*']), isTrue);
      expect(UploadLimits.matches('video/mp4', ['image/*']), isFalse);
      expect(UploadLimits.matches('application/pdf', ['*']), isTrue);
    });

    test('syncs the uploaded block to collaborators but not the placeholder', () async {
      final handler = DeferredHandler();
      final pair = TestEditor.collaborativePair(upload: handler.handle);
      pair.left.setContent(TestEditor.paragraphs(['a', '']));
      Uploader.of(pair.left).insertFile(image(), pair.left.state.doc.child(0).nodeSize + 1);
      await TestEditor.tick();
      expect(Uploader.placeholders(pair.left.state), hasLength(1));
      expect(Uploader.placeholders(pair.right.state), isEmpty);
      handler.pending.first.resolve(const UploadResult(src: 'https://cdn/photo.png'));
      await TestEditor.tick();
      expect(NodeApi(pair.right).findNodes('image'), hasLength(1));
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });
  });
}
