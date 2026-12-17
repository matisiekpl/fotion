import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/editor_view.dart';

import '../support.dart';

const String paragraphPlaceholder = 'Press / to insert blocks';

Finder richText(String text) => find.text(text, findRichText: true);

Finder richTextContaining(String text) => find.byWidgetPredicate((widget) => widget is RichText && widget.text.toPlainText().contains(text));

class Events {
  final List<Map<String, Object?>> changes = [];
  final List<Object> errors = [];
  final List<FotionHistoryState> history = [];
  final List<String> titles = [];
  final List<String> markdown = [];
  final List<TransactionEvent> transactions = [];
  final List<SelectionEvent> selections = [];
  int ready = 0;

  FotionEditor editor({
    Map<String, Object?>? value,
    bool withTitle = false,
    FotionLocale locale = FotionLocale.en,
    FotionThemeMode theme = FotionThemeMode.auto,
    bool listenMarkdown = false,
    List<FotionBlock> blocks = const [],
    bool editable = true,
    Object? placeholder,
    Widget Function(BuildContext context, FotionNodePopover popover)? nodePopoverBuilder,
    CollaborationOptions? collaboration,
  }) {
    return FotionEditor(
      value: value,
      withTitle: withTitle,
      locale: locale,
      theme: theme,
      blocks: blocks,
      editable: editable,
      placeholder: placeholder,
      collaboration: collaboration,
      services: FotionTester.services,
      today: FotionTester.today,
      nodePopoverBuilder: nodePopoverBuilder,
      onChanged: changes.add,
      onError: errors.add,
      onHistoryChanged: history.add,
      onTitleChanged: titles.add,
      onMarkdownChanged: listenMarkdown ? markdown.add : null,
      onTransaction: transactions.add,
      onSelection: selections.add,
      onReady: (controller) => ready++,
    );
  }
}

Map<String, Object?> titled(String title, [List<String> paragraphs = const []]) => {
      'type': 'doc',
      'content': [
        {
          'type': 'heading',
          'attrs': {'level': 1},
          'content': [
            if (title.isNotEmpty) {'type': 'text', 'text': title},
          ],
        },
        ...(FotionTester.paragraphs(paragraphs)['content'] as List),
      ],
    };

void main() {
  group('FotionEditor', () {
    testWidgets('mounts, reports ready and does not emit on mount', (tester) async {
      final events = Events();
      await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['hello'])));
      expect(find.byKey(FotionKeys.content), findsOneWidget);
      expect(events.ready, 1);
      expect(events.changes, isEmpty);
      expect(richText('hello'), findsOneWidget);
    });

    testWidgets('does not reload content when the parent echoes the emitted value', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['hello'])));
      await harness.tapText('hello', offset: 5);
      await harness.typeText('!');
      expect(events.changes.length, 1);
      final selection = harness.editor.state.selection;
      await harness.update(events.editor(value: events.changes.last));
      expect(harness.editor.state.selection.eq(selection), isTrue);
      expect(harness.editor.canUndo, isTrue);
      await harness.update(events.editor(value: FotionTester.fixtureCopy(events.changes.last)));
      expect(harness.editor.state.selection.eq(selection), isTrue);
      expect(harness.editor.canUndo, isTrue);
      expect(events.changes.length, 1);
    });

    testWidgets('replaces content on external changes without emitting or touching history', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['hello'])));
      await harness.update(events.editor(value: FotionTester.paragraphs(['replaced'])));
      expect(richText('replaced'), findsOneWidget);
      expect(events.changes, isEmpty);
      expect(harness.editor.canUndo, isFalse);
    });

    testWidgets('preserves unknown nodes through onChanged', (tester) async {
      final events = Events();
      final future = {
        'type': 'future',
        'attrs': {'x': 1},
      };
      final harness = await pumpEditor(tester, widget: events.editor(value: {
        'type': 'doc',
        'content': [
          FotionTester.paragraphs(['hello'])['content'] is List ? (FotionTester.paragraphs(['hello'])['content'] as List).first : null,
          future,
        ],
      }));
      await harness.tapText('hello', offset: 5);
      await harness.typeText('!');
      expect((events.changes.last['content'] as List)[1], future);
    });

    testWidgets('reports invalid content and keeps it', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: {
        'type': 'doc',
        'content': [
          {
            'type': 'bulletList',
            'content': [
              {
                'type': 'paragraph',
                'content': [
                  {'type': 'text', 'text': 'loose'},
                ],
              },
            ],
          },
        ],
      }));
      expect(events.errors, isNotEmpty);
      expect(harness.editor.state.doc.textContent, contains('loose'));
    });

    testWidgets('exposes content helpers and history state', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['start'])));
      harness.controller.setContent('# Title\n\nText', format: ContentFormat.markdown);
      await tester.pump();
      expect(harness.types.first, 'heading');
      expect(harness.controller.getMarkdown(), contains('# Title'));
      expect(events.changes.length, 1);
      await harness.tapText('Text', offset: 4);
      await harness.typeText('!');
      expect(harness.controller.canUndo.value, isTrue);
      expect(events.history.last, const FotionHistoryState(true, false));
      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.canRedo.value, isTrue);
      harness.controller.clear();
      await tester.pump();
      expect(harness.editor.isEmpty, isTrue);
      expect(harness.controller.isEmpty.value, isTrue);
    });

    testWidgets('emits markdown only when listened to', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['a']), listenMarkdown: true));
      events.markdown.clear();
      await harness.tapText('a', offset: 1);
      await harness.typeText('b');
      expect(events.markdown.last, 'ab');
    });

    testWidgets('emits the title in title mode, also on creation', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: titled('Visit', ['']), withTitle: true));
      expect(events.titles, ['Visit']);
      await harness.tapText('Visit', offset: 5);
      await harness.typeText(' 1');
      expect(events.titles.last, 'Visit 1');
    });

    testWidgets('applies the theme class and the locale', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['']), theme: FotionThemeMode.dark, locale: FotionLocale.pl));
      expect(harness.state.rootClasses, contains('votion--dark'));
      expect(richTextContaining('Naciśnij'), findsOneWidget);
    });

    testWidgets('rebuilds when the locale changes and keeps the content', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['keep'])));
      final before = harness.editor;
      await harness.tapText('keep', offset: 4);
      await harness.typeText('!');
      await harness.update(events.editor(value: events.changes.last, locale: FotionLocale.pl));
      expect(identical(harness.editor, before), isFalse);
      expect(harness.texts, ['keep!']);
      expect(harness.editor.canUndo, isFalse);
      expect(before.destroyed, isTrue);
    });

    testWidgets('emits transaction origins and selection updates', (tester) async {
      final events = Events();
      final harness = await pumpEditor(tester, widget: events.editor(value: FotionTester.paragraphs(['hello'])));
      await harness.tapText('hello', offset: 2);
      expect(events.selections, isNotEmpty);
      expect(events.selections.last.from, harness.positionOf('hello', 2));
      expect(events.transactions.last.origin, ChangeOrigin.local);
    });
  });

  group('placeholders', () {
    testWidgets('shows the paragraph placeholder of an empty document without focus', (tester) async {
      await pumpEditor(tester, value: FotionTester.paragraphs(['']));
      expect(richText(paragraphPlaceholder), findsOneWidget);
    });

    testWidgets('shows one placeholder without focus when the document has only empty paragraphs', (tester) async {
      await pumpEditor(tester, value: FotionTester.paragraphs(['', '']));
      expect(richText(paragraphPlaceholder), findsOneWidget);
    });

    testWidgets('hides placeholders of unfocused paragraphs when the document is not empty', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['', 'a']));
      expect(richText(paragraphPlaceholder), findsNothing);
      await harness.focus();
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1)));
      await tester.pump();
      expect(richText(paragraphPlaceholder), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('hides the paragraph placeholder of the caret line on a phone', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['', 'a']));
      await harness.focus();
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.TextSelection.create(harness.editor.state.doc, 1)));
      await tester.pump();
      expect(richText(paragraphPlaceholder), findsNothing);
    }, variant: TargetPlatformVariant(const {TargetPlatform.iOS, TargetPlatform.android}));

    testWidgets('shows the paragraph placeholder of an empty document without focus on a phone', (tester) async {
      await pumpEditor(tester, value: FotionTester.paragraphs(['']));
      expect(richText(paragraphPlaceholder), findsOneWidget);
    }, variant: TargetPlatformVariant(const {TargetPlatform.iOS, TargetPlatform.android}));

    testWidgets('always shows the empty title', (tester) async {
      await pumpEditor(tester, widget: FotionEditor(value: titled('', ['text']), withTitle: true, services: FotionTester.services));
      expect(richText('Untitled'), findsOneWidget);
    });

    testWidgets('uses a string option for paragraphs', (tester) async {
      await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['']), placeholder: 'Empty', services: FotionTester.services));
      expect(richText('Empty'), findsOneWidget);
    });

    testWidgets('always shows the placeholder of an inline field', (tester) async {
      final editor = const InlineConfig(placeholder: 'Empty').createEditor();
      addTearDown(editor.destroy);
      await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: EditorView(editor: editor, services: FotionTester.services)));
      expect(richText('Empty'), findsOneWidget);
    });

    testWidgets('hides placeholders when read-only', (tester) async {
      await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['']), editable: false, services: FotionTester.services));
      expect(richText(paragraphPlaceholder), findsNothing);
    });
  });

  group('custom blocks', () {
    final chip = FotionBlock(
      name: 'chip',
      kind: BlockKind.inline,
      attrs: const {'label': BlockAttribute(''), 'status': BlockAttribute('new')},
      widgetBuilder: (context, block) => PointerTap(
        onTap: block.popover.toggle,
        child: Text('@${block.attrs['label']}', key: const ValueKey('chip')),
      ),
    );

    Map<String, Object?> withChip(String type) => {
          'type': 'doc',
          'content': [
            {
              'type': 'paragraph',
              'content': [
                {'type': 'text', 'text': 'Owner '},
                {
                  'type': type,
                  'attrs': {'label': 'Ada', 'status': 'new'},
                },
                {'type': 'text', 'text': ' end'},
              ],
            },
          ],
        };

    testWidgets('opens the node popover through the block scope and passes actions', (tester) async {
      final events = Events();
      final harness = await pumpEditor(
        tester,
        widget: events.editor(
          value: withChip('chip'),
          blocks: [chip],
          nodePopoverBuilder: (context, popover) => Column(mainAxisSize: MainAxisSize.min, children: [
            Text('chip:${popover.attrs['label']}:${popover.attrs['status']}'),
            PointerTap(onTap: () => popover.update({'status': 'done'}), child: const Text('done')),
            PointerTap(onTap: popover.remove, child: const Text('remove')),
          ]),
        ),
      );
      expect(find.byKey(FotionKeys.nodePopover), findsNothing);
      await tester.tap(find.byKey(const ValueKey('chip')));
      await tester.pump();
      await tester.pump();
      expect(find.text('chip:Ada:new'), findsOneWidget);
      await tester.tap(find.text('done'));
      await tester.pump();
      await tester.pump();
      expect(find.text('chip:Ada:done'), findsOneWidget);
      await tester.tap(find.text('remove'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('chip')), findsNothing);
      expect(find.byKey(FotionKeys.nodePopover), findsNothing);
      expect(harness.controller.nodes.findNodes('chip'), isEmpty);
    });

    testWidgets('atoms stop every pointer event by default', (tester) async {
      final plain = FotionBlock(name: 'badge', kind: BlockKind.inline, attrs: const {'label': BlockAttribute('')}, widgetBuilder: (context, block) => Text('@${block.attrs['label']}', key: const ValueKey('badge')));
      final harness = await pumpEditor(tester, widget: FotionEditor(value: withChip('badge'), blocks: [plain], services: FotionTester.services));
      await harness.tapText('end', offset: 2);
      await tester.pump(const Duration(milliseconds: 500));
      final before = harness.editor.state.selection;
      await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('badge'))), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(harness.editor.state.selection.eq(before), isTrue);
    });

    testWidgets('a custom stopEvent predicate lets the editor handle other events', (tester) async {
      final clickable = FotionBlock(
        name: 'badge',
        kind: BlockKind.inline,
        attrs: const {'label': BlockAttribute('')},
        stopEvent: (event) => event.type == 'click',
        widgetBuilder: (context, block) => Text('@${block.attrs['label']}', key: const ValueKey('badge')),
      );
      final harness = await pumpEditor(tester, widget: FotionEditor(value: withChip('badge'), blocks: [clickable], services: FotionTester.services));
      await harness.tapText('end', offset: 2);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('badge'))), kind: PointerDeviceKind.mouse);
      await tester.pump();
      final selection = harness.editor.state.selection;
      expect(selection, isA<pm.NodeSelection>());
      expect((selection as pm.NodeSelection).node.type.name, 'badge');
    });

    testWidgets('inline content blocks place the editable text with FotionBlockContent', (tester) async {
      final speaker = FotionBlock(
        name: 'speakerLine',
        content: BlockContent.inline,
        attrs: const {'role': BlockAttribute('host')},
        widgetBuilder: (context, block) => Row(children: [
          PointerTap(onTap: () => block.update({'role': 'guest'}), child: Text('role:${block.attrs['role']}')),
          const Expanded(child: FotionBlockContent()),
        ]),
      );
      final harness = await pumpEditor(tester, widget: FotionEditor(
        value: {
          'type': 'doc',
          'content': [
            {
              'type': 'speakerLine',
              'attrs': {'role': 'host'},
              'content': [
                {'type': 'text', 'text': 'Can we move'},
              ],
            },
          ],
        },
        blocks: [speaker],
        services: FotionTester.services,
      ));
      expect(richText('Can we move'), findsOneWidget);
      await tester.tap(find.text('role:host'));
      await tester.pump();
      expect(find.text('role:guest'), findsOneWidget);
      await harness.tapText('Can we move', offset: 11);
      await harness.typeText('?');
      expect(harness.editor.state.doc.textContent, 'Can we move?');
      expect(find.byType(FotionBlockScope), findsWidgets);
    });
  });

  group('collaboration', () {
    testWidgets('uses the shared document and ignores the value', (tester) async {
      final first = LocalSync.createLocalPeer(startTimer: false);
      final second = LocalSync.createLocalPeer(startTimer: false);
      final disconnect = LocalSync.connectLocalPeers([first, second]);
      addTearDown(disconnect);
      final shared = EditorConfig(collaboration: CollaborationOptions(document: first.document, awareness: first.awareness, field: 'test', user: const CollaborationUser(name: 'Anna', color: '#2383e2', kind: 'WEB'))).createEditor();
      addTearDown(shared.destroy);
      final events = Events();
      final harness = await pumpEditor(
        tester,
        widget: events.editor(
          value: FotionTester.paragraphs(['ignored']),
          collaboration: CollaborationOptions(document: second.document, awareness: second.awareness, field: 'test', user: const CollaborationUser(name: 'Anna', color: '#d9730d', kind: 'PHONE')),
        ),
      );
      expect(richText('ignored'), findsNothing);
      shared.dispatch(shared.state.transaction.insertText('shared', 1));
      await tester.pump();
      expect(richText('shared'), findsOneWidget);
      expect(events.changes, isNotEmpty);
      expect(events.transactions.last.origin, ChangeOrigin.remote);
      expect(harness.editor.collaborating, isTrue);
    });
  });
}
