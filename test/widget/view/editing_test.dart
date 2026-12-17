import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/extensions/block_selection.dart';
import 'package:fotion/src/state/state.dart' as pm;

import '../support.dart';

Map<String, Object?> titled(String title, List<String> paragraphs) => {
      'type': 'doc',
      'content': [
        {
          'type': 'heading',
          'attrs': {'level': 1},
          'content': [
            {'type': 'text', 'text': title},
          ],
        },
        ...(FotionTester.paragraphs(paragraphs)['content'] as List),
      ],
    };

void main() {
  group('typing', () {
    testWidgets('tap places the caret and typing inserts text', (tester) async {
      final changes = <Map<String, Object?>>[];
      final harness = await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['hello', 'world']), onChanged: changes.add, services: FotionTester.services));
      await harness.tapText('hello', offset: 5);
      expect(harness.editor.state.selection.head, harness.positionOf('hello'));
      await harness.typeText('!');
      expect(harness.texts, ['hello!', 'world']);
      expect(changes, isNotEmpty);
      final first = (changes.last['content'] as List).first as Map;
      expect(((first['content'] as List).first as Map)['text'], 'hello!');
      expect((first['attrs'] as Map)['id'], isA<String>());
    });

    testWidgets('enter splits the block and gives it a new id', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['onetwo']));
      await harness.tapText('onetwo', offset: 3);
      await harness.pressKey(LogicalKeyboardKey.enter);
      expect(harness.texts, ['one', 'two']);
      final ids = <Object?>[];
      harness.editor.state.doc.forEach((node, offset, index) => ids.add(node.attrs['id']));
      expect(ids.toSet().length, 2);
      expect(ids.every((id) => id is String), isTrue);
    });

    testWidgets('backspace at the start merges and undo restores', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['one', 'two']));
      await harness.tapText('two', offset: 0);
      await harness.pressKey(LogicalKeyboardKey.backspace);
      expect(harness.texts, ['onetwo']);
      await harness.modKey(LogicalKeyboardKey.keyZ);
      expect(harness.texts, ['one', 'two']);
    });

    testWidgets('a newline delta from the soft keyboard splits the block', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['ab']));
      await harness.tapText('ab', offset: 1);
      await harness.typeText('\n');
      expect(harness.texts, ['a', 'b']);
    });
  });

  group('markdown shortcuts through the IME', () {
    final cases = <String, void Function(EditorHarness harness)>{
      '## ': (harness) {
        final node = harness.editor.state.doc.firstChild!;
        expect(node.type.name, 'heading');
        expect(node.attrs['level'], 2);
      },
      '- ': (harness) => expect(harness.types.first, 'bulletList'),
      '[] ': (harness) => expect(harness.types.first, 'taskList'),
      '- [x] ': (harness) {
        expect(harness.types.first, 'taskList');
        expect(harness.editor.state.doc.firstChild!.firstChild!.attrs['checked'], true);
      },
      '> ': (harness) => expect(harness.types.first, 'details'),
      '" ': (harness) => expect(harness.types.first, 'blockquote'),
    };
    for (final entry in cases.entries) {
      testWidgets('typing "${entry.key}" converts the block', (tester) async {
        final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['']));
        await harness.focus();
        await harness.typeText(entry.key);
        await harness.typeText('item');
        entry.value(harness);
        expect(harness.editor.state.doc.textContent, 'item');
      });
    }
  });

  group('modified backspace', () {
    testWidgets('deletes a word with option backspace and the line start with command backspace', (tester) async {
      await withPlatform(TargetPlatform.macOS, () async {
        final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['one', 'alpha beta gamma']));
        await harness.tapText('alpha beta gamma', offset: 16);
        await harness.pressKey(LogicalKeyboardKey.backspace, alt: true);
        expect(harness.texts, ['one', 'alpha beta ']);
        await harness.pressKey(LogicalKeyboardKey.backspace, meta: true);
        expect(harness.texts, ['one', '']);
        await tester.pumpWidget(const SizedBox());
      });
    });

    testWidgets('merges into the block before with command backspace at the start', (tester) async {
      await withPlatform(TargetPlatform.macOS, () async {
        final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['one', 'two']));
        await harness.tapText('two', offset: 0);
        await harness.pressKey(LogicalKeyboardKey.backspace, meta: true);
        expect(harness.texts, ['onetwo']);
        await tester.pumpWidget(const SizedBox());
      });
    });
  });

  group('arrow navigation', () {
    testWidgets('moves across blocks horizontally and vertically', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['first', 'second']));
      await harness.tapText('first', offset: 5);
      await harness.pressKey(LogicalKeyboardKey.arrowRight);
      expect(harness.editor.state.selection.head, harness.positionOf('second', 0));
      await harness.pressKey(LogicalKeyboardKey.arrowLeft);
      expect(harness.editor.state.selection.head, harness.positionOf('first'));
      await harness.pressKey(LogicalKeyboardKey.arrowDown);
      expect(harness.editor.state.selection.resolvedHead.parent.textContent, 'second');
      await harness.pressKey(LogicalKeyboardKey.arrowUp);
      expect(harness.editor.state.selection.resolvedHead.parent.textContent, 'first');
    });

    testWidgets('shift extends the selection', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['abc']));
      await harness.tapText('abc', offset: 0);
      await harness.pressKey(LogicalKeyboardKey.arrowRight, shift: true);
      await harness.pressKey(LogicalKeyboardKey.arrowRight, shift: true);
      final selection = harness.editor.state.selection;
      expect([selection.from, selection.to], [1, 3]);
    });

    testWidgets('skips the header between the title and the content', (tester) async {
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: titled('Title', ['Body']),
          withTitle: true,
          services: FotionTester.services,
          headerBuilder: (context, controller) => const SizedBox(height: 40, child: Text('Header field')),
        ),
      );
      expect(find.text('Header field'), findsOneWidget);
      await harness.tapText('Title', offset: 5);
      await harness.pressKey(LogicalKeyboardKey.arrowDown);
      expect(harness.editor.state.selection.head, harness.positionOf('Body', 0));
      await harness.pressKey(LogicalKeyboardKey.arrowUp);
      expect(harness.editor.state.selection.head, harness.positionOf('Title'));
      await harness.typeText('!');
      expect(harness.texts.first, 'Title!');
    });

    for (final (forward, backward) in [(LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowUp), (LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowLeft)]) {
      testWidgets('${forward.keyLabel} and ${backward.keyLabel} skip the content of a closed toggle', (tester) async {
        final harness = await pumpEditor(tester, value: {
          'type': 'doc',
          'content': [
            {
              'type': 'details',
              'content': [
                {
                  'type': 'detailsSummary',
                  'content': [
                    {'type': 'text', 'text': 'Head'},
                  ],
                },
                {
                  'type': 'detailsContent',
                  'content': [
                    {
                      'type': 'paragraph',
                      'content': [
                        {'type': 'text', 'text': 'Kid'},
                      ],
                    },
                  ],
                },
              ],
            },
            {
              'type': 'paragraph',
              'content': [
                {'type': 'text', 'text': 'After'},
              ],
            },
          ],
        });
        await harness.tapText('Head', offset: 4);
        await harness.pressKey(forward);
        expect(harness.editor.state.selection.resolvedHead.parent.textContent, 'After');
        await harness.tapText('After', offset: 0);
        await harness.pressKey(backward);
        expect(harness.editor.state.selection.resolvedHead.parent.textContent, 'Head');
      });
    }
  });

  group('select all', () {
    testWidgets('selects only the title text inside the title', (tester) async {
      final harness = await pumpEditor(tester, widget: FotionEditor(value: titled('Weekly sync', ['a', 'b']), withTitle: true, services: FotionTester.services));
      await harness.tapText('Weekly', offset: 2);
      await harness.modKey(LogicalKeyboardKey.keyA);
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'Weekly sync');
      expect(harness.view.rootClasses, isNot(contains(BlockSelection.contentClass)));
      await harness.typeText('Retro');
      expect(harness.texts, ['Retro', 'a', 'b']);
    });

    testWidgets('selects the block text on the first press', (tester) async {
      final harness = await pumpEditor(tester, widget: FotionEditor(value: titled('Weekly sync', ['alpha', 'beta']), withTitle: true, services: FotionTester.services));
      await harness.tapText('alpha', offset: 2);
      await harness.modKey(LogicalKeyboardKey.keyA);
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'alpha');
      expect(harness.view.rootClasses, isNot(contains(BlockSelection.contentClass)));
      await harness.typeText('gamma');
      expect(harness.texts, ['Weekly sync', 'gamma', 'beta']);
    });

    testWidgets('selects every block with the first press in an empty block', (tester) async {
      final harness = await pumpEditor(tester, widget: FotionEditor(value: titled('Weekly sync', ['alpha', '']), withTitle: true, services: FotionTester.services));
      await harness.focus();
      harness.editor.chain().setTextSelection(harness.editor.state.doc.content.size - 1).run();
      await tester.pump();
      await harness.modKey(LogicalKeyboardKey.keyA);
      expect(harness.view.rootClasses, contains(BlockSelection.contentClass));
      expect(BlockSelection.selectedBlocks(harness.editor.state).map((block) => block.node.textContent).toList(), ['alpha', '']);
    });

    testWidgets('selects the content blocks but not the title', (tester) async {
      final harness = await pumpEditor(tester, widget: FotionEditor(value: titled('Weekly sync', ['a', 'b']), withTitle: true, services: FotionTester.services));
      await harness.tapText('a', offset: 1);
      await harness.modKey(LogicalKeyboardKey.keyA);
      await harness.modKey(LogicalKeyboardKey.keyA);
      expect(harness.view.rootClasses, contains(BlockSelection.contentClass));
      final selected = BlockSelection.selectedBlocks(harness.editor.state).map((block) => block.node.textContent).toList();
      expect(selected, ['a', 'b']);
      await harness.pressKey(LogicalKeyboardKey.backspace);
      expect(harness.texts.first, 'Weekly sync');
      expect(harness.editor.state.doc.textContent, 'Weekly sync');
    });
  });

  group('blocks', () {
    testWidgets('task checkbox toggles checked as one undo step', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.fixture());
      expect(harness.editor.canUndo, isFalse);
      await tester.tap(find.byKey(FotionKeys.checkbox('b-18')));
      await tester.pump();
      bool checked() => harness.controller.nodes.findNodeById('b-18')!.node.attrs['checked'] == true;
      expect(checked(), isFalse);
      harness.controller.undo();
      await tester.pump();
      expect(checked(), isTrue);
      expect(harness.editor.canUndo, isFalse);
    });

    testWidgets('toggle expands its content and keeps the json free of open state', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.fixture());
      expect(find.text('Toggle body', findRichText: true), findsNothing);
      await tester.tap(find.byKey(FotionKeys.toggle('b-22')));
      await tester.pumpAndSettle();
      expect(find.text('Toggle body', findRichText: true), findsOneWidget);
      expect(jsonEncode(harness.controller.getJson()), isNot(contains('"open"')));
      expect(harness.editor.isToggleOpen(harness.controller.nodes.findNodeById('b-22')!.position), isTrue);
    });

    testWidgets('opens a toggle created from a paragraph', (tester) async {
      final harness = await pumpEditor(tester, value: {
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'Body'},
            ],
          },
        ],
      });
      harness.editor.chain().setTextSelection(2).setDetails().run();
      await tester.pumpAndSettle();
      final details = harness.editor.state.doc.firstChild!;
      expect(details.type.name, 'details');
      expect(harness.editor.isToggleOpen(0), isTrue);
      expect(find.text('Body', findRichText: true), findsOneWidget);
    });
  });

  group('read only', () {
    testWidgets('disables editing and gestures', (tester) async {
      final changes = <Object>[];
      final harness = await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['hello']), editable: false, onChanged: changes.add, services: FotionTester.services));
      final before = harness.editor.state.selection;
      await harness.tapText('hello', offset: 3);
      expect(harness.editor.state.selection.eq(before), isTrue);
      expect(harness.state.rootClasses, contains('votion--readonly'));
      expect(harness.view.rootClasses, contains('votion--readonly'));
      expect(tester.testTextInput.hasAnyClients, isFalse);
      await harness.pressKey(LogicalKeyboardKey.enter);
      expect(harness.texts, ['hello']);
      expect(changes, isEmpty);
    });

    testWidgets('toggling editable applies without emitting', (tester) async {
      final changes = <Object>[];
      final harness = await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['hello']), onChanged: changes.add, services: FotionTester.services));
      await harness.update(FotionEditor(value: FotionTester.paragraphs(['hello']), editable: false, onChanged: changes.add, services: FotionTester.services));
      expect(harness.editor.editable, isFalse);
      expect(harness.state.readOnly, isTrue);
      expect(changes, isEmpty);
      expect(harness.editor.state.selection, isA<pm.Selection>());
    });
  });
}
