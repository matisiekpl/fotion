import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/extensions/dates.dart';
import 'package:fotion/src/extensions/mention.dart';
import 'package:fotion/src/i18n/labels.dart';

import 'helpers.dart';

void main() {
  final today = DateTime(2026, 11, 28);
  const en = FotionLabels.of(FotionLocale.en);
  const pl = FotionLabels.of(FotionLocale.pl);

  String? parse(String query, [String locale = 'en']) {
    final date = DateQuery.parse(query, locale, today);
    return date == null ? null : DateQuery.toValue(date);
  }

  group('parseDateQuery', () {
    test('reads numeric dates', () {
      expect(parse('2026-12-05'), '2026-12-05');
      expect(parse('5.12'), '2026-12-05');
      expect(parse('5.12.27'), '2027-12-05');
      expect(parse('12/5'), '2026-12-05');
      expect(parse('5/12', 'pl'), '2026-12-05');
    });

    test('rejects dates that do not exist', () {
      expect(parse('31.02'), isNull);
      expect(parse('2026-13-01'), isNull);
    });

    test('reads month names in the locale and in English', () {
      expect(parse('dec 5'), '2026-12-05');
      expect(parse('5 december 2027'), '2027-12-05');
      expect(parse('5 grudnia', 'pl'), '2026-12-05');
      expect(parse('5 gru', 'pl'), '2026-12-05');
      expect(parse('5 dec', 'pl'), '2026-12-05');
    });

    test('moves weekday names to the next occurrence', () {
      expect(parse('monday'), '2026-11-30');
      expect(parse('sat'), '2026-12-05');
      expect(parse('poniedzialek', 'pl'), '2026-11-30');
      expect(parse('środa', 'pl'), '2026-12-02');
    });

    test('ignores words that are not dates', () {
      expect(parse('ada'), isNull);
      expect(parse('niezly', 'pl'), isNull);
      expect(parse(''), isNull);
    });
  });

  group('formatDate', () {
    test('uses relative labels around today and absolute dates otherwise', () {
      expect(DateQuery.format('2026-11-28', null, 'en', en, today), 'Today');
      expect(DateQuery.format('2026-11-29', '09:00', 'en', en, today), 'Tomorrow, 09:00');
      expect(DateQuery.format('2026-11-27', null, 'en', en, today), 'Yesterday');
      expect(DateQuery.format('2031-12-05', null, 'en', en, today), 'Dec 5, 2031');
      expect(DateQuery.format('2026-11-28', null, 'en', en, null), 'Nov 28, 2026');
    });
  });

  group('date mention items', () {
    test('shows today and tomorrow for an empty query', () {
      expect(DateQuery.items('', 'en', en, today).map((item) => item.dateValue), ['2026-11-28', '2026-11-29']);
    });

    test('filters relative labels by prefix and appends parsed dates without duplicates', () {
      expect(DateQuery.items('tom', 'en', en, today).map((item) => item.label), ['Tomorrow']);
      expect(DateQuery.items('yes', 'en', en, today).map((item) => item.dateValue), ['2026-11-27']);
      expect(DateQuery.items('jut', 'pl', pl, today).map((item) => item.dateValue), ['2026-11-29']);
      final parsed = DateQuery.items('2031-12-05', 'en', en, today);
      expect(parsed.single.id, 'date:2031-12-05');
      expect(parsed.single.label, 'Dec 5, 2031');
      expect(parsed.single.group, en[LabelKey.dateGroup]);
    });

    test('inserts a date chip from the @ list', () async {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['']));
      editor.chain().setTextSelection(1).run();
      TestEditor.typeWithRules(editor, 'Due @tom');
      final controller = Mentions.controller(editor, 'dates')!;
      expect(controller.active, isTrue);
      final items = await controller.fetch();
      expect(items!.map((item) => item.label), ['Tomorrow']);
      controller.select(items.first);
      final paragraph = (editor.getJson()['content'] as List).first as Map;
      final content = paragraph['content'] as List;
      expect(content[1], {
        'type': 'date',
        'attrs': {'date': '2026-11-29', 'time': null},
      });
      expect(editor.getText(), 'Due @2026-11-29 ');
    });
  });
}
