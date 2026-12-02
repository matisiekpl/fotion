import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

import 'settings.dart';

import 'people.dart';
import 'widgets/controls.dart';

enum PersonRole { owner, reviewer, contributor, observer }

class PersonPopover extends StatefulWidget {
  final FotionNodePopover popover;
  final FotionLocale locale;

  const PersonPopover({super.key, required this.popover, required this.locale});

  @override
  PersonPopoverState createState() => PersonPopoverState();
}

class PersonPopoverState extends State<PersonPopover> {
  final GlobalKey<DemoInputState> searchKey = GlobalKey();
  String query = '';
  bool picking = false;

  FotionNodePopover get popover => widget.popover;

  static String roleLabel(PersonRole role) => '${role.name[0].toUpperCase()}${role.name.substring(1)}';

  PersonRole get role => PersonRole.values.firstWhere((value) => roleLabel(value) == popover.attrs['role'], orElse: () => PersonRole.owner);

  bool get suggested => popover.attrs['status'] == 'suggested';

  void reassign(MentionItem person) {
    popover.update({'personId': person.id, 'name': person.label, 'status': 'suggested'});
    searchKey.currentState?.clear();
  }

  Widget row(String label, Widget child, FotionThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(label, style: TextStyle(color: theme.textSecondary, fontSize: 12)),
          ),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final text = DemoTextScope.of(context);
    final name = '${popover.attrs['name']}';
    final due = popover.attrs['due'] as String?;
    final needle = query.trim().toLowerCase();
    final matches = [
      for (final person in DemoPeople.people)
        if (person.id != popover.attrs['personId'] && person.label.toLowerCase().contains(needle)) person,
    ];
    return MenuSurface(
      key: const ValueKey('person-popover'),
      width: 300,
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: theme.accentSoft, shape: BoxShape.circle),
                child: Text(
                  name.isEmpty ? '?' : name[0],
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: FotionThemeData.accent),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: suggested ? theme.hover : theme.accentSoft, borderRadius: BorderRadius.circular(4)),
                child: Text(
                  suggested ? text.pick('Suggested', 'Sugerowany') : text.pick('Confirmed', 'Potwierdzony'),
                  style: TextStyle(fontSize: 12, color: suggested ? theme.textSecondary : FotionThemeData.accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          row(text.pick('Role', 'Rola'), DemoSelect<PersonRole>(value: role, options: PersonRole.values, label: roleLabel, onChanged: (value) => popover.update({'role': roleLabel(value)})), theme),
          row(text.pick('Due', 'Termin'), DemoButton(label: due ?? text.pick('No date', 'Brak daty'), onTap: () => setState(() => picking = !picking)), theme),
          if (picking)
            FotionDatePicker(
              date: due,
              locale: widget.locale.languageTag,
              labels: FotionLabels.of(widget.locale),
              onChange: (date, time) => popover.update({'due': date}),
              onClear: () {
                popover.update({'due': null});
                setState(() => picking = false);
              },
            ),
          const SizedBox(height: 4),
          DemoInput(key: searchKey, placeholder: text.pick('Reassign to…', 'Przypisz do…'), onChanged: (value) => setState(() => query = value)),
          if (needle.isNotEmpty)
            for (final person in matches)
              MenuItem(
                key: ValueKey('person-option-${person.id}'),
                title: person.label,
                trailing: [Text(person.detail ?? '', style: TextStyle(color: theme.textSecondary, fontSize: 12))],
                onTap: () => reassign(person),
              ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (suggested)
                DemoButton(
                  key: const ValueKey('person-confirm'),
                  label: text.pick('Confirm', 'Potwierdź'),
                  onTap: () {
                    popover.update({'status': 'confirmed'});
                    popover.close();
                  },
                )
              else
                DemoButton(label: text.pick('Mark as suggested', 'Oznacz jako sugestię'), onTap: () => popover.update({'status': 'suggested'})),
              const Spacer(),
              DemoButton(key: const ValueKey('person-remove'), label: text.pick('Remove', 'Usuń'), onTap: popover.remove),
            ],
          ),
        ],
      ),
    );
  }
}
