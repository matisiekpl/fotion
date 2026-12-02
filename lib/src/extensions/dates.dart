import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../core/text.dart';
import '../i18n/labels.dart';
import 'mention.dart';

class DateQuery {
  static bool initialized = false;

  static void ensureInitialized() {
    if (initialized) return;
    initializeDateFormatting();
    initialized = true;
  }

  static String toValue(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  static DateTime fromValue(String value) {
    final parts = value.split('-').map((part) => int.tryParse(part)).toList();
    return DateTime(parts.isNotEmpty ? parts[0] ?? 1970 : 1970, parts.length > 1 ? parts[1] ?? 1 : 1, parts.length > 2 ? parts[2] ?? 1 : 1);
  }

  static DateTime addDays(DateTime date, int days) => DateTime(date.year, date.month, date.day + days);

  static DateTime? create(int year, int month, int day) {
    final date = DateTime(year < 100 ? 2000 + year : year, month, day);
    return date.month == month && date.day == day && month >= 1 && month <= 12 ? date : null;
  }

  static List<List<String>> localizedNames(String locale, String pattern, List<DateTime> dates) {
    ensureInitialized();
    final languages = {locale, 'en'};
    return [
      for (final date in dates) {for (final language in languages) TextNormalizer.normalize(DateFormat(pattern, language).format(date))}.toList(),
    ];
  }

  static int findName(String token, List<List<String>> names, bool inflected) {
    if (token.length < 3) return -1;
    for (var index = 0; index < names.length; index++) {
      if (names[index].any((name) => name.startsWith(token) || (inflected && name.length >= 3 && token.startsWith(name.substring(0, 3))))) return index;
    }
    return -1;
  }

  static DateTime? parse(String query, String locale, DateTime today) {
    final text = TextNormalizer.normalize(query).trim().replaceAll(RegExp(r'\s+'), ' ');
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
    if (iso != null) return create(int.parse(iso.group(1)!), int.parse(iso.group(2)!), int.parse(iso.group(3)!));
    final numeric = RegExp(r'^(\d{1,2})([./])(\d{1,2})(?:\2(\d{2}|\d{4}))?$').firstMatch(text);
    if (numeric != null) {
      final monthFirst = numeric.group(2) == '/' && locale.startsWith('en');
      final day = int.parse(monthFirst ? numeric.group(3)! : numeric.group(1)!);
      final month = int.parse(monthFirst ? numeric.group(1)! : numeric.group(3)!);
      return create(numeric.group(4) != null ? int.parse(numeric.group(4)!) : today.year, month, day);
    }
    final months = localizedNames(locale, 'LLLL', [for (var index = 0; index < 12; index++) DateTime(2024, index + 1, 1)]);
    final named = RegExp(r'^(\d{1,2}) ([a-z]+)(?: (\d{4}))?$').firstMatch(text) ?? RegExp(r'^([a-z]+) (\d{1,2})(?:,? (\d{4}))?$').firstMatch(text);
    if (named != null) {
      final dayFirst = RegExp(r'^\d').hasMatch(named.group(1) ?? '');
      final month = findName(dayFirst ? named.group(2)! : named.group(1)!, months, true);
      final day = int.parse(dayFirst ? named.group(1)! : named.group(2)!);
      return month < 0 ? null : create(named.group(3) != null ? int.parse(named.group(3)!) : today.year, month + 1, day);
    }
    final weekdays = localizedNames(locale, 'EEEE', [for (var index = 0; index < 7; index++) DateTime(2024, 1, 1 + index)]);
    final weekday = findName(text, weekdays, false);
    if (weekday >= 0) {
      final current = (today.weekday + 6) % 7;
      return addDays(today, ((weekday - current + 6) % 7) + 1);
    }
    return null;
  }

  static String format(String value, String? time, String locale, FotionLabels labels, DateTime? today) {
    ensureInitialized();
    final date = fromValue(value);
    String? relative;
    if (today != null) {
      final offset = DateTime.utc(date.year, date.month, date.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
      relative = switch (offset) {
        -1 => labels[LabelKey.dateYesterday],
        0 => labels[LabelKey.dateToday],
        1 => labels[LabelKey.dateTomorrow],
        _ => null,
      };
    }
    final text = relative ?? DateFormat.yMMMd(locale).format(date);
    return time != null && time.isNotEmpty ? '$text, $time' : text;
  }

  static String detail(String value, String locale) {
    ensureInitialized();
    return DateFormat.yMMMMEEEEd(locale).format(fromValue(value));
  }

  static List<MentionItem> items(String query, String locale, FotionLabels labels, DateTime today) {
    final text = TextNormalizer.normalize(query);
    final relative = [
      (labels[LabelKey.dateToday], 'today', 0),
      (labels[LabelKey.dateTomorrow], 'tomorrow', 1),
      (labels[LabelKey.dateYesterday], 'yesterday', -1),
    ];
    final dates = [
      for (final (label, english, offset) in relative)
        if (text.isNotEmpty ? TextNormalizer.normalize(label).startsWith(text) || english.startsWith(text) : offset >= 0) addDays(today, offset),
    ];
    final parsed = text.isNotEmpty ? parse(query, locale, today) : null;
    if (parsed != null) dates.add(parsed);
    final values = {for (final date in dates) toValue(date)};
    return [
      for (final value in values)
        MentionItem(
          id: 'date:$value',
          label: format(value, null, locale, labels, today),
          detail: detail(value, locale),
          group: labels[LabelKey.dateGroup],
          icon: 'calendar',
          dateValue: value,
        ),
    ];
  }
}
