import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../extensions/dates.dart';
import '../i18n/labels.dart';
import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/icons.dart';
import '../view/keys.dart';
import 'input.dart';

class DateCell extends StatelessWidget {
  final String value;
  final int day;
  final bool outside;
  final bool today;
  final bool selected;
  final bool large;
  final VoidCallback onTap;

  const DateCell({super.key, required this.value, required this.day, required this.outside, required this.today, required this.selected, required this.onTap, this.large = false});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final color = selected ? const Color(0xFFFFFFFF) : (today ? FotionThemeData.danger : (outside ? theme.textTertiary : theme.text));
    return PointerTap(
      onTap: onTap,
      child: Container(
        height: large ? 42 : 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: selected ? FotionThemeData.accent : null, borderRadius: BorderRadius.circular(large ? 9 : 6)),
        child: Text('$day', style: TextStyle(fontSize: large ? 17 : 13, color: color, fontWeight: today ? FontWeight.w600 : FontWeight.w400)),
      ),
    );
  }
}

class DateSwitch extends StatelessWidget {
  final bool value;
  final bool large;
  final VoidCallback onTap;

  const DateSwitch({super.key, required this.value, required this.onTap, this.large = false});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return PointerTap(
      onTap: onTap,
      child: Container(
        width: large ? 51 : 30,
        height: large ? 31 : 18,
        padding: const EdgeInsets.all(2),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(color: value ? FotionThemeData.accent : theme.border, borderRadius: BorderRadius.circular(large ? 16 : 9)),
        child: Container(width: large ? 27 : 14, height: large ? 27 : 14, decoration: const BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle)),
      ),
    );
  }
}

class FotionDatePicker extends StatefulWidget {
  final String? date;
  final String? time;
  final String locale;
  final FotionLabels labels;
  final DateTime Function()? today;
  final void Function(String date, String? time) onChange;
  final VoidCallback? onClear;
  final VoidCallback? onClose;
  final bool sheet;

  const FotionDatePicker({
    super.key,
    required this.onChange,
    this.sheet = false,
    this.date,
    this.time,
    this.onClear,
    this.onClose,
    this.locale = 'en',
    this.labels = const FotionLabels.of(FotionLocale.en),
    this.today,
  });

  static final RegExp timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

  @override
  FotionDatePickerState createState() => FotionDatePickerState();
}

class FotionDatePickerState extends State<FotionDatePicker> {
  late final TextEditingController text = TextEditingController(text: formatted);
  late final TextEditingController time = TextEditingController(text: widget.time ?? '');
  late DateTime shown = DateQuery.fromValue(widget.date ?? todayValue);

  DateTime get today => widget.today?.call() ?? DateTime.now();

  String get todayValue => DateQuery.toValue(today);

  String get formatted => widget.date == null ? '' : DateQuery.format(widget.date!, widget.time, widget.locale, widget.labels, null);

  @override
  void didUpdateWidget(FotionDatePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date || oldWidget.time != widget.time) {
      text.text = formatted;
      if (widget.time != null && time.text != widget.time) time.text = widget.time!;
    }
  }

  @override
  void dispose() {
    text.dispose();
    time.dispose();
    super.dispose();
  }

  String get monthTitle {
    DateQuery.ensureInitialized();
    return DateFormat('MMM y', widget.locale).format(shown);
  }

  List<String> get weekdays {
    DateQuery.ensureInitialized();
    final format = DateFormat.E(widget.locale);
    return [for (var index = 0; index < 7; index++) format.format(DateTime(2024, 1, 1 + index)).substring(0, 2)];
  }

  List<(String, int, bool)> get days {
    final first = DateTime(shown.year, shown.month, 1);
    final start = DateQuery.addDays(first, -((first.weekday + 6) % 7));
    return [
      for (var index = 0; index < 42; index++)
        (DateQuery.toValue(DateQuery.addDays(start, index)), DateQuery.addDays(start, index).day, DateQuery.addDays(start, index).month != first.month),
    ];
  }

  void select(String value) {
    setState(() => shown = DateQuery.fromValue(value));
    widget.onChange(value, widget.time);
  }

  void moveMonth(int step) => setState(() => shown = DateTime(shown.year, shown.month + step, 1));

  void toggleTime() => widget.onChange(widget.date ?? todayValue, widget.time != null ? null : '09:00');

  void submitTime(String value) {
    if (FotionDatePicker.timePattern.hasMatch(value.trim())) widget.onChange(widget.date ?? todayValue, value.trim());
  }

  void submitText() {
    final parsed = DateQuery.parse(text.text, widget.locale, today);
    if (parsed != null) select(DateQuery.toValue(parsed));
  }

  KeyEventResult key(KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    widget.onClose?.call();
    return KeyEventResult.handled;
  }

  Widget nav(Key key, Widget child, VoidCallback onTap, FotionThemeData theme) {
    return PointerTap(
      key: key,
      onTap: onTap,
      child: Container(height: 26, padding: const EdgeInsets.symmetric(horizontal: 6), alignment: Alignment.center, child: DefaultTextStyle.merge(style: TextStyle(color: theme.textSecondary), child: child)),
    );
  }

  Widget card(FotionThemeData theme, Widget child, {EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12)}) {
    if (!widget.sheet) return child;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: padding,
      decoration: BoxDecoration(color: Color.alphaBlend(theme.hover, theme.surface), borderRadius: BorderRadius.circular(12)),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final labels = widget.labels;
    final cells = days;
    final large = widget.sheet;
    final divider = large ? Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 10), color: theme.divider) : Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: theme.border);
    final calendar = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(6, large ? 2 : 10, 2, 4),
        child: Row(children: [
          Expanded(child: Text(monthTitle, style: TextStyle(fontWeight: FontWeight.w600, fontSize: large ? 17 : null))),
          nav(FotionKeys.dateToday, Text(labels[LabelKey.dateToday]), () => setState(() => shown = DateQuery.fromValue(todayValue)), theme),
          nav(FotionKeys.datePrevious, FotionIcon(FotionIcons.chevronLeft, size: large ? 20 : 16, color: theme.textSecondary), () => moveMonth(-1), theme),
          nav(FotionKeys.dateNext, FotionIcon(FotionIcons.chevronRight, size: large ? 20 : 16, color: theme.textSecondary), () => moveMonth(1), theme),
        ]),
      ),
      Row(children: [
        for (final weekday in weekdays)
          Expanded(child: Padding(padding: EdgeInsets.symmetric(vertical: large ? 8 : 4), child: Text(weekday, textAlign: TextAlign.center, style: TextStyle(color: theme.textTertiary, fontSize: large ? 15 : 12)))),
      ]),
      for (var row = 0; row < 6; row++)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Row(children: [
            for (final (value, day, outside) in cells.sublist(row * 7, row * 7 + 7))
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: large ? 4 : 1),
                  child: DateCell(
                    key: FotionKeys.dateCell(value),
                    value: value,
                    day: day,
                    outside: outside,
                    today: value == todayValue,
                    selected: value == widget.date,
                    large: large,
                    onTap: () => select(value),
                  ),
                ),
              ),
          ]),
        ),
    ]);
    final rowStyle = TextStyle(fontSize: large ? 17 : null);
    final timeSection = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: large ? 0 : 6, vertical: 4),
        child: Row(children: [
          Expanded(child: Text(labels[LabelKey.dateIncludeTime], style: rowStyle)),
          DateSwitch(key: FotionKeys.dateTimeSwitch, value: widget.time != null, large: large, onTap: toggleTime),
        ]),
      ),
      if (widget.time != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: MenuInput(key: FotionKeys.dateTimeInput, controller: time, keyboardType: TextInputType.datetime, onSubmitted: submitTime, onChanged: submitTime, onKey: key),
        ),
    ]);
    final clear = PointerTap(
      key: FotionKeys.dateClear,
      onTap: widget.onClear,
      child: Padding(padding: EdgeInsets.all(large ? 2 : 6), child: Text(labels[LabelKey.dateClear], style: rowStyle)),
    );
    final input = MenuInput(key: FotionKeys.dateInput, controller: text, height: large ? 44 : 30, onSubmitted: (value) => submitText(), onBlur: submitText, onKey: key);
    if (!large) {
      return Container(
        key: FotionKeys.datePicker,
        width: 252,
        padding: const EdgeInsets.all(8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [input, calendar, divider, timeSection, divider, clear]),
      );
    }
    return Padding(
      key: FotionKeys.datePicker,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(labels[LabelKey.dateGroup], textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        ),
        card(theme, input),
        card(theme, calendar),
        card(theme, timeSection, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
        card(theme, clear, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14)),
      ]),
    );
  }
}
