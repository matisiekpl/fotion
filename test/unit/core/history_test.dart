import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/commands/registry.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/extensions/upload.dart';
import 'package:fotion/src/i18n/labels.dart';
import 'package:fotion/src/state/state.dart';
import 'package:fotion/src/theme/colors.dart';

import 'helpers.dart';

void main() {
  final live = FotionBlock(name: 'live', attrs: const {'status': BlockAttribute('pending')});

  final cleanups = <void Function()>[];
  var active = <EditorCore>[];

  setUp(TestEditor.useControlledClock);
  tearDown(() {
    for (final cleanup in cleanups) {
      cleanup();
    }
    cleanups.clear();
    active = [];
    TestEditor.restoreClock();
  });

  void pause() {
    TestEditor.advanceClock(1000);
    TestEditor.stopCapturing(active);
  }

  ({EditorCore editor, EditorCore? peer}) prepare(HistoryMode mode, Object content, {UploadHandler? upload}) {
    if (mode == HistoryMode.standalone) return (editor: TestEditor.create(content: content, blocks: [live], upload: upload), peer: null);
    final pair = TestEditor.collaborativePair(blocks: [live], upload: upload);
    cleanups.add(() {
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });
    final left = pair.left;
    left.dispatch(
      left.state.transaction
        ..replaceWith(0, left.state.doc.content.size, left.schema.nodeFromJson(content).content)
        ..setMeta('addToHistory', false),
    );
    active = [pair.left, pair.right];
    pause();
    return (editor: left, peer: pair.right);
  }

  void type(EditorCore editor, String text) => TestEditor.typeWithRules(editor, text, advance: 50);

  void enter(EditorCore editor) => TestEditor.keyDown(editor, 'Enter');

  CommandItem commandById(String id) =>
      CommandRegistry.createDefaults(const FotionLabels.of(FotionLocale.en)).firstWhere((item) => item.id == id);

  for (final mode in HistoryMode.values) {
    group('undo/redo (${mode.name})', () {
      EditorCore setup(Object content, {UploadHandler? upload}) => prepare(mode, content, upload: upload).editor;

      test('groups fast typing into one step and splits after a pause', () {
        final editor = setup(TestEditor.paragraphs(['start']));
        TestEditor.placeCursor(editor, 'start');
        pause();
        type(editor, ' one');
        pause();
        type(editor, ' two');
        pause();
        editor.undo();
        expect(TestEditor.textOf(editor).first, 'start one');
        editor.undo();
        expect(TestEditor.textOf(editor).first, 'start');
        editor.redo();
        expect(TestEditor.textOf(editor).first, 'start one');
      });

      test('undoes fast typing one line at a time', () {
        final editor = setup(TestEditor.paragraphs(['start']));
        TestEditor.placeCursor(editor, 'start');
        pause();
        type(editor, ' one');
        enter(editor);
        type(editor, 'two');
        enter(editor);
        type(editor, 'three');
        pause();
        expect(TestEditor.textOf(editor).sublist(0, 3), ['start one', 'two', 'three']);
        editor.undo();
        expect(TestEditor.textOf(editor).sublist(0, 2), ['start one', 'two']);
        expect(TestEditor.textOf(editor), isNot(contains('three')));
        editor.undo();
        expect(TestEditor.textOf(editor).first, 'start one');
        expect(TestEditor.textOf(editor), isNot(contains('two')));
        editor.undo();
        expect(TestEditor.textOf(editor).first, 'start');
        editor.redo();
        editor.redo();
        expect(TestEditor.textOf(editor).sublist(0, 2), ['start one', 'two']);
      });

      test('starts a new step when typing moves to another block', () {
        final editor = setup(TestEditor.paragraphs(['alpha', 'beta']));
        TestEditor.placeCursor(editor, 'alpha');
        pause();
        type(editor, '1');
        TestEditor.placeCursor(editor, 'beta');
        type(editor, '2');
        pause();
        editor.undo();
        expect(TestEditor.textOf(editor).sublist(0, 2), ['alpha1', 'beta']);
      });

      test('reverts a slash command in one step', () {
        final editor = setup(TestEditor.paragraphs(['a', '']));
        editor.chain().setTextSelection(editor.state.doc.child(1).nodeSize + editor.state.doc.child(0).nodeSize - 1).run();
        pause();
        type(editor, '/hea');
        pause();
        final from = editor.state.selection.from - 4;
        commandById('heading2').command(editor, (from: from, to: editor.state.selection.from));
        expect(editor.state.doc.child(1).type.name, 'heading');
        pause();
        editor.undo();
        expect(editor.state.doc.child(1).type.name, 'paragraph');
        expect(TestEditor.textOf(editor)[1], '/hea');
      });

      test('reverts turn-into in one step', () {
        final editor = setup(TestEditor.paragraphs(['item']));
        TestEditor.placeCursor(editor, 'item');
        commandById('bulletList').command(editor, null);
        expect(editor.state.doc.firstChild?.type.name, 'bulletList');
        pause();
        editor.undo();
        expect(editor.state.doc.firstChild?.type.name, 'paragraph');
      });

      test('reverts a color change in one step', () {
        final editor = setup({
          'type': 'doc',
          'content': [
            {
              'type': 'paragraph',
              'content': [
                {
                  'type': 'text',
                  'marks': [
                    {
                      'type': 'textColor',
                      'attrs': {'color': 'red'},
                    },
                  ],
                  'text': 'word',
                },
              ],
            },
          ],
        });
        editor.chain().setTextSelection(1, 5).run();
        editor.chain().focus().setTextColor(ColorToken.blue).run();
        expect(editor.getAttributes('textColor')['color'], 'blue');
        pause();
        editor.undo();
        editor.chain().setTextSelection(1, 5).run();
        expect(editor.getAttributes('textColor')['color'], 'red');
      });

      test('reverts a block move in one step', () {
        final editor = setup(TestEditor.paragraphs(['a', 'b', 'c']));
        TestEditor.placeCursor(editor, 'a');
        editor.chain().moveBlockDown().run();
        pause();
        editor.chain().moveBlockDown().run();
        expect(TestEditor.textOf(editor), ['b', 'c', 'a']);
        pause();
        editor.undo();
        expect(TestEditor.textOf(editor), ['b', 'a', 'c']);
        editor.undo();
        expect(TestEditor.textOf(editor), ['a', 'b', 'c']);
      });

      test('reverts pasted HTML in one step', () {
        final editor = setup(TestEditor.paragraphs(['a']));
        TestEditor.placeCursor(editor, 'a');
        pause();
        editor.handlePaste(const PasteEvent(html: '<h2>Pasted</h2><ul><li><p>one</p></li><li><p>two</p></li></ul>'));
        expect(editor.getText(), contains('Pasted'));
        pause();
        editor.undo();
        expect(editor.getText(), isNot(contains('Pasted')));
        expect(TestEditor.textOf(editor).first, 'a');
      });

      test('reverts a checkbox toggle in one step', () {
        final editor = setup({
          'type': 'doc',
          'content': [
            {
              'type': 'taskList',
              'content': [
                {
                  'type': 'taskItem',
                  'attrs': {'checked': false},
                  'content': [TestEditor.paragraph('task')],
                },
              ],
            },
          ],
        });
        final api = NodeApi(editor);
        final item = api.findNodes('taskItem').first;
        editor.dispatch(editor.state.transaction.setNodeMarkup(item.position, null, {...item.node.attrs, 'checked': true}));
        pause();
        editor.undo();
        expect(api.findNodes('taskItem').first.node.attrs['checked'], isFalse);
      });

      test('undoes an input rule with backspace', () {
        final editor = setup(TestEditor.paragraphs(['', 'x']));
        editor.chain().setTextSelection(1).run();
        pause();
        type(editor, '## ');
        expect(editor.state.doc.firstChild?.type.name, 'heading');
        editor.chain().undoInputRule().run();
        expect(editor.state.doc.firstChild?.type.name, 'paragraph');
        expect(TestEditor.textOf(editor).first, '## ');
      });

      test('undoes an input rule with the undoInputRule command', () {
        final editor = setup(TestEditor.paragraphs(['', 'x']));
        editor.chain().setTextSelection(1).run();
        type(editor, '## ');
        expect(editor.chain().undoInputRule().run(), isTrue);
        expect(editor.state.doc.firstChild?.type.name, 'paragraph');
        expect(TestEditor.textOf(editor).first, '## ');
      });

      test('keeps edits marked history:false out of undo', () {
        final editor = setup(TestEditor.paragraphs(['a']));
        final api = NodeApi(editor);
        TestEditor.placeCursor(editor, 'a');
        pause();
        type(editor, 'b');
        pause();
        api.insertAtEnd({'type': 'live'}, options: const EditOptions(history: false));
        final found = api.findNodes('live').first;
        api.updateNodeAttrsById(found.node.attrs['id'] as String, {'status': 'done'}, const EditOptions(history: false));
        pause();
        editor.undo();
        expect(TestEditor.textOf(editor).first, 'a');
        expect(api.findNodes('live').first.node.attrs['status'], 'done');
      });

      test('commits a live block as one undoable step without resurrecting it', () {
        final editor = setup(TestEditor.paragraphs(['a']));
        final api = NodeApi(editor);
        api.insertAtEnd({'type': 'live'}, options: const EditOptions(history: false));
        final found = api.findNodes('live').first;
        pause();
        api.commitNodeById(found.node.attrs['id'] as String, TestEditor.paragraph('committed'));
        expect(editor.getText(), contains('committed'));
        expect(api.findNodes('live'), isEmpty);
        pause();
        editor.undo();
        expect(editor.getText(), isNot(contains('committed')));
        expect(api.findNodes('live'), isEmpty);
      });

      test('clears redo after a new change', () {
        final editor = setup(TestEditor.paragraphs(['a']));
        TestEditor.placeCursor(editor, 'a');
        pause();
        type(editor, 'b');
        pause();
        editor.undo();
        expect(editor.canRedo, isTrue);
        type(editor, 'c');
        expect(editor.canRedo, isFalse);
      });

      test('restores the selection near the change', () {
        final editor = setup(TestEditor.paragraphs(['first', 'second']));
        TestEditor.placeCursor(editor, 'second');
        pause();
        type(editor, '!');
        pause();
        TestEditor.placeCursor(editor, 'first', 0);
        editor.undo();
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'second');
      });

      test('inserts an uploaded file as one step and never restores the placeholder', () async {
        final handler = DeferredHandler();
        final editor = setup(TestEditor.paragraphs(['a', '']), upload: handler.handle);
        Uploader.of(
          editor,
        ).insertFile(const UploadFile(name: 'photo.png', size: 1, mimeType: 'image/png'), editor.state.doc.child(0).nodeSize + 1);
        pause();
        handler.pending.first.resolve(const UploadResult(src: 'https://example.com/photo.png'));
        await TestEditor.tick();
        final api = NodeApi(editor);
        expect(api.findNodes('image'), hasLength(1));
        pause();
        editor.undo();
        expect(api.findNodes('image'), isEmpty);
        expect(Uploader.placeholders(editor.state), isEmpty);
      });
    });
  }

  group('collaborative undo', () {
    test('undoes only local changes', () {
      final (:editor, :peer) = prepare(HistoryMode.collaboration, TestEditor.paragraphs(['a', 'b']));
      TestEditor.placeCursor(editor, 'a');
      pause();
      type(editor, 'L');
      pause();
      TestEditor.placeCursor(peer!, 'b');
      type(peer, 'R');
      pause();
      editor.undo();
      expect(TestEditor.textOf(editor), ['a', 'bR']);
      expect(TestEditor.textOf(peer), ['a', 'bR']);
      peer.undo();
      expect(TestEditor.textOf(editor), ['a', 'b']);
    });

    test('cannot undo remote changes', () {
      final (:editor, :peer) = prepare(HistoryMode.collaboration, TestEditor.paragraphs(['a']));
      TestEditor.placeCursor(peer!, 'a');
      type(peer, 'R');
      expect(editor.can().undo().run(), isFalse);
      expect(TestEditor.textOf(editor), ['aR']);
    });

    test('keeps an undone local edit undone after a remote edit in the same block', () {
      final (:editor, :peer) = prepare(HistoryMode.collaboration, TestEditor.paragraphs(['text']));
      TestEditor.placeCursor(editor, 'text');
      pause();
      type(editor, '-local');
      pause();
      peer!.dispatch(
        peer.state.transaction
          ..setSelection(TextSelection.create(peer.state.doc, 1))
          ..insertText('remote-'),
      );
      editor.undo();
      expect(TestEditor.textOf(editor), ['remote-text']);
      expect(TestEditor.textOf(peer), ['remote-text']);
    });
  });
}

enum HistoryMode { standalone, collaboration }
