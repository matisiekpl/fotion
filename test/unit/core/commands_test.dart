import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/commands/registry.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/extensions/slash.dart';
import 'package:fotion/src/extensions/ui.dart';
import 'package:fotion/src/i18n/labels.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';

import 'helpers.dart';

void main() {
  const en = FotionLabels.of(FotionLocale.en);
  const pl = FotionLabels.of(FotionLocale.pl);
  final commands = CommandRegistry.createDefaults(en);

  List<String> ids(List<CommandItem> items) => [for (final item in items) item.id];

  CommandItem byId(String id) => commands.firstWhere((item) => item.id == id);

  EditorCore make([Object? content]) => TestEditor.create(content: content ?? TestEditor.paragraphs(['item']));

  group('command registry', () {
    test('contains every built-in block', () {
      expect(ids(commands), [
        'text', 'heading1', 'heading2', 'heading3', 'heading4', 'heading5', 'heading6', 'bulletList', 'orderedList', 'taskList', 'toggle', 'quote', 'callout',
        'code', 'divider', 'image', 'video', 'file', 'youtube',
      ]);
    });

    test('ranks title prefixes before keywords and descriptions', () {
      expect(ids(CommandRegistry.filter(commands, 'head')).sublist(0, 6), ['heading1', 'heading2', 'heading3', 'heading4', 'heading5', 'heading6']);
      expect(ids(CommandRegistry.filter(commands, 'h2')).first, 'heading2');
      expect(ids(CommandRegistry.filter(commands, 'todo')), ['taskList']);
      expect(ids(CommandRegistry.filter(commands, 'LIST')).sublist(0, 3), ['bulletList', 'orderedList', 'taskList']);
      expect(CommandRegistry.filter(commands, 'zzz'), isEmpty);
    });

    test('matches a heading with or without a space before its level', () {
      expect(ids(CommandRegistry.filter(commands, 'heading1')).first, 'heading1');
      expect(ids(CommandRegistry.filter(commands, 'heading 1')).first, 'heading1');
      expect(ids(CommandRegistry.filter(commands, 'Heading3')).first, 'heading3');
    });

    test('ignores diacritics and case in queries', () {
      final polish = CommandRegistry.createDefaults(pl);
      expect(ids(CommandRegistry.filter(polish, 'naglowek 2')).first, 'heading2');
      expect(ids(CommandRegistry.filter(polish, 'LISTA ZADAN')).first, 'taskList');
    });

    test('hides items whose visible guard fails', () {
      final editor = make();
      expect(ids(CommandRegistry.filter(commands, '', editor)), isNot(contains('image')));
      UiStorage.of(editor).uploadEnabled = true;
      expect(ids(CommandRegistry.filter(commands, '', editor)), contains('image'));
    });

    for (final kind in ['image', 'video', 'file']) {
      test('inserts an upload box for $kind in place of the slash query', () {
        final editor = make(TestEditor.paragraphs(['/x']));
        byId(kind).command(editor, (from: 1, to: 3));
        final box = editor.state.doc.firstChild!;
        expect(box.type.name, 'mediaUpload');
        expect(box.attrs['kind'], kind);
        expect(UiStorage.of(editor).pendingUpload, box.attrs['id']);
        expect(editor.getText(), isNot(contains('/x')));
      });
    }

    test('groups items in first-appearance order', () {
      expect(CommandRegistry.group(commands).map((group) => group.name), [en[LabelKey.groupBasic], en[LabelKey.groupMedia]]);
    });

    test('lets the host replace or extend the defaults', () {
      final custom = CommandItem(id: 'x', title: 'X', command: (editor, range) {});
      expect(ids(CommandRegistry.resolve(commands, replace: [custom])), ['x']);
      final extended = CommandRegistry.resolve(commands, transform: (defaults) => [...defaults.where((item) => item.id != 'youtube'), custom]);
      expect(ids(extended).sublist(extended.length - 2), ['file', 'x']);
    });

    test('creates slash items for custom blocks and calls onInsert', () {
      final calls = <String>[];
      final poll = FotionBlock(
        name: 'poll',
        slash: BlockSlash(
          title: const LocalizedText('Poll'),
          onInsert: (context) {
            calls.add('insert');
            context.insert({});
          },
        ),
      );
      final items = CommandRegistry.createBlockItems([poll, FotionBlock(name: 'hidden')], en);
      expect(ids(items), ['poll']);
      expect(items.first.group, en[LabelKey.groupCustom]);
      final editor = TestEditor.create(blocks: [poll], content: TestEditor.paragraphs(['a']));
      TestEditor.placeCursor(editor, 'a');
      items.first.command(editor, null);
      expect(calls, ['insert']);
      expect(editor.state.doc.child(1).type.name, 'poll');
    });
  });

  group('turn into', () {
    const cases = {
      'heading3': 'heading',
      'bulletList': 'bulletList',
      'orderedList': 'orderedList',
      'taskList': 'taskList',
      'toggle': 'details',
      'quote': 'blockquote',
      'callout': 'callout',
      'code': 'codeBlock',
    };
    for (final entry in cases.entries) {
      test('turns a paragraph into ${entry.key}', () {
        final editor = make();
        TestEditor.placeCursor(editor, 'item');
        byId(entry.key).command(editor, null);
        expect(editor.state.doc.firstChild?.type.name, entry.value);
        expect(editor.getText(), contains('item'));
      });
    }

    test('converts between list types and back to text', () {
      final editor = make();
      TestEditor.placeCursor(editor, 'item');
      byId('bulletList').command(editor, null);
      byId('orderedList').command(editor, null);
      expect(editor.state.doc.firstChild?.type.name, 'orderedList');
      byId('text').command(editor, null);
      expect(editor.state.doc.firstChild?.type.name, 'paragraph');
      expect(TestEditor.textOf(editor).first, 'item');
    });

    test('does not toggle off when the block already has the target type', () {
      final editor = make();
      TestEditor.placeCursor(editor, 'item');
      byId('bulletList').command(editor, null);
      byId('bulletList').command(editor, null);
      expect(editor.state.doc.firstChild?.type.name, 'bulletList');
    });

    test('inserts a divider from the slash range', () {
      final editor = make(TestEditor.paragraphs(['/div']));
      byId('divider').command(editor, (from: 1, to: 5));
      expect(TestEditor.types(editor), contains('horizontalRule'));
      expect(editor.getText(), isNot(contains('/div')));
    });
  });

  group('task list shortcut', () {
    const shortcuts = {'- [ ] ': false, '- [] ': false, '- [x] ': true, '[ ] ': false};
    for (final entry in shortcuts.entries) {
      test('turns "${entry.key}" into a to-do item', () {
        final editor = make(TestEditor.paragraphs(['']));
        editor.chain().setTextSelection(1).run();
        TestEditor.typeWithRules(editor, '${entry.key}task');
        expect(editor.state.doc.firstChild?.type.name, 'taskList');
        expect(editor.state.doc.firstChild?.firstChild?.attrs['checked'], entry.value);
        expect(editor.state.doc.textContent, 'task');
      });
    }

    Map<String, dynamic> bullet(String value) => {
          'type': 'listItem',
          'content': [value.isEmpty ? {'type': 'paragraph'} : TestEditor.paragraph(value)],
        };

    for (final (name, items, position, expected) in [
      ('the last', [bullet('')], 3, 'doc(horizontalRule, paragraph, paragraph)'),
      ('a middle', [bullet('a'), bullet(''), bullet('c')], 8, 'doc(bulletList(listItem(paragraph("a"))), horizontalRule, paragraph, bulletList(listItem(paragraph("c"))), paragraph)'),
    ]) {
      test('replaces $name empty bullet with a divider and an empty line when three dashes are typed', () {
        final editor = make({
          'type': 'doc',
          'content': [
            {'type': 'bulletList', 'content': items},
          ],
        });
        editor.chain().setTextSelection(position).run();
        TestEditor.typeWithRules(editor, '---');
        expect(editor.state.doc.toString(), expected);
        final from = editor.state.selection.resolvedFrom;
        expect(from.parent.type.name, 'paragraph');
        expect(from.depth, 1);
        expect(editor.state.doc.child(from.index(0) - 1).type.name, 'horizontalRule');
      });
    }

    for (final marker in ['"', '|']) {
      test('turns $marker into a quote', () {
        final editor = make(TestEditor.paragraphs(['']));
        editor.chain().setTextSelection(1).run();
        TestEditor.typeWithRules(editor, '$marker quoted');
        expect(editor.state.doc.firstChild?.type.name, 'blockquote');
        expect(editor.state.doc.firstChild?.textContent, 'quoted');
      });
    }

    for (final (name, content, place, expected) in <(String, Map<String, dynamic>, void Function(EditorCore), String)>[
      ('an empty line', TestEditor.paragraphs(['one', '']), (target) => target.chain().setTextSelection(target.state.doc.content.size - 1).run(), 'doc(paragraph("one"), details(detailsSummary, detailsContent(paragraph)), paragraph)'),
      ('a line with text', TestEditor.paragraphs(['one', 'text']), (target) => TestEditor.placeCursor(target, 'text', 0), 'doc(paragraph("one"), details(detailsSummary("text"), detailsContent(paragraph)), paragraph)'),
      (
        'an empty bullet',
        {
          'type': 'doc',
          'content': [
            {
              'type': 'bulletList',
              'content': [
                {
                  'type': 'listItem',
                  'content': [
                    {'type': 'paragraph'},
                  ],
                },
              ],
            },
          ],
        },
        (target) => target.chain().setTextSelection(3).run(),
        'doc(details(detailsSummary, detailsContent(paragraph)), paragraph)',
      ),
    ]) {
      test('turns $name into a toggle with the greater-than shortcut', () {
        final editor = make(content);
        place(editor);
        TestEditor.typeWithRules(editor, '> ');
        expect(editor.state.doc.toString(), expected);
        expect(editor.state.selection.resolvedFrom.parent.type.name, 'detailsSummary');
        expect(editor.state.selection.resolvedFrom.parentOffset, 0);
      });
    }

    test('converts only the current item of a longer bulleted list', () {
      final editor = make({
        'type': 'doc',
        'content': [
          {
            'type': 'bulletList',
            'content': [
              {
                'type': 'listItem',
                'content': [TestEditor.paragraph('one')],
              },
              {
                'type': 'listItem',
                'content': [
                  {'type': 'paragraph'},
                ],
              },
            ],
          },
        ],
      });
      final end = editor.state.doc.firstChild!.nodeSize - 3;
      editor.chain().setTextSelection(end).run();
      TestEditor.typeWithRules(editor, '[ ] two');
      final types = TestEditor.types(editor);
      expect(types, ['bulletList', 'taskList', 'paragraph'].sublist(0, editor.state.doc.childCount));
      expect(editor.state.doc.child(0).textContent, 'one');
      expect(editor.state.doc.child(1).textContent, 'two');
    });
  });

  group('slash suggestion', () {
    test('opens on slash at the start of a block and exposes the query', () {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '/hea');
      final controller = SlashMenu.controller(editor)!;
      expect(controller.active, isTrue);
      expect(controller.query, 'hea');
      expect(controller.state.range, (from: 1, to: 5));
      final decoration = editor.decorations.decorations.where((decoration) => decoration.hasClass('votion-slash-query'));
      expect(decoration, hasLength(1));
    });

    test('marks the empty query for the placeholder', () {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '/');
      final decoration = editor.decorations.decorations.firstWhere((decoration) => decoration.hasClass('votion-slash-query'));
      expect(decoration.hasClass('is-empty'), isTrue);
      expect(decoration.attributes['data-decoration-content'], en[LabelKey.slashPlaceholder]);
    });

    test('requires a space before the slash and closes on escape keeping the text', () {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, 'a/b');
      expect(SlashMenu.controller(editor)!.active, isFalse);
      TestEditor.typeWithRules(editor, ' /quo');
      expect(SlashMenu.controller(editor)!.active, isTrue);
      expect(TestEditor.keyDown(editor, 'Escape'), isTrue);
      expect(SlashMenu.controller(editor)!.active, isFalse);
      expect(TestEditor.textOf(editor).first, 'a/b /quo');
    });

    test('keeps the menu open for a query with a space that has results', () {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '/heading 1');
      expect(SlashMenu.controller(editor)!.active, isTrue);
      expect(SlashMenu.controller(editor)!.query, 'heading 1');
    });

    test('closes the menu on a space after a query without results', () {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '/xyzq');
      expect(SlashMenu.controller(editor)!.active, isTrue);
      TestEditor.typeWithRules(editor, ' ab');
      expect(SlashMenu.controller(editor)!.active, isFalse);
    });

    test('closes the menu when a space follows the slash', () {
      final editor = make(TestEditor.paragraphs(['and']));
      editor.chain().setTextSelection(4).run();
      TestEditor.typeWithRules(editor, ' / or');
      expect(SlashMenu.controller(editor)!.active, isFalse);
      expect(TestEditor.textOf(editor).first, 'and / or');
    });

    test('does not open inside code blocks or the title', () {
      final code = make({
        'type': 'doc',
        'content': [
          {'type': 'codeBlock'},
        ],
      });
      code.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(code, '/x');
      expect(SlashMenu.controller(code)!.active, isFalse);
      final titled = TestEditor.create(
        withTitle: true,
        content: {
          'type': 'doc',
          'content': [
            {'type': 'heading', 'attrs': {'level': 1}},
          ],
        },
      );
      titled.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(titled, '/x');
      expect(SlashMenu.controller(titled)!.active, isFalse);
    });

    test('runs the selected command over the query range', () async {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '/head');
      final controller = SlashMenu.controller(editor)!;
      final items = await controller.fetch();
      controller.select(items!.firstWhere((item) => item.id == 'heading2'));
      expect(editor.state.doc.firstChild?.type.name, 'heading');
      expect(editor.state.doc.firstChild?.attrs['level'], 2);
      expect(editor.getText(), isNot(contains('/head')));
    });
  });

  group('slash command in a block with text', () {
    List<String> outline(EditorCore editor) {
      final result = <String>[];
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isTextblock) result.add('${parent!.type.name}>${node.type.name}:${node.textContent}');
        return true;
      });
      return result;
    }

    for (final (id, added, caret) in [
      ('heading1', 'doc>heading:', 'heading'),
      ('bulletList', 'listItem>paragraph:', 'paragraph'),
      ('code', 'doc>codeBlock:', 'codeBlock'),
      ('text', 'doc>paragraph:', 'paragraph'),
    ]) {
      test('keeps the text and adds an empty $id block below it', () {
        final editor = make(TestEditor.paragraphs(['abc', 'next']));
        TestEditor.placeCursor(editor, 'abc');
        editor.dispatch(editor.state.transaction.insertText(' /x'));
        final to = editor.state.selection.from;
        byId(id).command(editor, (from: to - 2, to: to));
        expect(outline(editor), ['doc>paragraph:abc ', added, 'doc>paragraph:next']);
        expect(editor.state.selection.resolvedFrom.parent.type.name, caret);
        expect(editor.state.selection.resolvedFrom.parent.textContent, '');
      });
    }
  });

  group('notion shortcuts', () {
    for (final (typed, texts, caret) in [
      ('## ', ['prev', ''], 'prev@4'),
      ('- ', ['prev', '', ''], '@0'),
      ('[] ', ['prev', '', ''], '@0'),
      ('" ', ['prev', '', ''], '@0'),
    ]) {
      test('keeps the conversion of "$typed" and applies a plain backspace after it', () {
        final editor = make(TestEditor.paragraphs(['prev', '']));
        editor.chain().setTextSelection(7).run();
        TestEditor.typeWithRules(editor, typed);
        expect(TestEditor.keyDown(editor, 'Backspace'), isTrue);
        final doc = editor.state.doc;
        expect([for (var index = 0; index < doc.childCount; index++) '${doc.child(index).type.name == 'paragraph' ? '' : doc.child(index).type.name}${doc.child(index).textContent}'], texts);
        expect('${editor.state.selection.resolvedFrom.parent.textContent}@${editor.state.selection.resolvedFrom.parentOffset}', caret);
      });
    }

    test('leaves a replaced arrow to the plain backspace instead of restoring the typed text', () {
      final editor = make(TestEditor.paragraphs(['prev', '']));
      editor.chain().setTextSelection(7).run();
      TestEditor.typeWithRules(editor, 'a->');
      TestEditor.keyDown(editor, 'Backspace');
      expect(editor.state.doc.child(1).textContent, isNot('a->'));
    });

    String shape(Node node) => node.isText ? node.text! : node.childCount == 0 ? node.type.name : '${node.type.name}(${[for (var index = 0; index < node.childCount; index++) shape(node.child(index))].join(',')})';
    Map<String, Object?> line(String value) => {
          'type': 'paragraph',
          'content': [
            {'type': 'text', 'text': value},
          ],
        };
    Map<String, Object?> toggle(String summary, [List<Map<String, Object?>> children = const []]) => {
          'type': 'details',
          'content': [
            {
              'type': 'detailsSummary',
              'content': [
                {'type': 'text', 'text': summary},
              ],
            },
            {
              'type': 'detailsContent',
              'content': children.isEmpty
                  ? [
                      {'type': 'paragraph'},
                    ]
                  : children,
            },
          ],
        };

    for (final (name, node, key, expected) in [
      ('a bullet into a heading', {'type': 'bulletList', 'content': [{'type': 'listItem', 'content': [line('x')]}]}, '1', 'heading(x)'),
      ('a quote into a heading', {'type': 'blockquote', 'content': [line('x')]}, '1', 'heading(x)'),
      ('a to-do into a bullet', {'type': 'taskList', 'content': [{'type': 'taskItem', 'attrs': {'checked': false}, 'content': [line('x')]}]}, '5', 'bulletList(listItem(paragraph(x)))'),
      ('a toggle into a heading and lifts its children', toggle('x', [line('kid')]), '1', 'heading(x),paragraph(kid)'),
      ('a toggle into a bullet and keeps its children nested', toggle('x', [line('kid')]), '5', 'bulletList(listItem(paragraph(x),paragraph(kid)))'),
      ('an empty toggle into a to-do', toggle('x'), '4', 'taskList(taskItem(paragraph(x)))'),
      ('a line of a callout into a heading inside the callout', {'type': 'callout', 'content': [line('x')]}, '1', 'callout(heading(x))'),
      ('a line of a callout into a bullet inside the callout', {'type': 'callout', 'content': [line('x')]}, '5', 'callout(bulletList(listItem(paragraph(x))))'),
    ]) {
      test('Mod-Alt turns $name', () {
        final editor = make({
          'type': 'doc',
          'content': [line('pre'), node],
        });
        TestEditor.placeCursor(editor, 'x', 1);
        expect(TestEditor.keyDown(editor, key, ctrl: true, alt: true), isTrue);
        final doc = editor.state.doc;
        expect([for (var index = 1; index < doc.childCount - 1; index++) shape(doc.child(index))].join(','), expected);
        expect(editor.state.selection.resolvedFrom.parent.textContent, 'x');
        expect(editor.state.selection.resolvedFrom.parentOffset, 1);
      });
    }

    for (final (key, expected) in [
      ('1', 'heading("one"), heading("two")'),
      ('4', 'taskList(taskItem(paragraph("one")), taskItem(paragraph("two")))'),
      ('7', 'details(detailsSummary("one"), detailsContent(paragraph)), details(detailsSummary("two"), detailsContent(paragraph))'),
      ('8', 'codeBlock("one"), codeBlock("two")'),
    ]) {
      test('Mod-Alt-$key turns every selected block on its own and keeps them selected', () {
        final editor = TestEditor.create(content: TestEditor.paragraphs(['one', 'two', 'three']));
        TestEditor.placeCursor(editor, 'one', 1);
        TestEditor.keyDown(editor, 'Escape');
        TestEditor.keyDown(editor, 'ArrowDown', shift: true);
        expect(TestEditor.keyDown(editor, key, ctrl: true, alt: true), isTrue);
        expect(editor.state.doc.toString(), 'doc($expected, paragraph("three"))');
        expect(BlockSelection.spansBlocks(editor.state), isTrue);
        expect(BlockSelection.selectedBlocks(editor.state), hasLength(2));
      });
    }

    test('keeps a single block selected after Mod-Alt turns it', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['one', 'two']));
      TestEditor.placeCursor(editor, 'one', 1);
      TestEditor.keyDown(editor, 'Escape');
      expect(TestEditor.keyDown(editor, '1', ctrl: true, alt: true), isTrue);
      expect(editor.state.doc.firstChild!.type.name, 'heading');
      expect(editor.state.selection, isA<NodeSelection>());
      expect(BlockSelection.spansBlocks(editor.state), isTrue);
    });

    for (final (shortcut, type) in [('4', 'taskList'), ('5', 'bulletList'), ('6', 'orderedList'), ('7', 'details'), ('8', 'codeBlock')]) {
      test('Mod-Alt-$shortcut turns the block into $type and keeps its text', () {
        final editor = make(TestEditor.paragraphs(['text']));
        TestEditor.placeCursor(editor, 'text');
        expect(TestEditor.keyDown(editor, shortcut, ctrl: true, alt: true), isTrue);
        expect(editor.state.doc.firstChild!.type.name, type);
        expect(editor.state.doc.firstChild!.textContent, 'text');
        expect(TestEditor.keyDown(editor, shortcut, ctrl: true, alt: true), isTrue);
        expect(editor.state.doc.firstChild!.type.name, type);
      });
    }

    for (final (list, item, typed, type, text, start) in [
      ('bulletList', 'listItem', '# h', 'heading', 'h', null),
      ('bulletList', 'listItem', '1. n', 'orderedList', 'n', 1),
      ('bulletList', 'listItem', '3) n', 'orderedList', 'n', 3),
      ('taskList', 'taskItem', '- b', 'bulletList', 'b', null),
      ('orderedList', 'listItem', '* b', 'bulletList', 'b', null),
      ('bulletList', 'listItem', '> q', 'details', 'q', null),
      ('bulletList', 'listItem', '" q', 'blockquote', 'q', null),
      ('bulletList', 'listItem', '```', 'codeBlock', '', null),
      ('bulletList', 'listItem', '- b', 'bulletList', '- b', null),
    ]) {
      test('typing "$typed" in an empty $list item gives $type', () {
        final editor = make({
          'type': 'doc',
          'content': [
            {
              'type': list,
              'content': [
                {
                  'type': item,
                  if (item == 'taskItem') 'attrs': {'checked': false},
                  'content': [
                    {'type': 'paragraph'},
                  ],
                },
              ],
            },
          ],
        });
        editor.chain().setTextSelection(3).run();
        TestEditor.typeWithRules(editor, typed);
        expect(editor.state.doc.firstChild!.type.name, type);
        expect(editor.state.doc.firstChild!.textContent, text);
        if (start != null) expect(editor.state.doc.firstChild!.attrs['start'], start);
      });
    }

    test('starts a numbered list from a number with a parenthesis', () {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, '3) item');
      final list = editor.state.doc.firstChild!;
      expect(list.type.name, 'orderedList');
      expect(list.attrs['start'], 3);
      expect(list.textContent, 'item');
    });

    test('strikes text wrapped in single tildes', () {
      final editor = make(TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, 'a ~gone~ b');
      var struck = '';
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isText && node.marks.any((mark) => mark.type.name == 'strike')) struck += node.text!;
        return true;
      });
      expect(struck, 'gone');
      expect(TestEditor.textOf(editor), ['a gone b']);
    });
  });

  group('expand and collapse all toggles', () {
    test('opens every toggle when one is closed and closes all when every one is open', () {
      Map<String, Object?> toggle(String summary, [Map<String, Object?>? child]) => {
            'type': 'details',
            'content': [
              {'type': 'detailsSummary', 'content': [{'type': 'text', 'text': summary}]},
              {'type': 'detailsContent', 'content': [child ?? {'type': 'paragraph'}]},
            ],
          };
      final editor = make({
        'type': 'doc',
        'content': [toggle('a', toggle('inner')), toggle('b'), {'type': 'paragraph'}],
      });
      final open = <int>{};
      editor.toggleVisibility = open.contains;
      editor.toggleDetails = (position) => open.contains(position) ? open.remove(position) : open.add(position);
      final positions = <int>[];
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.type.name == 'details') positions.add(position);
        return true;
      });
      open.add(positions.first);
      expect(TestEditor.keyDown(editor, 't', ctrl: true, alt: true), isTrue);
      expect(open, positions.toSet());
      expect(TestEditor.keyDown(editor, 't', ctrl: true, alt: true), isTrue);
      expect(open, isEmpty);
    });
  });
}
