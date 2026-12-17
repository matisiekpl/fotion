import 'package:flutter/widgets.dart';

import '../commands/registry.dart';
import '../core/cancellation.dart';
import '../extensions/mention.dart';
import '../i18n/labels.dart';
import '../state/state.dart' as pm;
import '../suggestion/suggestion.dart';
import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/keys.dart';
import 'context.dart';
import 'floating.dart';

class SuggestionGroup<T> {
  final String name;
  final List<T> items;

  const SuggestionGroup(this.name, this.items);
}

class SuggestionMenu<T> extends StatefulWidget {
  final MenuContext menu;
  final List<SuggestionGroup<T>> groups;
  final bool loading;
  final Widget Function(T item, bool selected, VoidCallback onTap, VoidCallback onHover) itemBuilder;
  final void Function(T item) onSelect;
  final bool Function(T item)? disabled;
  final Widget? footer;
  final double width;
  final double maximumHeight;
  final String? loadingText;
  final String? emptyText;

  const SuggestionMenu({
    super.key,
    required this.menu,
    required this.groups,
    required this.itemBuilder,
    required this.onSelect,
    this.loading = false,
    this.disabled,
    this.footer,
    this.width = 320,
    this.maximumHeight = 460,
    this.loadingText,
    this.emptyText,
  });

  @override
  SuggestionMenuState<T> createState() => SuggestionMenuState<T>();
}

class SuggestionMenuState<T> extends State<SuggestionMenu<T>> {
  final Map<int, GlobalKey> itemKeys = {};
  int selectedIndex = 0;

  List<T> get items => [for (final group in widget.groups) ...group.items];

  @override
  void initState() {
    super.initState();
    widget.menu.view.keyHandlers.add(handleKey);
  }

  @override
  void didUpdateWidget(SuggestionMenu<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = [for (final group in oldWidget.groups) ...group.items];
    final current = items;
    if (previous.length != current.length || !Iterable.generate(current.length).every((index) => identical(previous[index], current[index]))) selectedIndex = 0;
  }

  @override
  void dispose() {
    widget.menu.view.keyHandlers.remove(handleKey);
    super.dispose();
  }

  void select(int index) {
    final list = items;
    if (index < 0 || index >= list.length) return;
    final item = list[index];
    if (widget.disabled?.call(item) ?? false) return;
    widget.onSelect(item);
  }

  void highlight(int index, {bool scroll = false}) {
    setState(() => selectedIndex = index);
    if (!scroll) return;
    WidgetsBinding.instance.addPostFrameCallback((duration) {
      final context = itemKeys[index]?.currentContext;
      if (context != null && context.mounted) Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      final again = itemKeys[index]?.currentContext;
      if (again != null && again.mounted) Scrollable.ensureVisible(again, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  bool handleKey(pm.EditorKeyEvent event) {
    final count = items.length;
    if (count == 0 || event.shiftKey || event.metaKey || event.ctrlKey || event.altKey) return false;
    switch (event.key) {
      case 'ArrowDown':
        highlight((selectedIndex + 1) % count, scroll: true);
        return true;
      case 'ArrowUp':
        highlight((selectedIndex - 1 + count) % count, scroll: true);
        return true;
      case 'Enter' || 'Tab':
        select(selectedIndex);
        return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.menu.labels;
    final rows = <Widget>[];
    var index = 0;
    for (var groupIndex = 0; groupIndex < widget.groups.length; groupIndex++) {
      final group = widget.groups[groupIndex];
      if (groupIndex > 0) rows.add(const MenuSeparator());
      if (group.name.isNotEmpty) rows.add(MenuGroupTitle(group.name));
      for (final item in group.items) {
        final current = index;
        rows.add(KeyedSubtree(
          key: itemKeys.putIfAbsent(current, GlobalKey.new),
          child: widget.itemBuilder(item, current == selectedIndex, () => select(current), () {
            if (selectedIndex != current) highlight(current);
          }),
        ));
        index++;
      }
    }
    final empty = index == 0;
    final body = empty ? MenuEmpty(widget.loading ? widget.loadingText ?? '…' : widget.emptyText ?? labels[LabelKey.slashEmpty], key: FotionKeys.menuEmpty) : null;
    return MenuSurface(
      width: widget.width,
      padding: EdgeInsets.zero,
      maximumHeight: widget.maximumHeight,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: body != null ? [body] : rows),
          ),
        ),
        ?widget.footer,
      ]),
    );
  }
}

class SlashMenuView extends StatelessWidget {
  final MenuContext menu;
  final SuggestionController<CommandItem> controller;

  const SlashMenuView({super.key, required this.menu, required this.controller});

  List<SuggestionGroup<CommandItem>> groups() {
    final query = controller.query;
    final result = controller.items(query, CancellationToken());
    final items = result is List<CommandItem> ? result : const <CommandItem>[];
    if (query.isNotEmpty) return [SuggestionGroup('', items)];
    return [for (final group in CommandRegistry.group(items)) SuggestionGroup(group.name, group.items)];
  }

  Widget item(BuildContext context, CommandItem item, bool selected, VoidCallback onTap, VoidCallback onHover) {
    final theme = FotionTheme.of(context);
    return MenuItem(
      key: FotionKeys.command(item.id),
      title: item.title,
      tooltip: item.description,
      minimumHeight: 32,
      selected: selected,
      disabled: item.disabled?.call(menu.editor) ?? false,
      leading: SizedBox.square(dimension: 24, child: Center(child: MenuIcons.of(item.icon, size: 20, color: theme.text))),
      trailing: [
        if (item.tag != null) Padding(padding: const EdgeInsets.only(left: 4), child: Text('· ${item.tag}', style: TextStyle(color: theme.textTertiary))),
        if (item.badge != null)
          Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(color: theme.accentSoft, borderRadius: BorderRadius.circular(4)),
            child: Text(item.badge!, style: const TextStyle(color: FotionThemeData.accent, fontSize: 12, fontWeight: FontWeight.w500)),
          ),
        if (item.shortcut != null) MenuShortcut(item.shortcut!),
      ],
      onTap: onTap,
      onHover: onHover,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final height = MediaQuery.maybeSizeOf(context)?.height ?? 920;
    return SuggestionMenu<CommandItem>(
      key: FotionKeys.slashMenu,
      menu: menu,
      groups: groups(),
      maximumHeight: height * 0.5 < 460 ? height * 0.5 : 460,
      disabled: (item) => item.disabled?.call(menu.editor) ?? false,
      onSelect: controller.select,
      itemBuilder: (entry, selected, onTap, onHover) => item(context, entry, selected, onTap, onHover),
      footer: menu.mobile ? null : PointerTap(
        key: FotionKeys.slashFooter,
        onTap: controller.exit,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.divider))),
          child: Row(children: [
            Expanded(child: Text(menu.labels[LabelKey.closeMenu], style: TextStyle(color: theme.textSecondary))),
            const MenuShortcut('esc'),
          ]),
        ),
      ),
    );
  }
}

class MentionMenuView extends StatefulWidget {
  final MenuContext menu;
  final SuggestionController<MentionItem> controller;
  final MentionOptions? options;

  final double? dockedHeight;

  const MentionMenuView({super.key, required this.menu, required this.controller, this.options, this.dockedHeight});

  @override
  MentionMenuViewState createState() => MentionMenuViewState();
}

class MentionMenuViewState extends State<MentionMenuView> {
  String? query;
  List<MentionItem> items = const [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(MentionMenuView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller.query != query) refresh();
  }

  void refresh() {
    final current = widget.controller.query;
    query = current;
    loading = true;
    widget.controller.fetch().then((result) {
      if (!mounted || result == null || query != current) return;
      setState(() {
        items = result;
        loading = false;
      });
    });
  }

  List<SuggestionGroup<MentionItem>> get groups {
    final result = <String, List<MentionItem>>{};
    for (final item in items) {
      result.putIfAbsent(item.group ?? '', () => []).add(item);
    }
    return [for (final entry in result.entries) SuggestionGroup(entry.key, entry.value)];
  }

  Widget visual(MentionItem item, FotionThemeData theme) {
    final icon = MenuIcons.of(item.icon, size: 18, color: theme.textSecondary);
    if (icon != null) return icon;
    if (item.avatar != null) {
      return ClipOval(child: Image(image: widget.menu.services.imageProvider(item.avatar!), width: 20, height: 20, fit: BoxFit.cover));
    }
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: theme.active, shape: BoxShape.circle),
      child: Text(item.initials, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: theme.textSecondary)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final options = widget.options;
    return SuggestionMenu<MentionItem>(
      key: FotionKeys.mentionList,
      menu: widget.menu,
      groups: groups,
      loading: loading,
      width: widget.dockedHeight == null ? 300 : double.infinity,
      maximumHeight: widget.dockedHeight ?? 420,
      onSelect: widget.controller.select,
      loadingText: options?.loadingText,
      emptyText: options?.emptyText?.call(widget.controller.query),
      itemBuilder: (item, selected, onTap, onHover) => options?.itemBuilder == null ? MenuItem(
        key: FotionKeys.mentionItem(item.id),
        title: item.label,
        tooltip: item.description,
        leading: visual(item, theme),
        trailing: [
          if (item.detail != null)
            Flexible(child: Padding(padding: const EdgeInsets.only(left: 6), child: Text('— ${item.detail}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.textSecondary)))),
        ],
        selected: selected,
        onTap: onTap,
        onHover: onHover,
      ) : MouseRegion(
        key: FotionKeys.mentionItem(item.id),
        onEnter: (event) => onHover(),
        child: PointerTap(onTap: onTap, child: options!.itemBuilder!(context, item, selected)),
      ),
    );
  }
}
