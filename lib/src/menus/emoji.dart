import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/text.dart';
import '../i18n/labels.dart';
import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/editor_view.dart';
import '../view/icons.dart';
import '../view/keys.dart';
import '../view/services.dart';
import 'floating.dart';
import 'input.dart';

enum EmojiCategory {
  recent(LabelKey.emojiRecent, FotionIcons.clock),
  people(LabelKey.emojiPeople, FotionIcons.smile),
  nature(LabelKey.emojiNature, FotionIcons.leaf),
  food(LabelKey.emojiFood, FotionIcons.apple),
  activity(LabelKey.emojiActivity, FotionIcons.trophy),
  travel(LabelKey.emojiTravel, FotionIcons.plane),
  objects(LabelKey.emojiObjects, FotionIcons.callout),
  symbols(LabelKey.emojiSymbols, FotionIcons.hash),
  flags(LabelKey.emojiFlags, FotionIcons.flag),
  results(LabelKey.emojiSearch, FotionIcons.clock);

  const EmojiCategory(this.label, this.icon);

  final LabelKey label;
  final FotionIconData icon;
}

class EmojiEntry {
  final String emoji;
  final String name;
  final String search;

  const EmojiEntry(this.emoji, this.name, this.search);
}

class EmojiGroup {
  final EmojiCategory category;
  final List<EmojiEntry> emojis;

  const EmojiGroup(this.category, this.emojis);
}

class EmojiData {
  static const String recentKey = 'votion:emoji-recent';
  static const int recentLimit = 24;
  static const Map<int, EmojiCategory> categories = {
    0: EmojiCategory.people,
    1: EmojiCategory.people,
    3: EmojiCategory.nature,
    4: EmojiCategory.food,
    5: EmojiCategory.travel,
    6: EmojiCategory.activity,
    7: EmojiCategory.objects,
    8: EmojiCategory.symbols,
    9: EmojiCategory.flags,
  };
  static final Map<(Object, String), List<EmojiGroup>> cache = {};

  static Future<List<EmojiGroup>> load(String locale, Future<String> Function(String locale) loader) async {
    final key = (loader, locale);
    final cached = cache[key];
    if (cached != null) return cached;
    return cache[key] = parse(await loader(locale));
  }

  static List<EmojiGroup> parse(String source) {
    final entries = [for (final item in jsonDecode(source) as List) (item as Map).cast<String, Object?>()];
    entries.sort((first, second) => ((first['order'] as num?) ?? 0).compareTo((second['order'] as num?) ?? 0));
    final grouped = {for (final category in categories.values) category: <EmojiEntry>[]};
    for (final item in entries) {
      final category = categories[item['group']];
      if (category == null) continue;
      final label = '${item['label']}';
      final words = [label, ...((item['tags'] as List?) ?? const []), ...((item['shortcodes'] as List?) ?? const [])];
      grouped[category]!.add(EmojiEntry('${item['unicode']}', label, TextNormalizer.normalize(words.join(' '))));
    }
    return [for (final entry in grouped.entries) EmojiGroup(entry.key, entry.value)];
  }

  static List<EmojiEntry> search(List<EmojiGroup> groups, String query) {
    final term = TextNormalizer.normalize(query);
    final words = term.split(RegExp(r'\s+'));
    int rank(EmojiEntry entry) {
      final name = TextNormalizer.normalize(entry.name);
      if (name == term) return 0;
      if (name.startsWith(term)) return 1;
      return name.split(RegExp(r'\s+')).any((word) => word.startsWith(term)) ? 2 : 3;
    }

    final matches = <(EmojiEntry, int, int)>[];
    var index = 0;
    for (final group in groups) {
      for (final entry in group.emojis) {
        if (words.every(entry.search.contains)) matches.add((entry, index, rank(entry)));
        index++;
      }
    }
    matches.sort((first, second) => first.$3 != second.$3 ? first.$3 - second.$3 : first.$2 - second.$2);
    return [for (final match in matches) match.$1];
  }

  static List<String> decodeRecent(String? stored) {
    try {
      final value = stored == null ? const [] : jsonDecode(stored);
      return value is List
          ? [
              for (final item in value)
                if (item is String) item,
            ].take(recentLimit).toList()
          : const [];
    } catch (error) {
      return const [];
    }
  }
}

class FotionEmojiPicker extends StatefulWidget {
  static const double width = 408;
  static const double height = 356;
  static const double cell = 32;
  static const double titleHeight = 30;

  final String locale;
  final FotionLabels labels;
  final ValueChanged<String> onSelect;
  final VoidCallback? onClose;
  final FotionServices services;

  const FotionEmojiPicker({super.key, required this.onSelect, this.onClose, this.locale = 'en', this.labels = const FotionLabels.of(FotionLocale.en), this.services = const FotionServices()});

  @override
  FotionEmojiPickerState createState() => FotionEmojiPickerState();
}

class FotionEmojiPickerState extends State<FotionEmojiPicker> {
  final TextEditingController query = TextEditingController();
  final ScrollController scroll = ScrollController();
  List<EmojiGroup>? groups;
  List<String> recent = const [];
  EmojiCategory active = EmojiCategory.recent;
  double innerWidth = FotionEmojiPicker.width - 16;

  @override
  void initState() {
    super.initState();
    scroll.addListener(spy);
    EmojiData.load(widget.locale, widget.services.emojiLoader).then((value) {
      if (mounted) setState(() => groups = value);
    });
    widget.services.preferences.read(EmojiData.recentKey).then((value) {
      if (mounted) setState(() => recent = EmojiData.decodeRecent(value));
    });
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  List<EmojiGroup> get sections {
    final loaded = groups ?? const [];
    if (query.text.trim().isNotEmpty) return [EmojiGroup(EmojiCategory.results, EmojiData.search(loaded, query.text))];
    final entries = {
      for (final group in loaded)
        for (final entry in group.emojis) entry.emoji: entry,
    };
    return [
      if (recent.isNotEmpty) EmojiGroup(EmojiCategory.recent, [for (final emoji in recent) entries[emoji] ?? EmojiEntry(emoji, emoji, '')]),
      ...loaded,
    ];
  }

  bool get large => FloatingPortal.narrow(context);

  double get cellSize => large ? 50 : FotionEmojiPicker.cell;

  int get columns => math.max(1, (innerWidth / cellSize).floor());

  double sectionHeight(EmojiGroup group) {
    final rows = (group.emojis.length / columns).ceil();
    final title = group.category == EmojiCategory.results ? 4.0 : (large ? 44.0 : FotionEmojiPicker.titleHeight);
    return title + rows * cellSize + math.max(0, rows - 1) * 2;
  }

  List<double> get offsets {
    final result = <double>[];
    var offset = 0.0;
    for (final group in sections) {
      result.add(offset);
      offset += sectionHeight(group);
    }
    return result;
  }

  void spy() {
    final list = sections;
    final starts = offsets;
    var current = list.isEmpty ? EmojiCategory.recent : list.first.category;
    for (var index = 0; index < list.length; index++) {
      if (starts[index] <= scroll.offset + 8) current = list[index].category;
    }
    if (current != active) setState(() => active = current);
  }

  void jump(EmojiCategory category) {
    final list = sections;
    final index = list.indexWhere((group) => group.category == category);
    if (index < 0 || !scroll.hasClients) return;
    scroll.jumpTo(math.min(offsets[index], scroll.position.maxScrollExtent));
    setState(() => active = category);
  }

  Future<void> choose(String emoji) async {
    final next = [emoji, ...recent.where((value) => value != emoji)].take(EmojiData.recentLimit).toList();
    setState(() => recent = next);
    widget.services.preferences.write(EmojiData.recentKey, jsonEncode(next));
    widget.onSelect(emoji);
  }

  void chooseFirst() {
    final list = sections;
    if (list.isNotEmpty && list.first.emojis.isNotEmpty) choose(list.first.emojis.first.emoji);
  }

  KeyEventResult key(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onClose?.call();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      chooseFirst();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget cell(EmojiEntry entry, FotionThemeData theme) {
    return Semantics(
      label: entry.name,
      button: true,
      child: PointerTap(
        key: FotionKeys.emoji(entry.name),
        onTap: () => choose(entry.emoji),
        child: SizedBox.square(
          dimension: cellSize,
          child: Center(
            child: Text(
              entry.emoji,
              style: TextStyle(fontSize: large ? 34 : 24, height: 1, fontFamilyFallback: ['Apple Color Emoji', 'Segoe UI Emoji', 'Noto Color Emoji']),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> slivers(FotionThemeData theme) {
    final result = <Widget>[];
    for (final group in sections) {
      final title = group.category == EmojiCategory.results ? '' : widget.labels[group.category.label];
      result.add(
        SliverToBoxAdapter(
          key: FotionKeys.emojiSection(group.category.name),
          child: SizedBox(
            height: group.category == EmojiCategory.results ? 4 : (large ? 44 : FotionEmojiPicker.titleHeight),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                child: Text(
                  title,
                  style: TextStyle(color: theme.textSecondary, fontSize: large ? 16 : 12, fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ),
        ),
      );
      result.add(
        SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisExtent: cellSize, mainAxisSpacing: 2),
          delegate: SliverChildBuilderDelegate((context, index) => cell(group.emojis[index], theme), childCount: group.emojis.length),
        ),
      );
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final searching = query.text.trim().isNotEmpty;
    final list = sections;
    final empty = groups != null && searching && list.first.emojis.isEmpty;
    return SizedBox(
      key: FotionKeys.emojiPicker,
      height: large ? MediaQuery.sizeOf(context).height * 0.62 : FotionEmojiPicker.height,
      child: Column(
        children: [
          Padding(
            padding: large ? const EdgeInsets.fromLTRB(16, 8, 16, 4) : const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: MenuInput(
              key: FotionKeys.emojiSearch,
              filled: large,
              height: large ? 44 : 30,
              icon: large ? FotionIcons.search : null,
              controller: query,
              autofocus: !EditorViewState.touchPlatform,
              placeholder: widget.labels[LabelKey.emojiSearch],
              onKey: key,
              onChanged: (value) => setState(() {}),
              onSubmitted: (value) => chooseFirst(),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                innerWidth = constraints.maxWidth - (large ? 32 : 16);
                if (empty) {
                  return Center(
                    child: Text(
                      widget.labels[LabelKey.emojiEmpty],
                      key: FotionKeys.emojiEmpty,
                      style: TextStyle(color: theme.textSecondary),
                    ),
                  );
                }
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: large ? 16 : 8),
                  child: CustomScrollView(controller: scroll, slivers: slivers(theme)),
                );
              },
            ),
          ),
          if (!searching)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: theme.border)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final group in list)
                    if (large) Expanded(child: tab(group, theme)) else tab(group, theme),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget tab(EmojiGroup group, FotionThemeData theme) {
    return PointerTap(
      key: FotionKeys.emojiTab(group.category.name),
      onTap: () => jump(group.category),
      child: Container(
        width: large ? null : 34,
        height: large ? 40 : 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: active == group.category ? theme.active : null, borderRadius: BorderRadius.circular(large ? 10 : 6)),
        child: FotionIcon(group.category.icon, size: large ? 22 : 18, strokeWidth: 1.6, color: active == group.category ? theme.text : theme.textSecondary),
      ),
    );
  }
}

class EmojiPopover extends StatelessWidget {
  final Widget picker;

  const EmojiPopover({super.key, required this.picker});

  @override
  Widget build(BuildContext context) {
    final sheet = FloatingPortal.narrow(context);
    return MenuSurface(width: sheet ? null : FotionEmojiPicker.width, sheet: sheet, padding: EdgeInsets.zero, child: picker);
  }
}
