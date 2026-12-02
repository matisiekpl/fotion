import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/menus/date.dart';

import '../support_demo.dart';

extension DemoDates on DemoHarness {
  List<Map<String, Object?>> get dates => [for (final found in controller.nodes.findNodes('date')) found.node.attrs];
}

void main() {
  group('date mentions', () {
    demoTest('inserts a relative date from the @ list', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('Due @tom');
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('Tomorrow')), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(find.text('@Tomorrow', findRichText: true), findsOneWidget);
      expect(demo.dates, [
        {'date': '2026-11-29', 'time': null},
      ]);
    });

    demoTest('parses typed dates', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('@2031-12-05');
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('Dec 5, 2031')), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      expect(find.text('@Dec 5, 2031', findRichText: true), findsOneWidget);
    });

    demoTest('edits the date, time and removal in the picker', (tester) async {
      final demo = await pumpDemo(tester);
      await demo.newLineAfter('Can we move');
      await demo.typeText('@today');
      await demo.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('Today')), findsOneWidget);
      await demo.pressKey(LogicalKeyboardKey.enter);
      await demo.settle();
      final position = demo.controller.nodes.findNodes('date').single.position;
      await demo.tapKey(FotionKeys.dateChip(position));
      await demo.settle();
      expect(find.byKey(FotionKeys.datePicker), findsOneWidget);
      expect(tester.widgetList<DateCell>(find.byType(DateCell)).singleWhere((cell) => cell.selected).value, '2026-11-28');
      await demo.tapKey(FotionKeys.dateNext);
      await demo.tapKey(FotionKeys.dateCell('2026-12-15'));
      await demo.settle();
      expect(demo.dates, [
        {'date': '2026-12-15', 'time': null},
      ]);
      await demo.tapKey(FotionKeys.dateTimeSwitch);
      await demo.settle();
      expect(find.textContaining(', 09:00', findRichText: true), findsWidgets);
      expect(demo.dates.single['time'], '09:00');
      await demo.tapKey(FotionKeys.dateClear);
      await demo.settle();
      expect(demo.dates, isEmpty);
      expect(find.byKey(FotionKeys.datePicker), findsNothing);
    });
  
    demoTest('limits a single-line field to dates', (tester) async {
      final (fields, harness) = await pumpFields(tester);
      final due = FieldHarness(tester, harness.widget, 'due');
      await due.tapField();
      await tester.pump();
      if (find.byKey(FotionKeys.datePicker).evaluate().isNotEmpty) await due.pressKey(LogicalKeyboardKey.escape);
      await due.typeText('tomorrow');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      final list = find.byKey(FotionKeys.mentionList);
      expect(find.descendant(of: list, matching: find.text('Tomorrow')), findsOneWidget);
      expect(find.descendant(of: list, matching: find.textContaining('Ada')), findsNothing);
      await due.pressKey(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.descendant(of: due.field, matching: find.text('@Tomorrow', findRichText: true)), findsOneWidget);
      await due.pressKey(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.descendant(of: due.field, matching: find.text('@Tomorrow', findRichText: true)), findsOneWidget);
      expect(fields.submitted, contains('Due'));
    });

    demoTest('opens the calendar from an empty date-only field', (tester) async {
      final (fields, harness) = await pumpFields(tester);
      final due = FieldHarness(tester, harness.widget, 'due');
      await due.tapField();
      await tester.pump();
      expect(find.byKey(FotionKeys.datePicker), findsOneWidget);
      await due.click(tester.getCenter(find.byKey(FotionKeys.dateCell('2026-11-29'))));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.datePicker), findsNothing);
      expect(find.descendant(of: due.field, matching: find.text('@Tomorrow', findRichText: true)), findsOneWidget);
      final chip = due.controller.nodes.findNodes('date').single.position;
      await due.click(tester.getCenter(find.descendant(of: due.field, matching: find.byKey(FotionKeys.dateChip(chip)))));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(FotionKeys.datePicker), findsOneWidget);
      expect(tester.widgetList<DateCell>(find.byType(DateCell)).singleWhere((cell) => cell.selected).value, '2026-11-29');
    });
  });
}
