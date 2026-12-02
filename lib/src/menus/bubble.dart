import 'package:flutter/widgets.dart';

import '../commands/registry.dart';
import '../extensions/links.dart';
import '../i18n/labels.dart';
import '../state/state.dart' as pm;
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/icons.dart';
import '../view/keys.dart';
import 'context.dart';
import 'floating.dart';
import 'input.dart';

enum BubblePanel { turnInto, link, color }

class BubbleRules {
  static bool shows(MenuContext menu) {
    final editor = menu.editor;
    final state = editor.state;
    final selection = state.selection;
    if (!editor.editable || selection.empty || selection is pm.NodeSelection || menu.mobile) return false;
    if (editor.isActive('codeBlock')) return false;
    return state.doc.textBetween(selection.from, selection.to, ' ').trim().isNotEmpty || editor.isActive('link');
  }

  static String turnIntoTitle(MenuContext menu) {
    final active = [
      for (final item in menu.turnIntoItems)
        if (item.id != 'text' && (item.isActive?.call(menu.editor) ?? false)) item,
    ];
    if (active.isEmpty) return menu.labels[LabelKey.blockText];
    return active.length == 1 ? active.first.title : menu.labels[LabelKey.multiple];
  }
}

class BubbleButton extends StatelessWidget {
  final Widget child;
  final bool active;
  final String? label;
  final VoidCallback onTap;

  const BubbleButton({super.key, required this.child, required this.onTap, this.active = false, this.label});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: PointerTap(
        onTap: onTap,
        child: Container(
          height: 32,
          constraints: const BoxConstraints(minWidth: 32),
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.center,
          child: IconTheme(
            data: IconThemeData(color: active ? FotionThemeData.accent : theme.text),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: active ? FotionThemeData.accent : theme.text, fontSize: 14),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class BubbleMenu extends StatefulWidget {
  final MenuContext menu;
  final bool compact;

  const BubbleMenu({super.key, required this.menu, this.compact = false});

  @override
  BubbleMenuState createState() => BubbleMenuState();
}

class BubbleMenuState extends State<BubbleMenu> {
  static const List<(String, FotionIconData, LabelKey)> marks = [
    ('bold', FotionIcons.bold, LabelKey.bold),
    ('italic', FotionIcons.italic, LabelKey.italic),
    ('underline', FotionIcons.underline, LabelKey.underline),
    ('strike', FotionIcons.strike, LabelKey.strike),
    ('code', FotionIcons.code, LabelKey.code),
  ];

  final GlobalKey barKey = GlobalKey();
  BubblePanel? panel;
  int? selectionFrom;
  int? selectionTo;

  MenuContext get menu => widget.menu;

  @override
  void initState() {
    super.initState();
    menu.view.keyHandlers.add(handleKey);
    rememberSelection();
  }

  @override
  void dispose() {
    menu.view.keyHandlers.remove(handleKey);
    super.dispose();
  }

  void rememberSelection() {
    final selection = menu.editor.state.selection;
    selectionFrom = selection.from;
    selectionTo = selection.to;
  }

  @override
  void didUpdateWidget(BubbleMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selection = menu.editor.state.selection;
    if (selection.from != selectionFrom || selection.to != selectionTo) {
      panel = null;
      rememberSelection();
    }
  }

  bool handleKey(pm.EditorKeyEvent event) {
    if (event.key != 'Escape' || panel == null) return false;
    setState(() => panel = null);
    return true;
  }

  void toggle(BubblePanel next) => setState(() => panel = panel == next ? null : next);

  void openLink() => setState(() => panel = BubblePanel.link);

  void close() {
    if (mounted) setState(() => panel = null);
  }

  Rect? get barRect {
    final box = barKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize || !box.attached ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  void toggleMark(String name) => menu.editor.chain().focus().toggleMark(name).run();

  Widget divider(FotionThemeData theme) => Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 2), color: theme.divider);

  Widget panelWidget() {
    return switch (panel!) {
      BubblePanel.turnInto => TurnIntoPanel(menu: menu, onClose: close),
      BubblePanel.link => LinkPanel(menu: menu, onClose: close),
      BubblePanel.color => ColorPanel(menu: menu, onClose: close),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final labels = menu.labels;
    final editor = menu.editor;
    final showTurnInto = menu.turnIntoItems.isNotEmpty && !widget.compact;
    final bar = MenuSurface(
      key: FotionKeys.bubbleMenu,
      minimumWidth: 0,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        key: barKey,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showTurnInto) ...[
            BubbleButton(
              key: FotionKeys.bubbleButton('turnInto'),
              onTap: () => toggle(BubblePanel.turnInto),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Text(BubbleRules.turnIntoTitle(menu)), const SizedBox(width: 4), const FotionIcon(FotionIcons.chevronDown, size: 12)]),
            ),
            divider(theme),
          ],
          BubbleButton(
            key: FotionKeys.bubbleButton('link'),
            active: editor.isActive('link'),
            onTap: () => toggle(BubblePanel.link),
            child: Row(mainAxisSize: MainAxisSize.min, children: [const FotionIcon(FotionIcons.link, size: 14), const SizedBox(width: 4), Text(labels[LabelKey.link])]),
          ),
          divider(theme),
          for (final (name, icon, label) in marks)
            BubbleButton(key: FotionKeys.bubbleButton(name), label: labels[label], active: editor.isActive(name), onTap: () => toggleMark(name), child: FotionIcon(icon, size: 15)),
          divider(theme),
          BubbleButton(
            key: FotionKeys.bubbleButton('color'),
            label: labels[LabelKey.color],
            onTap: () => toggle(BubblePanel.color),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'A',
                  style: TextStyle(fontWeight: FontWeight.w600, decoration: TextDecoration.underline),
                ),
                SizedBox(width: 2),
                FotionIcon(FotionIcons.chevronDown, size: 12),
              ],
            ),
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bar,
        if (panel != null) FloatingPortal(anchor: () => barRect, placement: FloatingPlacement.bottomStart, offset: 4, builder: (context) => panelWidget()),
      ],
    );
  }
}

class TurnIntoPanel extends StatelessWidget {
  final MenuContext menu;
  final VoidCallback onClose;

  const TurnIntoPanel({super.key, required this.menu, required this.onClose});

  void run(CommandItem item) {
    item.command(menu.editor, null);
    onClose();
  }

  @override
  Widget build(BuildContext context) {
    return MenuSurface(
      key: FotionKeys.turnIntoPanel,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MenuGroupTitle(menu.labels[LabelKey.turnInto]),
            for (final item in menu.turnIntoItems)
              MenuItem(key: FotionKeys.command(item.id), title: item.title, leading: MenuIcons.of(item.icon, size: 14), selected: item.isActive?.call(menu.editor) ?? false, onTap: () => run(item)),
          ],
        ),
      ),
    );
  }
}

class LinkPanel extends StatefulWidget {
  final MenuContext menu;
  final VoidCallback onClose;

  const LinkPanel({super.key, required this.menu, required this.onClose});

  @override
  LinkPanelState createState() => LinkPanelState();
}

class LinkPanelState extends State<LinkPanel> {
  late final TextEditingController text = TextEditingController(text: '${widget.menu.editor.getAttributes('link')['href'] ?? ''}');

  MenuContext get menu => widget.menu;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  void finish() {
    widget.onClose();
    menu.refocus();
  }

  void apply() {
    final value = LinkSupport.normalizeUrl(text.text);
    final chain = menu.editor.chain().focus().extendMarkRange('link');
    (value.isEmpty ? chain.unsetLink() : chain.setLink(value)).run();
    finish();
  }

  void remove() {
    menu.editor.chain().focus().extendMarkRange('link').unsetLink().run();
    finish();
  }

  void open() {
    final value = LinkSupport.normalizeUrl(text.text);
    if (value.isNotEmpty) menu.services.launcher(value);
  }

  KeyEventResult key(KeyEvent event) {
    if (!MenuKeys.isEscape(event)) return KeyEventResult.ignored;
    finish();
    return KeyEventResult.handled;
  }

  Widget iconButton(Key key, FotionIconData icon, VoidCallback onTap, Color color) {
    return PointerTap(
      key: key,
      onTap: onTap,
      child: SizedBox.square(
        dimension: 28,
        child: Center(child: FotionIcon(icon, size: 14, color: color)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final active = menu.editor.isActive('link');
    return MenuSurface(
      key: FotionKeys.linkPopover,
      minimumWidth: 0,
      padding: const EdgeInsets.all(6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 220,
            child: MenuInput(
              key: FotionKeys.linkInput,
              controller: text,
              placeholder: menu.labels[LabelKey.linkPlaceholder],
              autofocus: true,
              selectAll: true,
              onSubmitted: (value) => apply(),
              onKey: key,
            ),
          ),
          iconButton(FotionKeys.linkApply, FotionIcons.check, apply, theme.text),
          if (active) iconButton(FotionKeys.linkOpen, FotionIcons.externalLink, open, theme.text),
          if (active) iconButton(FotionKeys.linkRemove, FotionIcons.trash, remove, FotionThemeData.danger),
        ],
      ),
    );
  }
}

class TokenSwatch extends StatelessWidget {
  final ColorToken token;
  final bool background;

  const TokenSwatch({super.key, required this.token, required this.background});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background ? theme.backgroundColor(token) : null,
        border: Border.all(color: theme.border),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'A',
        style: TextStyle(color: background ? theme.text : theme.textColor(token), fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );
  }
}

class ColorPanel extends StatelessWidget {
  final MenuContext menu;
  final VoidCallback onClose;

  const ColorPanel({super.key, required this.menu, required this.onClose});

  ColorToken active(String mark) => ColorToken.parse(menu.editor.getAttributes(mark)['color']) ?? ColorToken.defaultColor;

  void apply(bool background, ColorToken token) {
    final chain = menu.editor.chain().focus();
    (background ? chain.setHighlight(token) : chain.setTextColor(token)).run();
    onClose();
  }

  Widget option(ColorToken token, bool background, ColorToken current) {
    return MenuItem(
      key: FotionKeys.colorOption(background ? 'background' : 'text', token.value),
      title: MenuContext.colorLabel(menu.labels, token),
      leading: TokenSwatch(token: token, background: background),
      trailing: [if (current == token) const FotionIcon(FotionIcons.check, size: 14)],
      onTap: () => apply(background, token),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = active('textColor');
    final highlight = active('highlight');
    return MenuSurface(
      key: FotionKeys.colorPicker,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MenuGroupTitle(menu.labels[LabelKey.textColor]),
            for (final token in menu.textColors) option(token, false, text),
            MenuGroupTitle(menu.labels[LabelKey.backgroundColor]),
            for (final token in menu.highlightColors) option(token, true, highlight),
          ],
        ),
      ),
    );
  }
}
