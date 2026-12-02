import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/blocks/definition.dart';
import 'package:fotion/src/commands/registry.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/extensions/slash.dart';
import 'package:fotion/src/extensions/ui.dart';
import 'package:fotion/src/i18n/labels.dart';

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

    for (final shortcut in ['> ', '" ']) {
      test('turns "$shortcut" into a quote', () {
        final editor = make(TestEditor.paragraphs(['']));
        editor.chain().setTextSelection(1).run();
        TestEditor.typeWithRules(editor, '${shortcut}quoted');
        expect(editor.state.doc.firstChild?.type.name, 'blockquote');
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
}
