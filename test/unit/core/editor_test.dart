import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/api/nodes.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/core/extension.dart';
import 'package:fotion/src/core/origin.dart';
import 'package:fotion/src/extensions/defaults.dart';
import 'package:fotion/src/extensions/inline.dart';
import 'package:fotion/src/extensions/links.dart';
import 'package:fotion/src/extensions/media.dart';
import 'package:fotion/src/extensions/mention.dart';
import 'package:fotion/src/extensions/placeholder.dart';
import 'package:fotion/src/extensions/ui.dart';
import 'package:fotion/src/i18n/labels.dart';
import 'package:fotion/src/state/state.dart';

import 'helpers.dart';

void main() {
  void typeInto(EditorCore editor, String text) {
    editor.dispatch(editor.state.transaction.insertText(text, editor.state.doc.child(0).nodeSize - 1));
  }

  group('EditorCore', () {
    test('does not emit an update on load and init', () {
      final updates = <Transaction>[];
      final config = EditorConfig(extensions: [FotionExtension(name: 'probe', onCreate: (editor) => editor.onUpdate.listen(updates.add))]);
      final editor = config.createEditor(content: TestEditor.paragraphs(['hello']));
      expect(updates, isEmpty);
      expect(editor.getText(), contains('hello'));
      expect(editor.state.doc.firstChild?.attrs['id'], isA<String>());
    });

    test('emits the document on change without block ids lost', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['hello']));
      final updates = <Map<String, Object?>>[];
      editor.onUpdate.listen((transaction) => updates.add(editor.getJson()));
      typeInto(editor, '!');
      expect(updates, hasLength(1));
      final paragraph = (updates.first['content'] as List).first as Map;
      expect(((paragraph['content'] as List).first as Map)['text'], 'hello!');
      expect((paragraph['attrs'] as Map)['id'], isA<String>());
    });

    test('replaces content without emitting or touching history', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['hello']));
      var updates = 0;
      editor.onUpdate.listen((transaction) => updates++);
      editor.setContent(TestEditor.paragraphs(['from server']), emitUpdate: false);
      expect(editor.getText(), contains('from server'));
      expect(updates, 0);
      expect(editor.canUndo, isFalse);
    });

    test('preserves unknown nodes through the model round trip', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          TestEditor.paragraph('a'),
          {'type': 'future', 'attrs': {'x': 1}},
        ],
      });
      typeInto(editor, 'b');
      expect((editor.getJson()['content'] as List)[1], {
        'type': 'future',
        'attrs': {'x': 1},
      });
    });

    test('reports structurally invalid content and keeps it instead of an empty document', () {
      final errors = <ContentErrorEvent>[];
      final config = EditorConfig(extensions: [FotionExtension(name: 'probe', onCreate: (editor) => editor.onContentError.listen(errors.add))]);
      final editor = config.createEditor(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'bulletList',
            'content': [TestEditor.paragraph('loose')],
          },
        ],
      });
      expect(errors, isNotEmpty);
      expect(editor.getText(), contains('loose'));
    });

    test('toggles editable without emitting', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a']));
      var updates = 0;
      editor.onUpdate.listen((transaction) => updates++);
      editor.setEditable(false);
      expect(editor.editable, isFalse);
      expect(editor.handleTextInput(1, 1, 'x'), isFalse);
      expect(updates, 0);
    });

    test('exposes content helpers and history state', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a']));
      var updates = 0;
      editor.onUpdate.listen((transaction) => updates++);
      editor.setContent('# Title\n\nText', format: ContentFormat.markdown);
      expect(((editor.getJson()['content'] as List).first as Map)['type'], 'heading');
      expect(editor.getMarkdown(), contains('# Title'));
      expect(updates, 1);
      typeInto(editor, 'x');
      expect(editor.canUndo, isTrue);
      editor.undo();
      expect(editor.canRedo, isTrue);
      editor.clear();
      expect(editor.isEmpty, isTrue);
    });

    test('exports markdown of the current document', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a']));
      typeInto(editor, 'b');
      expect(editor.getMarkdown(), 'ab');
    });

    test('reads the title in title mode', () {
      final editor = TestEditor.create(
        withTitle: true,
        content: {
          'type': 'doc',
          'content': [
            {
              'type': 'heading',
              'attrs': {'level': 1},
              'content': [
                {'type': 'text', 'text': 'Visit'},
              ],
            },
          ],
        },
      );
      typeInto(editor, ' 1');
      expect(editor.title, 'Visit 1');
    });

    test('uses the locale for placeholders', () {
      final editor = TestEditor.create(locale: FotionLocale.pl, content: {
        'type': 'doc',
        'content': [
          {'type': 'paragraph'},
        ],
      });
      final placeholders = Placeholders.of(editor);
      expect(placeholders.single.text, contains('Naciśnij'));
      expect(placeholders.single.alwaysVisible, isTrue);
    });

    test('chooses placeholder texts for titles, headings and toggles', () {
      final editor = TestEditor.create(
        withTitle: true,
        content: {
          'type': 'doc',
          'content': [
            {'type': 'heading', 'attrs': {'level': 1}},
            {'type': 'heading', 'attrs': {'level': 2}},
            {
              'type': 'details',
              'content': [
                {'type': 'detailsSummary'},
                {
                  'type': 'detailsContent',
                  'content': [TestEditor.paragraph('x')],
                },
              ],
            },
            {'type': 'paragraph'},
          ],
        },
      );
      final placeholders = Placeholders.of(editor);
      expect(placeholders.map((placeholder) => placeholder.kind), [PlaceholderKind.title, PlaceholderKind.heading, PlaceholderKind.toggle, PlaceholderKind.paragraph]);
      expect(placeholders.map((placeholder) => placeholder.text).take(3), ['Untitled', 'Heading 2', 'Toggle']);
      expect(placeholders.first.alwaysVisible, isTrue);
      expect(placeholders[1].visible(focused: false, selectionHead: 0), isFalse);
      expect(placeholders[1].visible(focused: true, selectionHead: 0), isFalse);
      expect(placeholders[1].visible(focused: true, selectionHead: 3), isTrue);
    });

    test('shows the empty toggle hint in an open toggle until the caret enters it', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'details',
            'content': [
              {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': 'child'}]},
              {'type': 'detailsContent', 'content': [{'type': 'paragraph'}]},
            ],
          },
        ],
      });
      final hint = Placeholders.of(editor).first;
      expect(hint.visible(focused: false, selectionHead: 0), isTrue);
      expect(hint.textFor(focused: false, selectionHead: 0), 'Empty toggle. Click or drop blocks inside.');
      expect(hint.textFor(focused: true, selectionHead: 2), 'Empty toggle. Click or drop blocks inside.');
      expect(hint.textFor(focused: true, selectionHead: hint.position + 1), 'Press / to insert blocks');
    });

    test('names empty list, to-do and quote lines and numbers headings like Notion', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          TestEditor.paragraph('x'),
          {'type': 'heading', 'attrs': {'level': 2}},
          {'type': 'heading', 'attrs': {'level': 3}},
          {
            'type': 'bulletList',
            'content': [
              {'type': 'listItem', 'content': [{'type': 'paragraph'}]},
              {
                'type': 'listItem',
                'content': [TestEditor.paragraph('item'), {'type': 'paragraph'}],
              },
            ],
          },
          {
            'type': 'orderedList',
            'content': [
              {'type': 'listItem', 'content': [{'type': 'paragraph'}]},
            ],
          },
          {
            'type': 'taskList',
            'content': [
              {'type': 'taskItem', 'attrs': {'checked': false}, 'content': [{'type': 'paragraph'}]},
            ],
          },
          {'type': 'blockquote', 'content': [{'type': 'paragraph'}]},
          {'type': 'paragraph'},
        ],
      });
      final placeholders = Placeholders.of(editor);
      expect(placeholders.map((placeholder) => placeholder.text), ['Heading 2', 'Heading 3', 'List', 'Press / to insert blocks', 'List', 'Type @ to assign or add a due date', 'Empty quote', 'Press / to insert blocks']);
      expect(placeholders.map((placeholder) => placeholder.kind).skip(2), [PlaceholderKind.list, PlaceholderKind.paragraph, PlaceholderKind.list, PlaceholderKind.task, PlaceholderKind.quote, PlaceholderKind.paragraph]);
    });

    test('shows one placeholder at a time', () {
      const option = PlaceholderOption(paragraph: 'Hint');
      const labels = FotionLabels.of(FotionLocale.en);
      final editor = TestEditor.create(content: TestEditor.paragraphs(['', '']));
      final placeholders = Placeholders.collect(editor, editor.state, option, labels);
      expect(placeholders.map((placeholder) => placeholder.text), ['Hint', 'Hint']);
      expect(placeholders.map((placeholder) => placeholder.visible(focused: false, selectionHead: 1)), [true, false]);
      expect(placeholders.map((placeholder) => placeholder.visible(focused: true, selectionHead: 3)), [false, true]);
    });

    test('emits transaction origins and selection updates', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['abc']));
      final selections = <SelectionEvent>[];
      final transactions = <TransactionEvent>[];
      editor.onSelectionUpdate.listen(selections.add);
      editor.onTransaction.listen(transactions.add);
      editor.chain().setTextSelection(2).run();
      typeInto(editor, 'x');
      expect(selections, isNotEmpty);
      expect(transactions.last.origin, ChangeOrigin.local);
      expect(transactions.last.docChanged, isTrue);
      editor.dispatch(editor.state.transaction.insertText('r', 1).setMeta(ChangeOrigin.remoteMeta, true));
      expect(transactions.last.origin, ChangeOrigin.remote);
      expect(ChangeOrigin.last(editor.state), ChangeOrigin.remote);
    });

    test('assigns block ids only after the collaboration provider is synced', () {
      final editor = const EditorConfig(collaborating: true).createEditor();
      editor.dispatch(editor.state.transaction.insert(0, editor.schema.nodes['paragraph']!.create(null, editor.schema.text('remote'))).setMeta(ChangeOrigin.remoteMeta, true));
      editor.dispatch(editor.state.transaction.insertText('local', 1));
      expect(editor.state.doc.firstChild?.attrs['id'], isNull);
      editor.markSynced();
      expect(editor.state.doc.firstChild?.attrs['id'], isA<String>());
    });

    test('lets a host extension with the same name replace a default', () {
      final config = EditorConfig(extensions: [const FotionExtension(name: 'blockMove')]);
      final editor = config.createEditor(content: TestEditor.paragraphs(['a', 'b']));
      TestEditor.placeCursor(editor, 'a');
      expect(TestEditor.keyDown(editor, 'ArrowDown', alt: true, shift: true), isFalse);
      expect(editor.extensions.where((extension) => extension.name == 'blockMove'), hasLength(1));
    });

    test('toggles a node popover target without history', () {
      final chip = FotionBlock(name: 'chip', kind: BlockKind.inline, attrs: const {'label': BlockAttribute('x'), 'status': BlockAttribute('new')});
      final editor = TestEditor.create(blocks: [chip], content: {
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'a '},
              {'type': 'chip', 'attrs': {'label': 'Ada'}},
            ],
          },
        ],
      });
      final api = NodeApi(editor);
      final ui = UiStorage.of(editor);
      final transactions = <TransactionEvent>[];
      editor.onTransaction.listen(transactions.add);
      ui.togglePopover(editor, () => api.findNodes('chip').firstOrNull?.position);
      expect(ui.popoverPosition, 3);
      expect(transactions.single.transaction.getMeta(EditorMeta.popover), isTrue);
      expect(editor.canUndo, isFalse);
      ui.togglePopover(editor, null);
      expect(ui.popoverPosition, isNull);
    });

    test('runs Mod-k only with a selection and a link opener', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['abc']));
      var opened = 0;
      UiStorage.of(editor).openLink = () => opened++;
      editor.chain().setTextSelection(2).run();
      expect(TestEditor.keyDown(editor, 'k', ctrl: true), isFalse);
      editor.chain().setTextSelection(1, 3).run();
      expect(TestEditor.keyDown(editor, 'k', ctrl: true), isTrue);
      expect(opened, 1);
    });

    test('selects the title or the content with select all in title mode', () {
      final editor = TestEditor.create(
        withTitle: true,
        content: {
          'type': 'doc',
          'content': [
            {
              'type': 'heading',
              'attrs': {'level': 1},
              'content': [
                {'type': 'text', 'text': 'Weekly'},
              ],
            },
            TestEditor.paragraph('body'),
          ],
        },
      );
      TestEditor.placeCursor(editor, 'Weekly', 2);
      TestEditor.keyDown(editor, 'a', ctrl: true);
      expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to), 'Weekly');
      TestEditor.placeCursor(editor, 'body', 1);
      TestEditor.keyDown(editor, 'a', ctrl: true);
      expect(editor.state.doc.textBetween(editor.state.selection.from, editor.state.selection.to), 'body');
      expect(editor.state.selection.from, greaterThanOrEqualTo(editor.state.doc.firstChild!.nodeSize));
    });

    test('skips the header widget with arrow keys', () {
      final editor = TestEditor.create(
        withTitle: true,
        header: true,
        content: {
          'type': 'doc',
          'content': [
            {
              'type': 'heading',
              'attrs': {'level': 1},
              'content': [
                {'type': 'text', 'text': 'Visit'},
              ],
            },
            TestEditor.paragraph('body'),
          ],
        },
      );
      final titleSize = editor.state.doc.firstChild!.nodeSize;
      expect(editor.decorations.decorations.where((decoration) => decoration.key == 'header').single.from, titleSize);
      TestEditor.placeCursor(editor, 'Visit');
      expect(TestEditor.keyDown(editor, 'ArrowDown'), isTrue);
      expect(editor.state.selection.from, titleSize + 1);
      expect(TestEditor.keyDown(editor, 'ArrowUp'), isTrue);
      expect(editor.state.selection.from, titleSize - 1);
    });
  });

  group('editing behaviours', () {
    test('Enter splits a block and gives the new block its own id', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['one', 'two']));
      TestEditor.placeCursor(editor, 'two', 1);
      TestEditor.keyDown(editor, 'Enter');
      final ids = [for (var index = 0; index < editor.state.doc.childCount; index++) editor.state.doc.child(index).attrs['id']];
      expect(ids.toSet().length, ids.length);
      expect(TestEditor.textOf(editor), ['one', 't', 'wo']);
    });

    test('Backspace after a callout appends the block to its last line', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'callout',
            'content': [TestEditor.paragraph('note')],
          },
          TestEditor.paragraph('Owner'),
        ],
      });
      TestEditor.placeCursor(editor, 'Owner', 0);
      TestEditor.keyDown(editor, 'Backspace');
      expect(TestEditor.types(editor).first, 'callout');
      expect(TestEditor.textOf(editor).first, 'noteOwner');
    });

    test('markdown shortcuts create blocks and marks', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '## Shortcut');
      expect(editor.state.doc.firstChild?.type.name, 'heading');
      expect(editor.state.doc.firstChild?.attrs['level'], 2);
      TestEditor.keyDown(editor, 'Enter');
      TestEditor.typeWithRules(editor, '- bullet');
      expect(TestEditor.types(editor), contains('bulletList'));
      TestEditor.keyDown(editor, 'Enter');
      TestEditor.keyDown(editor, 'Enter');
      TestEditor.typeWithRules(editor, 'a **bold** and `code` ');
      final last = editor.state.selection.resolvedFrom.parent;
      expect(last.textContent, 'a bold and code ');
      expect(last.child(1).marks.single.type.name, 'bold');
      expect(last.child(3).marks.single.type.name, 'code');
    });

    test('creates ordered lists, code blocks and dividers from shortcuts', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '3. three');
      expect(editor.state.doc.firstChild?.type.name, 'orderedList');
      expect(editor.state.doc.firstChild?.attrs['start'], 3);
      final second = TestEditor.create(content: TestEditor.paragraphs(['']));
      second.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(second, '```ts');
      expect(second.state.doc.firstChild?.type.name, 'codeBlock');
      expect(second.state.doc.firstChild?.textContent, 'ts');
      final third = TestEditor.create(content: TestEditor.paragraphs(['']));
      third.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(third, '---');
      expect(TestEditor.types(third).first, 'horizontalRule');
    });

    test('list items split, sink and lift with the keyboard', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '- one');
      TestEditor.keyDown(editor, 'Enter');
      TestEditor.typeWithRules(editor, 'two');
      expect(editor.state.doc.firstChild!.childCount, 2);
      TestEditor.keyDown(editor, 'Tab');
      expect(editor.state.doc.firstChild!.childCount, 1);
      TestEditor.keyDown(editor, 'Tab', shift: true);
      expect(editor.state.doc.firstChild!.childCount, 2);
      TestEditor.keyDown(editor, 'Enter');
      TestEditor.keyDown(editor, 'Enter');
      expect(TestEditor.types(editor), ['bulletList', 'paragraph', 'paragraph']);
      expect(editor.state.selection.resolvedFrom.depth, 1);
    });

    test('toggles marks with shortcuts and keeps a single highlight shortcut', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['word']));
      editor.chain().setTextSelection(1, 5).run();
      TestEditor.keyDown(editor, 'b', ctrl: true);
      expect(editor.isActive('bold'), isTrue);
      TestEditor.keyDown(editor, 'h', ctrl: true, shift: true);
      expect(editor.getAttributes('highlight')['color'], 'yellow');
      TestEditor.keyDown(editor, 'b', ctrl: true);
      expect(editor.isActive('bold'), isFalse);
    });

    test('autolinks typed urls and links a pasted url over a selection', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, 'see example.com ');
      final text = editor.state.doc.firstChild!;
      expect(text.child(1).marks.single.attrs['href'], 'https://example.com');
      final second = TestEditor.create(content: TestEditor.paragraphs(['link me']));
      second.chain().setTextSelection(1, 5).run();
      expect(second.handlePaste(const PasteEvent(text: 'https://a.pl')), isTrue);
      expect(second.state.doc.firstChild!.firstChild!.marks.single.attrs['href'], 'https://a.pl');
      expect(second.state.doc.textContent, 'link me');
    });

    test('pastes plain text as paragraphs and youtube urls as embeds', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      editor.handlePaste(const PasteEvent(text: 'one\ntwo'));
      expect(TestEditor.textOf(editor).sublist(0, 2), ['one', 'two']);
      final second = TestEditor.create(content: TestEditor.paragraphs(['']));
      second.chain().setTextSelection(1).run();
      second.handlePaste(const PasteEvent(text: 'https://youtu.be/dQw4w9WgXcQ'));
      expect(TestEditor.types(second).first, 'youtube');
    });

    test('pastes markdown text as blocks', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['alpha', '']));
      editor.chain().setTextSelection(editor.state.doc.content.size - 1).run();
      expect(editor.handlePaste(const PasteEvent(text: '# Heading\n\n- one\n- two\n\n1. first\n\n> quote\n\ntext with **bold**')), isTrue);
      expect(TestEditor.types(editor), ['paragraph', 'heading', 'bulletList', 'orderedList', 'blockquote', 'paragraph']);
      expect(editor.state.doc.lastChild!.child(1).marks.map((mark) => mark.type.name), ['bold']);
    });

    test('pastes every table row as a paragraph with separated cells', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      editor.handlePaste(const PasteEvent(html: '<p>before</p><table><tr><th>a</th><th>b</th></tr><tr><td>1</td><td>2</td></tr></table>'));
      expect(TestEditor.textOf(editor).sublist(0, 3), ['before', 'a | b', '1 | 2']);
    });

    test('keeps pasted markdown literal in a code block and in the title', () {
      final code = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'codeBlock',
            'content': [
              {'type': 'text', 'text': 'code'},
            ],
          },
        ],
      });
      TestEditor.placeCursor(code, 'code');
      code.handlePaste(const PasteEvent(text: '# not a heading'));
      expect(code.state.doc.firstChild!.textContent, 'code# not a heading');
      final titled = TestEditor.create(withTitle: true, content: {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [
              {'type': 'text', 'text': 'Title'},
            ],
          },
        ],
      });
      TestEditor.placeCursor(titled, 'Title');
      titled.handlePaste(const PasteEvent(text: '- item'));
      expect(titled.state.doc.firstChild!.textContent, 'Title- item');
    });

    test('keeps a triple Enter inside a code block and inserts hard breaks with Shift-Enter after it', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'codeBlock',
            'content': [
              {'type': 'text', 'text': 'code'},
            ],
          },
        ],
      });
      TestEditor.placeCursor(editor, 'code');
      TestEditor.keyDown(editor, 'Enter');
      TestEditor.keyDown(editor, 'Enter');
      expect(editor.state.doc.firstChild!.textContent, 'code\n\n');
      TestEditor.keyDown(editor, 'Enter');
      expect(editor.state.doc.firstChild!.textContent, 'code\n\n\n');
      expect(editor.state.selection.resolvedFrom.parent.type.name, 'codeBlock');
      TestEditor.keyDown(editor, 'ArrowDown');
      TestEditor.typeWithRules(editor, 'a');
      TestEditor.keyDown(editor, 'Enter', shift: true);
      expect(editor.state.selection.resolvedFrom.parent.lastChild?.type.name, 'hardBreak');
    });

    test('Enter in a closed toggle summary inserts a new toggle after it', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'details',
            'content': [
              {
                'type': 'detailsSummary',
                'content': [
                  {'type': 'text', 'text': 'Summary'},
                ],
              },
              {
                'type': 'detailsContent',
                'content': [TestEditor.paragraph('Body')],
              },
            ],
          },
          TestEditor.paragraph('after'),
        ],
      });
      TestEditor.placeCursor(editor, 'Summary');
      TestEditor.keyDown(editor, 'Enter');
      expect(TestEditor.types(editor), ['details', 'details', 'paragraph']);
      expect(editor.state.selection.resolvedFrom.parent.type.name, 'detailsSummary');
      expect(editor.state.selection.resolvedFrom.parent.textContent, '');
      editor.toggleVisibility = (position) => true;
      TestEditor.placeCursor(editor, 'Summary');
      TestEditor.keyDown(editor, 'Enter');
      expect(editor.state.doc.firstChild!.child(1).childCount, 2);
    });

    test('keeps a dismissed slash menu closed while typing the same query', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '/quo');
      TestEditor.keyDown(editor, 'Escape');
      TestEditor.typeWithRules(editor, 'te');
      expect(editor.decorations.decorations.where((decoration) => decoration.hasClass('votion-slash-query')), isEmpty);
    });

    test('converts a toggle summary back to a paragraph with Backspace', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'details',
            'content': [
              {
                'type': 'detailsSummary',
                'content': [
                  {'type': 'text', 'text': 'Summary'},
                ],
              },
              {
                'type': 'detailsContent',
                'content': [TestEditor.paragraph('Body')],
              },
            ],
          },
        ],
      });
      TestEditor.placeCursor(editor, 'Summary', 0);
      TestEditor.keyDown(editor, 'Backspace');
      expect(TestEditor.types(editor).sublist(0, 2), ['paragraph', 'paragraph']);
      expect(TestEditor.textOf(editor).sublist(0, 2), ['Summary', 'Body']);
    });

    test('moves a block and the blocks after it out of the toggle on Shift-Tab', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'details',
            'content': [
              {
                'type': 'detailsSummary',
                'content': [
                  {'type': 'text', 'text': 'Summary'},
                ],
              },
              {
                'type': 'detailsContent',
                'content': [TestEditor.paragraph('Body'), TestEditor.paragraph('More')],
              },
            ],
          },
        ],
      });
      TestEditor.placeCursor(editor, 'Body', 2);
      expect(TestEditor.keyDown(editor, 'Tab', shift: true), isTrue);
      expect(TestEditor.types(editor).sublist(0, 3), ['details', 'paragraph', 'paragraph']);
      expect(editor.state.doc.firstChild!.textContent, 'Summary');
      expect(TestEditor.textOf(editor).sublist(1, 3), ['Body', 'More']);
      expect(editor.state.selection.resolvedFrom.parent.textContent, 'Body');
      expect(editor.state.selection.resolvedFrom.parentOffset, 2);
    });

    test('pulls the text of the first list item into the block on Delete', () {
      Map<String, Object?> listDocument(List<String> items) => {
            'type': 'doc',
            'content': [
              TestEditor.paragraph('alpha'),
              {
                'type': 'bulletList',
                'content': [
                  for (final text in items)
                    {
                      'type': 'listItem',
                      'content': [TestEditor.paragraph(text)],
                    },
                ],
              },
            ],
          };
      final editor = TestEditor.create(content: listDocument(['one', 'two']));
      TestEditor.placeCursor(editor, 'alpha');
      expect(TestEditor.keyDown(editor, 'Delete'), isTrue);
      expect(editor.state.doc.child(0).textContent, 'alphaone');
      expect(editor.state.doc.child(1).childCount, 1);
      expect(editor.state.doc.child(1).textContent, 'two');
      expect(editor.state.selection.from, 6);
      final single = TestEditor.create(content: listDocument(['one']));
      TestEditor.placeCursor(single, 'alpha');
      TestEditor.keyDown(single, 'Delete');
      expect(single.state.doc.child(0).textContent, 'alphaone');
      expect(single.state.doc.child(1).type.name, 'paragraph');
    });

    test('replaces arrows, dashes and comparison signs while typing but not in code', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, 'a -> b <- c -- d => e != f >= g <= h <-> i');
      expect(editor.state.doc.firstChild!.textContent, 'a → b ← c — d ⇒ e ≠ f ≥ g ≤ h ↔ i');
      final divider = TestEditor.create(content: TestEditor.paragraphs(['']));
      divider.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(divider, '---');
      expect(divider.state.doc.firstChild!.type.name, 'horizontalRule');
      final code = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {'type': 'codeBlock'},
        ],
      });
      code.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(code, 'a -> b');
      expect(code.state.doc.firstChild!.textContent, 'a -> b');
    });

    test('turns a paragraph into a toggle with the text as its title', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['Plan', 'next']));
      TestEditor.placeCursor(editor, 'Plan', 2);
      expect(editor.chain().clearNodes().setDetails().run(), isTrue);
      final toggle = editor.state.doc.firstChild!;
      expect(toggle.type.name, 'details');
      expect(toggle.firstChild!.textContent, 'Plan');
      expect(toggle.lastChild!.childCount, 1);
      expect(toggle.lastChild!.textContent, '');
      expect(editor.state.selection.resolvedFrom.parent.type.name, 'detailsSummary');
      expect(editor.state.selection.resolvedFrom.parentOffset, 4);
    });

    for (final (name, node) in [
      ('a paragraph', TestEditor.paragraph('xx')),
      (
        'a heading',
        {
          'type': 'heading',
          'attrs': {'level': 1},
          'content': [
            {'type': 'text', 'text': 'xx'},
          ],
        },
      ),
      (
        'a code block',
        {
          'type': 'codeBlock',
          'content': [
            {'type': 'text', 'text': 'xx'},
          ],
        },
      ),
      (
        'a bullet',
        {
          'type': 'bulletList',
          'content': [
            {
              'type': 'listItem',
              'content': [TestEditor.paragraph('xx')],
            },
          ],
        },
      ),
    ]) {
      test('leaves $name unchanged on Mod-Enter', () {
        final editor = TestEditor.create(content: {
          'type': 'doc',
          'content': [
            node,
            {'type': 'paragraph'},
          ],
        });
        final before = editor.state.doc.toString();
        TestEditor.placeCursor(editor, 'xx', 1);
        expect(TestEditor.keyDown(editor, 'Enter', ctrl: true), isTrue);
        expect(editor.state.doc.toString(), before);
        expect(editor.state.selection.resolvedFrom.parentOffset, 1);
      });
    }

    test('checks a to-do selected as a block with Mod-Enter and keeps it selected', () {
      final editor = TestEditor.create(content: {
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
      TestEditor.placeCursor(editor, 'task', 1);
      TestEditor.keyDown(editor, 'Escape');
      expect(TestEditor.keyDown(editor, 'Enter', ctrl: true), isTrue);
      expect(editor.state.doc.firstChild!.firstChild!.attrs['checked'], isTrue);
      expect(editor.state.selection, isA<NodeSelection>());
    });

    test('sets every selected to-do to the opposite of the first one with Mod-Enter', () {
      Map<String, Object?> item(String text, bool checked) => {
            'type': 'taskItem',
            'attrs': {'checked': checked},
            'content': [TestEditor.paragraph(text)],
          };
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'taskList',
            'content': [item('one', true), item('two', false), item('three', false), item('four', true)],
          },
        ],
      });
      List<bool> states() {
        final result = <bool>[];
        editor.state.doc.descendants((node, position, parent, index) {
          if (node.type.name == 'taskItem') result.add(node.attrs['checked'] == true);
          return true;
        });
        return result;
      }

      TestEditor.placeCursor(editor, 'one', 1);
      final from = editor.state.selection.from;
      TestEditor.placeCursor(editor, 'three', 2);
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.create(editor.state.doc, from, editor.state.selection.from)));
      expect(TestEditor.keyDown(editor, 'Enter', ctrl: true), isTrue);
      expect(states(), [false, false, false, true]);
      expect(TestEditor.keyDown(editor, 'Enter', ctrl: true), isTrue);
      expect(states(), [true, true, true, true]);
    });

    test('checks a to-do and toggles a toggle with Mod-Enter', () {
      final task = TestEditor.create(content: {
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
      TestEditor.placeCursor(task, 'task', 2);
      expect(TestEditor.keyDown(task, 'Enter', ctrl: true), isTrue);
      expect(task.state.doc.firstChild!.firstChild!.attrs['checked'], isTrue);
      TestEditor.keyDown(task, 'Enter', ctrl: true);
      expect(task.state.doc.firstChild!.firstChild!.attrs['checked'], isFalse);
      expect(task.state.doc.textContent, 'task');
      final toggle = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'details',
            'content': [
              {
                'type': 'detailsSummary',
                'content': [
                  {'type': 'text', 'text': 'Summary'},
                ],
              },
              {
                'type': 'detailsContent',
                'content': [TestEditor.paragraph('Body')],
              },
            ],
          },
        ],
      });
      final toggled = <int>[];
      toggle.toggleDetails = toggled.add;
      TestEditor.placeCursor(toggle, 'Summary', 2);
      expect(TestEditor.keyDown(toggle, 'Enter', ctrl: true), isTrue);
      expect(toggled, [0]);
    });

    test('indents a code block with Tab', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {
            'type': 'codeBlock',
            'content': [
              {'type': 'text', 'text': 'code'},
            ],
          },
        ],
      });
      TestEditor.placeCursor(editor, 'code', 0);
      expect(TestEditor.keyDown(editor, 'Tab'), isTrue);
      expect(editor.state.doc.firstChild!.textContent, '  code');
    });

    test('converts a toggle summary to a paragraph, not a heading, in a document with a title', () {
      final editor = TestEditor.create(withTitle: true, content: {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [
              {'type': 'text', 'text': 'Title'},
            ],
          },
          {
            'type': 'details',
            'content': [
              {
                'type': 'detailsSummary',
                'content': [
                  {'type': 'text', 'text': 'Summary'},
                ],
              },
              {
                'type': 'detailsContent',
                'content': [TestEditor.paragraph('Body')],
              },
            ],
          },
        ],
      });
      TestEditor.placeCursor(editor, 'Summary', 0);
      TestEditor.keyDown(editor, 'Backspace');
      expect(TestEditor.types(editor).sublist(0, 3), ['heading', 'paragraph', 'paragraph']);
      expect(TestEditor.textOf(editor).sublist(1, 3), ['Summary', 'Body']);
    });
  });

  group('helpers', () {
    test('normalizes link popover urls', () {
      expect(LinkSupport.normalizeUrl(' example.com '), 'https://example.com');
      expect(LinkSupport.normalizeUrl('mailto:a@b.c'), 'mailto:a@b.c');
      expect(LinkSupport.normalizeUrl('/path'), '/path');
      expect(LinkSupport.normalizeUrl('#hash'), '#hash');
      expect(LinkSupport.normalizeUrl('http://x.pl'), 'http://x.pl');
    });

    test('decides what a link click does', () {
      expect(LinkSupport.decide(href: 'https://a.pl', primaryButton: false), LinkClickAction.ignore);
      expect(LinkSupport.decide(href: 'https://a.pl', onLinkClick: (href, prevent) => prevent()), LinkClickAction.prevented);
      expect(LinkSupport.decide(href: 'https://a.pl', editable: false), LinkClickAction.open);
      expect(LinkSupport.decide(href: 'https://a.pl', modifier: true), LinkClickAction.open);
      expect(LinkSupport.decide(href: 'https://a.pl'), LinkClickAction.placeCaret);
    });

    test('validates youtube links and builds embed urls', () {
      expect(YoutubeUrls.isLinkBoxUrl('youtu.be/dQw4w9WgXcQ'), isTrue);
      expect(YoutubeUrls.isLinkBoxUrl('https://example.com/video'), isFalse);
      expect(YoutubeUrls.normalizeLinkBoxUrl('youtu.be/dQw4w9WgXcQ'), 'https://youtu.be/dQw4w9WgXcQ');
      expect(YoutubeUrls.embedUrl('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), 'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?rel=1');
      expect(YoutubeUrls.embedUrl('https://www.youtube.com/watch?v=dQw4w9WgXcQ', start: 30), 'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?start=30&rel=1');
      expect(YoutubeUrls.embedUrl('https://youtu.be/dQw4w9WgXcQ'), 'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ');
    });
  });

  group('single line field', () {
    test('keeps one paragraph, submits on Enter and joins pasted lines', () {
      final submitted = <Map<String, Object?>>[];
      final editor = InlineConfig(onSubmit: submitted.add).createEditor();
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, 'First');
      expect(TestEditor.keyDown(editor, 'Enter'), isTrue);
      expect(submitted, hasLength(1));
      TestEditor.keyDown(editor, 'Enter', shift: true);
      expect(editor.state.doc.childCount, 1);
      editor.chain().setTextSelection(6).run();
      editor.handlePaste(const PasteEvent(text: 'second\nthird'));
      expect(editor.state.doc.childCount, 1);
      expect(editor.getText(), 'Firstsecond third');
    });

    test('searches mentions of allowed groups without a trigger character and drops loose text', () async {
      final people = Mentions.create(MentionOptions(
        name: 'people',
        char: '@',
        node: 'person',
        items: (query, token) => [
          const MentionItem(id: 'ada', label: 'Ada Lovelace', group: 'People'),
          const MentionItem(id: 'design', label: 'Design team', group: 'Teams'),
        ].where((item) => item.label.toLowerCase().contains(query.toLowerCase())).toList(),
      ));
      final person = FotionBlock(name: 'person', kind: BlockKind.inline, attrs: const {'id': BlockAttribute(null), 'label': BlockAttribute('')});
      final editor = InlineConfig(
        allow: const InlineAllow(text: false, mentionGroups: ['People']),
        blocks: [person],
        extensions: [people],
      ).createEditor();
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, 'design');
      final controller = Mentions.controller(editor, 'people')!;
      expect(controller.active, isTrue);
      expect((await controller.fetch())!.map((item) => item.label), isEmpty);
      editor.chain().selectAll().run();
      TestEditor.typeWithRules(editor, 'ada');
      final items = (await controller.fetch())!;
      expect(items.map((item) => item.label), ['Ada Lovelace']);
      controller.select(items.single);
      expect(NodeApi(editor).findNodes('person'), hasLength(1));
      TestEditor.typeWithRules(editor, 'loose');
      editor.focus();
      editor.blur();
      expect(editor.getText(), isNot(contains('loose')));
      expect(NodeApi(editor).findNodes('person'), hasLength(1));
    });

    test('ignores @ in a text only field', () {
      final editor = InlineConfig(allow: const InlineAllow(mentionGroups: []), dateMentions: false).createEditor();
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '@ada');
      expect(Mentions.controller(editor, 'dates')!.active, isFalse);
    });

    test('detects the dates only mode', () {
      expect(const InlineAllow(text: false, mentionGroups: []).datesOnly(dateMentions: true), isTrue);
      expect(const InlineAllow(text: false, mentionGroups: [], dates: false).datesOnly(dateMentions: true), isFalse);
      expect(const InlineAllow().datesOnly(dateMentions: true), isFalse);
    });
  });
}
