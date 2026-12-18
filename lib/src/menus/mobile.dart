import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../commands/registry.dart';
import '../extensions/behavior.dart';
import '../extensions/block_move.dart';
import '../extensions/mention.dart';
import '../suggestion/suggestion.dart';
import '../theme/colors.dart';
import '../i18n/labels.dart';
import '../state/state.dart' as pm;
import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/editor_view.dart';
import '../view/icons.dart';
import '../view/keys.dart';
import 'bubble.dart';
import 'context.dart';
import 'floating.dart';
import 'suggestions.dart';

enum ToolbarPanel { link }

enum ToolbarMode { main, insert, format, color, block }

class KeyboardToolbar extends StatefulWidget {
  final MenuContext menu;
  final VoidCallback? onBlockActions;

  const KeyboardToolbar({super.key, required this.menu, this.onBlockActions});

  static const double barHeight = 50;
  static const double margin = 8;
  static const double mentionHeight = 300;
  static const double reservedHeight = EditorViewState.toolbarHeight;

  @override
  KeyboardToolbarState createState() => KeyboardToolbarState();
}

class KeyboardToolbarState extends State<KeyboardToolbar> {
  static double keyboardHeight = 300;

  final GlobalKey barKey = GlobalKey();
  ToolbarPanel? panel;
  ToolbarMode mode = ToolbarMode.main;
  pm.Selection? keptSelection;

  MenuContext get menu => widget.menu;

  EditorViewState get view => menu.view;

  double get panelHeight => keyboardHeight - MediaQuery.paddingOf(context).bottom > 200 ? keyboardHeight : 300;

  double get reservedExtent => KeyboardToolbar.reservedHeight + (panelArea && view.keyboardSuppressed.value ? panelHeight : 0);

  bool get panelArea => mode == ToolbarMode.insert || mode == ToolbarMode.format || mode == ToolbarMode.color;

  @override
  void initState() {
    super.initState();
    view.keyboardSuppressed.addListener(suppressionChanged);
  }

  @override
  void dispose() {
    view.keyboardSuppressed.removeListener(suppressionChanged);
    final owner = view;
    SchedulerBinding.instance.addPostFrameCallback((duration) {
      if (owner.mounted) owner.accessoryExtent.value = KeyboardToolbar.reservedHeight;
    });
    super.dispose();
  }

  void suppressionChanged() {
    if (!view.keyboardSuppressed.value && panelArea && mounted) setState(() => mode = ToolbarMode.main);
    view.accessoryExtent.value = reservedExtent;
  }

  void enter(ToolbarMode next) {
    setState(() {
      mode = next;
      panel = null;
    });
    if (panelArea) {
      view.hideKeyboard();
    } else if (view.keyboardSuppressed.value) {
      view.showKeyboard();
    }
    suppressionChanged();
  }

  void switchTo(ToolbarMode next) => enter(mode == next ? ToolbarMode.main : next);

  Rect? get barRect {
    final box = barKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.attached || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  void close() {
    if (mounted) setState(() => panel = null);
  }

  void type(String text) {
    final selection = menu.editor.state.selection;
    menu.editor.handleTextInput(selection.from, selection.to, text);
  }

  String? get listItem {
    final resolved = menu.editor.state.selection.resolvedFrom;
    for (var depth = resolved.depth; depth > 0; depth--) {
      final name = resolved.node(depth).type.name;
      if (name == 'listItem' || name == 'taskItem') return name;
    }
    return null;
  }

  bool get nestedItem {
    final resolved = menu.editor.state.selection.resolvedFrom;
    for (var depth = resolved.depth; depth > 2; depth--) {
      if (BlockMove.itemTypes.contains(resolved.node(depth).type.name)) return BlockMove.itemTypes.contains(resolved.node(depth - 2).type.name);
    }
    return false;
  }

  void indent(bool deeper) {
    final item = listItem;
    if (item == null) return;
    final chain = menu.editor.chain().focus();
    (deeper ? chain.sinkListItem(item) : chain.liftListItem(item)).run();
  }

  void mark(String name) => menu.editor.chain().focus().toggleMark(name).run();

  void insert(CommandItem item) {
    final editor = menu.editor;
    final selection = editor.state.selection;
    final resolved = selection.resolvedFrom;
    if (selection is pm.NodeSelection || resolved.parent.type.name == 'detailsSummary') {
      final position = selection is pm.NodeSelection ? selection.to : resolved.after() + 1;
      final transaction = editor.state.transaction.insert(position, editor.state.schema.nodeType('paragraph').create());
      editor.dispatch(transaction.setSelection(pm.TextSelection.create(transaction.doc, position + 1)));
    } else if (!(resolved.parent.isTextblock && resolved.parent.content.size == 0)) {
      final end = resolved.end();
      final transaction = editor.state.transaction.split(end);
      editor.dispatch(transaction.setSelection(pm.TextSelection.create(transaction.doc, end + 2)));
    }
    final position = editor.state.selection.from;
    enter(ToolbarMode.main);
    item.command(editor, (from: position, to: position));
  }

  void turnInto(CommandItem item) {
    if (item.isActive?.call(menu.editor) ?? false) return;
    item.command(menu.editor, null);
    setState(() {});
  }

  void color(ColorToken token, bool background) {
    final chain = menu.editor.chain().focus();
    (background ? chain.setHighlight(token) : chain.setTextColor(token)).run();
    setState(() {});
  }

  Widget button(String name, FotionIconData icon, VoidCallback onTap, {required LabelKey label, bool active = false, String? text, bool enabled = true}) {
    final theme = FotionTheme.of(context);
    final color = !enabled ? theme.textTertiary : (active ? FotionThemeData.accent : theme.text);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: active,
      label: menu.labels[label],
      excludeSemantics: true,
      child: PointerTap(
        key: FotionKeys.toolbarButton(name),
        onTap: enabled ? onTap : () {},
        child: Container(
          width: 44,
          height: 38,
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(color: active && text == null ? theme.hover : null, borderRadius: BorderRadius.circular(19)),
          child: Center(
            child: text != null
                ? Text(
                    text,
                    style: TextStyle(color: color, fontSize: 19, fontWeight: FontWeight.w500, height: 1),
                  )
                : IconTheme(
                    data: IconThemeData(color: color),
                    child: FotionIcon(icon, size: 22, strokeWidth: 1.75),
                  ),
          ),
        ),
      ),
    );
  }

  bool get formatting {
    final selection = menu.editor.state.selection;
    return mode == ToolbarMode.main && selection is pm.TextSelection && !selection.empty && !(keptSelection?.eq(selection) ?? false);
  }

  List<Widget> row() {
    final editor = menu.editor;
    final list = listItem != null;
    return switch (formatting ? ToolbarMode.format : mode) {
      ToolbarMode.main || ToolbarMode.insert => [
        if (list) ...[
          button('outdent', FotionIcons.outdent, () => indent(false), enabled: nestedItem, label: LabelKey.outdent),
          button('indent', FotionIcons.indent, () => indent(true), enabled: editor.can().sinkListItem(listItem!).run(), label: LabelKey.indent),
          button('moveUp', FotionIcons.arrowUp, () => editor.chain().focus().moveBlockUp().run(), label: LabelKey.moveUp),
          button('moveDown', FotionIcons.arrowDown, () => editor.chain().focus().moveBlockDown().run(), label: LabelKey.moveDown),
        ],
        if (menu.commands.isNotEmpty) button('slash', FotionIcons.plus, () => switchTo(ToolbarMode.insert), active: mode == ToolbarMode.insert, label: LabelKey.insertBlock),
        button('format', FotionIcons.text, () => enter(ToolbarMode.format), text: 'Aa', label: LabelKey.formatText),
        if (Mentions.hasAtMention(editor.extensions)) button(
          'mention',
          FotionIcons.plus,
          () {
            if (panelArea) enter(ToolbarMode.main);
            type('@');
          },
          text: '@',
          label: LabelKey.mention,
        ),
        button('blockActions', FotionIcons.more, () => enter(ToolbarMode.block), label: LabelKey.blockActions),
        button('undo', FotionIcons.undo, editor.undo, label: LabelKey.undo),
        button('redo', FotionIcons.redo, editor.redo, label: LabelKey.redo),
      ],
      ToolbarMode.format || ToolbarMode.color => [
        button('back', FotionIcons.chevronsLeft, () => formatting ? setState(() => keptSelection = editor.state.selection) : enter(ToolbarMode.main), label: LabelKey.back),
        button('color', FotionIcons.palette, () => enter(mode == ToolbarMode.color ? ToolbarMode.format : ToolbarMode.color), active: mode == ToolbarMode.color, text: 'A', label: LabelKey.color),
        button('bold', FotionIcons.bold, () => mark('bold'), active: editor.isActive('bold'), label: LabelKey.bold),
        button('italic', FotionIcons.italic, () => mark('italic'), active: editor.isActive('italic'), label: LabelKey.italic),
        button('underline', FotionIcons.underline, () => mark('underline'), active: editor.isActive('underline'), label: LabelKey.underline),
        button('strike', FotionIcons.strike, () => mark('strike'), active: editor.isActive('strike'), label: LabelKey.strike),
        button('link', FotionIcons.link, () => setState(() => panel = panel == ToolbarPanel.link ? null : ToolbarPanel.link), active: editor.isActive('link'), label: LabelKey.link),
        button('code', FotionIcons.code, () => mark('code'), active: editor.isActive('code'), label: LabelKey.code),
      ],
      ToolbarMode.block => [
        button('back', FotionIcons.chevronsLeft, () => enter(ToolbarMode.main), label: LabelKey.back),
        button('delete', FotionIcons.trash, () => editor.chain().focus().deleteBlock().run(), label: LabelKey.deleteBlock),
        button('outdent', FotionIcons.outdent, () => indent(false), enabled: list, label: LabelKey.outdent),
        button('indent', FotionIcons.indent, () => indent(true), enabled: list, label: LabelKey.indent),
        button('moveUp', FotionIcons.arrowUp, () => editor.chain().focus().moveBlockUp().run(), label: LabelKey.moveUp),
        button('moveDown', FotionIcons.arrowDown, () => editor.chain().focus().moveBlockDown().run(), label: LabelKey.moveDown),
        button('duplicate', FotionIcons.copy, () => editor.chain().focus().duplicateBlock().run(), label: LabelKey.duplicateBlock),
        button('more', FotionIcons.more, () => widget.onBlockActions?.call(), label: LabelKey.moreActions),
      ],
    };
  }

  Widget card({required Key key, required Widget leading, required String title, required VoidCallback onTap, bool active = false}) {
    final theme = FotionTheme.of(context);
    return PointerTap(
      key: key,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: active ? theme.accentSoft : (theme.isDark ? theme.background : theme.codeBackground),
          border: Border.all(color: active ? FotionThemeData.accent : const Color(0x00000000)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox(width: 30, child: leading),
            const SizedBox(width: 10),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(title, maxLines: 1, softWrap: false, style: TextStyle(color: theme.text, fontSize: 15, height: 1.2)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget grid(List<Widget> cards) {
    final rows = <Widget>[];
    for (var index = 0; index < cards.length; index += 2) {
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[index]),
                const SizedBox(width: 10),
                Expanded(child: index + 1 < cards.length ? cards[index + 1] : const SizedBox.shrink()),
              ],
            ),
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget section(String title, List<Widget> cards) {
    final theme = FotionTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
          child: Text(title, style: TextStyle(color: theme.textSecondary, fontSize: 14)),
        ),
        grid(cards),
      ],
    );
  }

  Widget icon(Object? value) {
    final theme = FotionTheme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: MenuIcons.of(value, size: 22, color: theme.textSecondary),
    );
  }

  List<Widget> panelContent() {
    final editor = menu.editor;
    final theme = FotionTheme.of(context);
    switch (mode) {
      case ToolbarMode.insert:
        final visible = [
          for (final item in menu.commands)
            if (item.visible?.call(editor) ?? true) item,
        ];
        return [
          for (final group in CommandRegistry.group(visible))
            section(group.name, [for (final item in group.items) card(key: FotionKeys.insertItem(item.id), leading: icon(item.icon), title: item.title, onTap: () => insert(item))]),
        ];
      case ToolbarMode.format:
        return [
          section(menu.labels[LabelKey.turnInto], [
            for (final item in menu.turnIntoItems)
              card(key: FotionKeys.command(item.id), leading: icon(item.icon), title: item.title, onTap: () => turnInto(item), active: item.id != 'text' && (item.isActive?.call(editor) ?? false)),
          ]),
        ];
      case ToolbarMode.color:
        Widget swatch(ColorToken token, bool background) => Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background ? theme.backgroundColor(token) : null,
              border: Border.all(color: theme.border),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              'A',
              style: TextStyle(color: background ? theme.text : theme.textColor(token), fontWeight: FontWeight.w600, fontSize: 14),
            ),
          ),
        );
        return [
          section(menu.labels[LabelKey.textColor], [
            for (final token in menu.textColors)
              card(key: FotionKeys.colorOption('text', token.value), leading: swatch(token, false), title: MenuContext.colorLabel(menu.labels, token), onTap: () => color(token, false)),
          ]),
          section(menu.labels[LabelKey.backgroundColor], [
            for (final token in menu.highlightColors)
              card(key: FotionKeys.colorOption('background', token.value), leading: swatch(token, true), title: MenuContext.colorLabel(menu.labels, token), onTap: () => color(token, true)),
          ]),
        ];
      default:
        return const [];
    }
  }

  Widget dockedMention(({SuggestionController<MentionItem> controller, MentionOptions? options}) mention) {
    final extent = KeyboardToolbar.mentionHeight + KeyboardToolbar.margin * 2 + view.keyboardInset.value;
    if (view.accessoryExtent.value != extent) SchedulerBinding.instance.addPostFrameCallback((duration) => view.accessoryExtent.value = extent);
    return Padding(
      padding: const EdgeInsets.all(KeyboardToolbar.margin),
      child: SizedBox(
        height: KeyboardToolbar.mentionHeight,
        child: MentionMenuView(menu: menu, controller: mention.controller, options: mention.options, dockedHeight: KeyboardToolbar.mentionHeight),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mention = Mentions.active(menu.editor);
    if (mention != null) return dockedMention(mention);
    final extent = reservedExtent;
    if (view.accessoryExtent.value != extent) SchedulerBinding.instance.addPostFrameCallback((duration) => view.accessoryExtent.value = extent);
    final theme = FotionTheme.of(context);
    final inset = view.keyboardInset.value;
    if (inset > 120 && !view.keyboardSuppressed.value) keyboardHeight = inset;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final closing = panelArea;
    if (menu.editor.state.selection.empty) keptSelection = null;
    return DecoratedBox(
      decoration: panelArea
          ? BoxDecoration(
              color: theme.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              boxShadow: [BoxShadow(color: Color.fromRGBO(15, 15, 15, theme.isDark ? 0.4 : 0.1), offset: const Offset(0, -2), blurRadius: 20)],
            )
          : const BoxDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(KeyboardToolbar.margin),
            child: Container(
              key: FotionKeys.mobileToolbar,
              height: KeyboardToolbar.barHeight,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: theme.isDark ? const Color(0xFF2A2A2A) : theme.surface,
                borderRadius: BorderRadius.circular(KeyboardToolbar.barHeight / 2),
                border: Border.all(color: theme.border),
                boxShadow: panelArea
                    ? null
                    : [
                        BoxShadow(color: Color.fromRGBO(15, 15, 15, theme.isDark ? 0.3 : 0.06), offset: const Offset(0, 1), blurRadius: 3),
                        BoxShadow(color: Color.fromRGBO(15, 15, 15, theme.isDark ? 0.35 : 0.08), offset: const Offset(0, 6), blurRadius: 16),
                      ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Row(key: barKey, children: row()),
                    ),
                  ),
                  Container(width: 1, height: 28, color: theme.divider),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: closing
                        ? button('closePanel', FotionIcons.closeCircle, () => enter(ToolbarMode.main), label: LabelKey.close)
                        : button('hideKeyboard', FotionIcons.keyboardHide, view.focusNode.unfocus, label: LabelKey.hideKeyboard),
                  ),
                ],
              ),
            ),
          ),
          if (panelArea)
            SizedBox(
              key: FotionKeys.toolbarPanel,
              height: panelHeight,
              child: ListView(padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomPadding), children: panelContent()),
            ),
          if (panel == ToolbarPanel.link)
            FloatingPortal(
              anchor: () => barRect,
              pinned: true,
              placement: FloatingPlacement.topStart,
              offset: 8,
              builder: (context) => LinkPanel(menu: menu, onClose: close),
            ),
        ],
      ),
    );
  }
}

class ContextMenu extends StatelessWidget {
  final MenuContext menu;

  const ContextMenu({super.key, required this.menu});

  Widget action(String name, String label, VoidCallback onTap, FotionThemeData theme) {
    return PointerTap(
      key: FotionKeys.contextAction(name),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Text(label, style: TextStyle(color: theme.text)),
      ),
    );
  }

  void copy() {
    if (menu.view.keyboard.copy()) menu.view.contextMenu.value = false;
  }

  void cut() {
    final keyboard = menu.view.keyboard;
    if (!keyboard.copy()) return;
    if (!keyboard.runKey('Backspace')) menu.editor.dispatch(menu.editor.state.transaction.deleteSelection());
  }

  void selectWord() {
    final caret = menu.view.coordsAtPos(menu.editor.state.selection.head);
    if (caret != null) menu.view.gestures.select(caret.center, 2);
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final labels = menu.labels;
    final keyboard = menu.view.keyboard;
    return MenuSurface(
      key: FotionKeys.contextMenu,
      minimumWidth: 0,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Wrap(
        children: [
          if (menu.editor.editable && !menu.editor.state.selection.empty) action('cut', labels[LabelKey.cut], cut, theme),
          if (!menu.editor.state.selection.empty) action('copy', labels[LabelKey.copy], copy, theme),
          if (menu.editor.editable) action('paste', labels[LabelKey.paste], keyboard.paste, theme),
          if (menu.editor.state.selection.empty && Behavior.canSelectParagraph(menu.editor.state.selection)) action('select', labels[LabelKey.select], selectWord, theme),
          if (Behavior.canSelectParagraph(menu.editor.state.selection))
            action('selectParagraph', labels[LabelKey.selectParagraph], () => Behavior.selectParagraph(menu.editor), theme),
          action('selectAll', labels[LabelKey.selectAll], () => Behavior.selectBlocks(menu.editor), theme),
        ],
      ),
    );
  }
}
