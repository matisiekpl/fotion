import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

import '../support.dart';

void main() {
  group('custom mention list', () {
    const items = [
      MentionItem(id: 'xanax', label: 'Xanax', detail: 'tabletki', group: 'Leki'),
      MentionItem(id: 'alprazolam', label: 'Alprazolam', group: 'Substancje czynne'),
    ];

    Finder inList(String text) => find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text(text));

    testWidgets('renders the loading text, groups, custom items and the empty text', (tester) async {
      final pending = Completer<List<MentionItem>>();
      final selected = <MentionItem>[];
      final options = MentionOptions(
        name: 'catalog',
        char: '@',
        allowSpaces: true,
        items: (query, token) => query.isEmpty ? pending.future : items.where((item) => item.label.toLowerCase().startsWith(query.toLowerCase())).toList(),
        loadingText: 'Loading catalog',
        emptyText: (query) => 'Nothing for "$query"',
        itemBuilder: (context, item, selected) => Text('${selected ? '> ' : ''}${item.label} (${item.detail ?? '-'})'),
        onSelect: selected.add,
      );
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(value: FotionTester.paragraphs(['note']), extensions: [Mentions.create(options)], services: FotionTester.services, today: FotionTester.today),
      );
      await harness.tapText('note', offset: 4);
      await harness.typeText(' @');
      await tester.pump();
      expect(inList('Loading catalog'), findsOneWidget);
      pending.complete(items);
      await tester.pumpAndSettle();
      expect(inList('Leki'), findsOneWidget);
      expect(inList('Substancje czynne'), findsOneWidget);
      expect(inList('> Xanax (tabletki)'), findsOneWidget);
      expect(inList('Alprazolam (-)'), findsOneWidget);
      await harness.typeText('zz');
      await tester.pumpAndSettle();
      expect(inList('Nothing for "zz"'), findsOneWidget);
      await harness.deleteBackward();
      await harness.deleteBackward();
      await harness.typeText('alp');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(FotionKeys.mentionItem('alprazolam')));
      await tester.pumpAndSettle();
      expect(selected.map((item) => item.id), ['alprazolam']);
      expect(find.byKey(FotionKeys.mentionList), findsNothing);
      expect(harness.texts.first, contains('Alprazolam'));
    });

    testWidgets('keeps the default rendering without custom options', (tester) async {
      final options = MentionOptions(name: 'catalog', char: '@', items: (query, token) => items);
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(value: FotionTester.paragraphs(['note']), extensions: [Mentions.create(options)], services: FotionTester.services, today: FotionTester.today),
      );
      await harness.tapText('note', offset: 4);
      await harness.typeText(' @');
      await tester.pumpAndSettle();
      expect(inList('— tabletki'), findsOneWidget);
      expect(find.byKey(FotionKeys.mentionItem('xanax')), findsOneWidget);
    });
  });
}
