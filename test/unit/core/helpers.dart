import 'dart:async';

import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/collaboration/options.dart';
import 'package:fotion/src/collaboration/undo.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/extension.dart';
import 'package:fotion/src/extensions/defaults.dart';
import 'package:fotion/src/extensions/upload.dart';
import 'package:fotion/src/i18n/labels.dart';
import 'package:fotion/src/state/state.dart';

class TestEditor {
  static int now = DateTime(2026, 11, 28, 12).millisecondsSinceEpoch;

  static EditorCore create({
    Object? content,
    List<FotionBlock> blocks = const [],
    bool withTitle = false,
    List<String> lockedNodes = const [],
    UploadHandler? upload,
    UploadLimits uploadLimits = const UploadLimits(),
    void Function(UploadError error)? onUploadError,
    List<FotionExtension> extensions = const [],
    FotionLocale locale = FotionLocale.en,
    bool header = false,
    CollaborationOptions? collaboration,
  }) {
    return EditorConfig(
      collaboration: collaboration,
      blocks: blocks,
      withTitle: withTitle,
      lockedNodes: lockedNodes,
      upload: upload,
      uploadLimits: uploadLimits,
      onUploadError: onUploadError,
      extensions: extensions,
      locale: locale,
      header: header,
      today: () => DateTime(2026, 11, 28),
    ).createEditor(content: content);
  }

  static ({EditorCore left, EditorCore right, LocalPeer first, LocalPeer second, void Function() disconnect}) collaborativePair({
    List<FotionBlock> blocks = const [],
    UploadHandler? upload,
  }) {
    final first = detachedDocument();
    final second = detachedDocument();
    final disconnect = LocalSync.connectLocalPeers([first, second]);
    EditorCore create(LocalPeer peer, CollaborationUser user) => TestEditor.create(
      blocks: blocks,
      upload: upload,
      collaboration: CollaborationOptions(document: peer.document, awareness: peer.awareness, field: 'test', user: user),
    );
    return (
      left: create(first, const CollaborationUser(name: 'Left', color: '#2383e2', kind: 'WEB')),
      right: create(second, const CollaborationUser(name: 'Right', color: '#d9730d', kind: 'PHONE')),
      first: first,
      second: second,
      disconnect: disconnect,
    );
  }

  static LocalPeer detachedDocument() => LocalSync.createLocalPeer(startTimer: false);

  static void stopCapturing(List<EditorCore> editors) {
    for (final editor in editors) {
      UndoPlugin.stopCapturing(editor.state);
    }
  }

  static Map<String, Object?> paragraphs(List<String> texts) {
    return {
      'type': 'doc',
      'content': [
        for (final text in texts)
          text.isEmpty
              ? {'type': 'paragraph'}
              : {
                  'type': 'paragraph',
                  'content': [
                    {'type': 'text', 'text': text},
                  ],
                },
      ],
    };
  }

  static Map<String, Object?> paragraph(String text, [Map<String, Object?>? attrs]) {
    return {
      'type': 'paragraph',
      'attrs': ?attrs,
      'content': [
        {'type': 'text', 'text': text},
      ],
    };
  }

  static Map<String, Object?> stripIds(Map<String, Object?> content) {
    final result = <String, Object?>{};
    content.forEach((key, value) {
      if (key == 'attrs' && value is Map) {
        final others = {for (final entry in value.entries) if (entry.key != 'id') entry.key as String: entry.value};
        if (others.isNotEmpty) result['attrs'] = others;
      } else if (key == 'content' && value is List) {
        result['content'] = [for (final child in value) stripIds((child as Map).cast<String, Object?>())];
      } else {
        result[key] = value;
      }
    });
    return result;
  }

  static List<String> textOf(EditorCore editor) {
    final blocks = <String>[];
    editor.state.doc.forEach((node, offset, index) => blocks.add(node.textContent));
    return blocks;
  }

  static List<String> types(EditorCore editor) {
    final result = <String>[];
    editor.state.doc.forEach((node, offset, index) => result.add(node.type.name));
    return result;
  }

  static void placeCursor(EditorCore editor, String text, [int? offset]) {
    var target = -1;
    editor.state.doc.descendants((node, position, parent, index) {
      if (target >= 0) return false;
      if (node.isText && node.text!.contains(text)) {
        target = position + node.text!.indexOf(text) + (offset ?? text.length);
        return false;
      }
      return true;
    });
    if (target < 0) throw StateError('text "$text" not found');
    editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, target)));
  }

  static void typeText(EditorCore editor, String text) {
    editor.dispatch(editor.state.transaction.insertText(text));
  }

  static void typeWithRules(EditorCore editor, String text, {int advance = 0}) {
    for (final character in text.split('')) {
      final selection = editor.state.selection;
      editor.handleTextInput(selection.from, selection.to, character);
      if (advance > 0) advanceClock(advance);
    }
  }

  static void useControlledClock() {
    now = DateTime(2026, 11, 28, 12).millisecondsSinceEpoch;
    Transaction.clock = () => now;
  }

  static void advanceClock(int milliseconds) {
    now += milliseconds;
  }

  static void restoreClock() {
    Transaction.clock = () => DateTime.now().millisecondsSinceEpoch;
  }

  static bool keyDown(EditorCore editor, String key, {bool shift = false, bool alt = false, bool ctrl = false, bool meta = false}) {
    return editor.handleKeyDown(EditorKeyEvent(key, shiftKey: shift, altKey: alt, ctrlKey: ctrl, metaKey: meta));
  }

  static Future<void> tick([int milliseconds = 0]) => Future<void>.delayed(Duration(milliseconds: milliseconds));
}

class DeferredUpload {
  final UploadFile file;
  final Completer<UploadResult> completer;
  final UploadContext context;

  DeferredUpload(this.file, this.completer, this.context);

  void resolve(UploadResult result) => completer.complete(result);

  void reject(Object error) => completer.completeError(error);

  void progress(double value) => context.onProgress(value);
}

class DeferredHandler {
  final List<DeferredUpload> pending = [];

  Future<UploadResult> handle(UploadFile file, UploadContext context) {
    final completer = Completer<UploadResult>();
    context.signal.onCancel(() {
      if (!completer.isCompleted) completer.completeError(StateError('aborted'));
    });
    pending.add(DeferredUpload(file, completer, context));
    return completer.future;
  }
}
