import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../blocks/definition.dart';
import '../commands/registry.dart';
import '../extensions/block_move.dart';
import '../i18n/labels.dart';
import '../model/model.dart';
import '../state/state.dart' as pm;
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/editor_view.dart';
import '../view/icons.dart';
import '../view/keys.dart';
import 'bubble.dart';
import 'context.dart';
import 'floating.dart';
import 'input.dart';

class BlockTarget {
  final int position;
  final Node node;

  const BlockTarget(this.position, this.node);

  BlockTarget? current(MenuContext menu) {
    final document = menu.editor.state.doc;
    if (position >= document.content.size) return null;
    final node = document.nodeAt(position);
    return node == null ? null : BlockTarget(position, node);
  }
}

class BlockHandleRules {
  static const double width = 47;

  static bool visible(MenuContext menu, Node node) {
    final storage = BlockMove.isFixed(menu.editor, node);
    if (storage) return false;
    final definition = FotionBlock.of(node.type);
    return definition == null || (definition.placement == BlockPlacement.flow && definition.draggable);
  }

  static double lineCenter(EditorViewState view, HoveredBlock block) {
    final node = block.node;
    var textPosition = node.isTextblock ? block.position + 1 : -1;
    if (textPosition < 0) {
      node.descendants((child, offset, parent, index) {
        if (textPosition < 0 && child.isTextblock) textPosition = block.position + offset + 2;
        return textPosition < 0;
      });
    }
    if (textPosition < 0) return block.rect.height <= 48 ? block.rect.height / 2 : 15;
    final caret = view.coordsAtPos(textPosition);
    if (caret == null) return 15;
    return (caret.center.dy - block.rect.top).roundToDouble().clamp(12, double.infinity);
  }

  static void addBlock(MenuContext menu, BlockTarget target, {required bool above}) {
    final editor = menu.editor;
    final current = target.current(menu);
    if (current == null) return;
    final node = current.node;
    final empty = node.isTextblock && node.content.size == 0;
    final transaction = editor.state.transaction;
    if (empty && !above) {
      transaction.insertText('/', current.position + 1);
      transaction.setSelection(pm.TextSelection.create(transaction.doc, current.position + 2));
    } else {
      final position = above ? current.position : current.position + node.nodeSize;
      transaction.insert(position, editor.schema.nodes['paragraph']!.create(null, editor.schema.text('/')));
      transaction.setSelection(pm.TextSelection.create(transaction.doc, position + 2));
    }
    editor.dispatch(transaction.scrollIntoView());
    menu.refocus();
  }
}

class HandleButton extends StatelessWidget {
  final double width;
  final FotionIconData icon;
  final bool active;

  const HandleButton({super.key, required this.icon, this.width = 24, this.active = false});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return Container(
      width: width,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: active ? theme.hover : null, borderRadius: BorderRadius.circular(4)),
      child: FotionIcon(icon, size: 16, color: active ? theme.textSecondary : theme.textTertiary),
    );
  }
}

class BlockHandle extends StatefulWidget {
  final MenuContext menu;
  final HoveredBlock block;
  final double lineCenter;
  final bool menuOpen;
  final VoidCallback onGripTap;
  final ValueChanged<bool> onHover;

  const BlockHandle({super.key, required this.menu, required this.block, required this.lineCenter, required this.menuOpen, required this.onGripTap, required this.onHover});

  @override
  BlockHandleState createState() => BlockHandleState();
}

class BlockHandleState extends State<BlockHandle> {
  Offset? origin;
  bool dragging = false;

  EditorViewState get view => widget.menu.view;

  void down(PointerDownEvent event) {
    origin = event.position;
    dragging = false;
  }

  void move(PointerMoveEvent event) {
    final start = origin;
    if (start == null) return;
    if (!dragging && (event.position - start).distance > 4) dragging = view.startBlockDrag(widget.block.position);
    if (dragging) view.updateBlockDrag(event.position);
  }

  void up(PointerUpEvent event) {
    final wasDragging = dragging;
    origin = null;
    dragging = false;
    if (wasDragging) {
      view.endBlockDrag(event.position);
    } else {
      widget.onGripTap();
    }
  }

  void cancel(PointerCancelEvent event) {
    if (dragging) view.cancelBlockDrag();
    origin = null;
    dragging = false;
  }

  @override
  Widget build(BuildContext context) {
    final target = BlockTarget(widget.block.position, widget.block.node);
    return MouseRegion(
      key: FotionKeys.blockHandle,
      onEnter: (event) => widget.onHover(true),
      onExit: (event) => widget.onHover(false),
      child: Container(
        height: widget.lineCenter * 2,
        padding: const EdgeInsets.only(right: 4),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HoverTooltip(
              message: widget.menu.labels[LabelKey.addBlock],
              child: Semantics(
                button: true,
                label: widget.menu.labels[LabelKey.addBlock],
                child: PointerTap(
                  key: FotionKeys.handleAdd,
                  onTap: () => BlockHandleRules.addBlock(widget.menu, target, above: HardwareKeyboard.instance.isAltPressed),
                  child: const HandleButton(icon: FotionIcons.plus),
                ),
              ),
            ),
            const SizedBox(width: 1),
            HoverTooltip(
              message: widget.menu.labels[LabelKey.dragBlock],
              child: Semantics(
                button: true,
                label: widget.menu.labels[LabelKey.dragBlock],
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Listener(
                    key: FotionKeys.handleGrip,
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: down,
                    onPointerMove: move,
                    onPointerUp: up,
                    onPointerCancel: cancel,
                    child: HandleButton(icon: FotionIcons.grip, width: 18, active: widget.menuOpen),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum BlockSubmenu { turnInto, color }

class BlockAction {
  final String id;
  final String label;
  final Object? icon;
  final String? shortcut;
  final BlockSubmenu? submenu;
  final bool danger;
  final int section;
  final VoidCallback? run;

  const BlockAction({required this.id, required this.label, required this.section, this.icon, this.shortcut, this.submenu, this.danger = false, this.run});
}

class BlockMenu extends StatefulWidget {
  final MenuContext menu;
  final BlockTarget target;
  final VoidCallback onClose;

  const BlockMenu({super.key, required this.menu, required this.target, required this.onClose});

  static const Set<String> wrapperTypes = {'bulletList', 'orderedList', 'taskList', 'listItem', 'taskItem', 'blockquote', 'callout', 'details'};

  static const Map<String, LabelKey> titles = {
    'paragraph': LabelKey.blockText,
    'bulletList': LabelKey.blockBulletList,
    'orderedList': LabelKey.blockOrderedList,
    'taskList': LabelKey.blockTaskList,
    'taskItem': LabelKey.blockTaskList,
    'details': LabelKey.blockToggle,
    'blockquote': LabelKey.blockQuote,
    'callout': LabelKey.blockCallout,
    'codeBlock': LabelKey.blockCode,
    'horizontalRule': LabelKey.blockDivider,
    'image': LabelKey.blockImage,
    'video': LabelKey.blockVideo,
    'file': LabelKey.blockFile,
    'youtube': LabelKey.blockYoutube,
  };

  @override
  BlockMenuState createState() => BlockMenuState();
}

class BlockMenuState extends State<BlockMenu> {
  final TextEditingController query = TextEditingController();
  final Map<String, GlobalKey> rowKeys = {};
  int activeIndex = 0;
  BlockSubmenu? submenu;
  String? submenuAction;

  MenuContext get menu => widget.menu;

  FotionLabels get labels => menu.labels;

  Node get node => widget.target.node;

  FotionBlock? get definition => FotionBlock.of(node.type);

  bool get canTurnInto => node.isTextblock || BlockMenu.wrapperTypes.contains(node.type.name);

  bool get hasText => node.textContent.isNotEmpty;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  String get blockTitle {
    final name = node.type.name;
    if (name == 'heading') return labels[LabelKey.values.byName('blockHeading${node.attrs['level'] ?? 1}')];
    if (name == 'listItem') {
      final parent = menu.editor.state.doc.resolve(widget.target.position).parent;
      return labels[parent.type.name == 'orderedList' ? LabelKey.blockOrderedList : LabelKey.blockBulletList];
    }
    final key = BlockMenu.titles[name];
    if (key != null) return labels[key];
    return definition?.slash?.title.resolve(menu.locale) ?? name;
  }

  List<BlockAction> get actions {
    final modifier = menu.apple ? '⌘' : 'Ctrl+';
    final alt = menu.apple ? '⌥⇧' : 'Alt+Shift+';
    return [
      if (canTurnInto) BlockAction(id: 'turnInto', label: labels[LabelKey.turnInto], icon: FotionIcons.turnInto, submenu: BlockSubmenu.turnInto, section: 0),
      if (hasText || node.type.name == 'callout') BlockAction(id: 'color', label: labels[LabelKey.blockColor], icon: FotionIcons.palette, submenu: BlockSubmenu.color, section: 0),
      BlockAction(id: 'duplicate', label: labels[LabelKey.duplicateBlock], icon: FotionIcons.copy, shortcut: '${modifier}D', section: 1, run: duplicate),
      BlockAction(id: 'moveUp', label: labels[LabelKey.moveUp], icon: FotionIcons.arrowUp, shortcut: '$alt↑', section: 1, run: () => move(MoveDirection.up)),
      BlockAction(id: 'moveDown', label: labels[LabelKey.moveDown], icon: FotionIcons.arrowDown, shortcut: '$alt↓', section: 1, run: () => move(MoveDirection.down)),
      BlockAction(id: 'delete', label: labels[LabelKey.deleteBlock], icon: FotionIcons.trash, shortcut: 'Del', danger: true, section: 1, run: remove),
      for (final action in definition?.menu ?? const <BlockMenuAction>[])
        BlockAction(id: action.id, label: action.label.resolve(menu.locale), icon: action.icon, section: 2, run: () => custom(action)),
    ];
  }

  List<BlockAction> get results {
    final needle = query.text.trim().toLowerCase();
    final all = actions;
    if (needle.isEmpty) return all;
    return [
      for (final action in all)
        if (action.submenu == null && action.label.toLowerCase().contains(needle)) action,
      if (canTurnInto)
        for (final item in menu.turnIntoItems)
          if (item.title.toLowerCase().contains(needle) || item.keywords.any((keyword) => keyword.toLowerCase().contains(needle)))
            BlockAction(id: 'turnInto:${item.id}', label: '${labels[LabelKey.turnInto]}: ${item.title}', icon: item.icon, section: 0, run: () => turnInto(item)),
    ];
  }

  BlockTarget? get current => widget.target.current(menu);

  void close() {
    widget.onClose();
    menu.refocus();
  }

  bool selectBlock() {
    final target = current;
    if (target == null) return false;
    menu.select(pm.NodeSelection.create(menu.editor.state.doc, target.position));
    return true;
  }

  void duplicate() {
    if (selectBlock()) menu.editor.chain().focus().duplicateBlock().run();
    close();
  }

  void move(MoveDirection direction) {
    if (selectBlock()) {
      final chain = menu.editor.chain().focus();
      (direction == MoveDirection.up ? chain.moveBlockUp() : chain.moveBlockDown()).run();
    }
    close();
  }

  void remove() {
    final target = current;
    if (target != null) menu.editor.chain().focus().deleteRange(target.position, target.position + target.node.nodeSize).run();
    close();
  }

  void placeCursorInside(BlockTarget target) {
    var inside = target.position + 1;
    var found = false;
    menu.editor.state.doc.nodesBetween(target.position, target.position + target.node.nodeSize, (child, position, parent, index) {
      if (!found && child.isTextblock) {
        inside = position + 1;
        found = true;
      }
      return !found;
    });
    menu.select(pm.TextSelection.create(menu.editor.state.doc, inside));
  }

  void turnInto(CommandItem item) {
    final target = current;
    if (target != null) {
      placeCursorInside(target);
      item.command(menu.editor, null);
    }
    close();
  }

  pm.Selection textOf(BlockTarget target) {
    final document = menu.editor.state.doc;
    return pm.TextSelection.between(document.resolve(target.position + 1), document.resolve(target.position + target.node.nodeSize - 1));
  }

  void setTextColor(ColorToken token) {
    final target = current;
    if (target == null) return close();
    final text = textOf(target);
    menu.editor.chain().focus().setTextSelection(text.from, text.to).setTextColor(token).run();
    close();
  }

  void setBackground(ColorToken token) {
    final target = current;
    if (target != null) {
      if (target.node.type.name == 'callout') {
        menu.editor.chain().focus().command((transaction) {
          transaction.setNodeMarkup(target.position, null, {...target.node.attrs, 'color': token.value});
          return true;
        }).run();
      } else {
        final text = textOf(target);
        menu.editor.chain().focus().setTextSelection(text.from, text.to).setHighlight(token).run();
      }
    }
    close();
  }

  void custom(BlockMenuAction action) {
    final target = current;
    if (target != null) action.run(BlockMenuContext(menu.editor, target.node, target.position));
    close();
  }

  void openSubmenu(BlockAction action) => setState(() {
    submenu = action.submenu;
    submenuAction = action.submenu == null ? null : action.id;
  });

  void run(BlockAction action) {
    if (action.submenu != null) {
      openSubmenu(action);
      return;
    }
    action.run?.call();
  }

  void scrollToActive() {
    WidgetsBinding.instance.addPostFrameCallback((duration) {
      final list = results;
      if (activeIndex >= list.length) return;
      final context = rowKeys[list[activeIndex].id]?.currentContext;
      if (context != null && context.mounted) Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    });
  }

  KeyEventResult key(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final list = results;
    final keyboard = event.logicalKey;
    if (keyboard == LogicalKeyboardKey.arrowDown || keyboard == LogicalKeyboardKey.arrowUp) {
      if (list.isNotEmpty) {
        setState(() {
          activeIndex = (activeIndex + (keyboard == LogicalKeyboardKey.arrowDown ? 1 : -1) + list.length) % list.length;
          submenu = null;
        });
        scrollToActive();
      }
      return KeyEventResult.handled;
    }
    if (keyboard == LogicalKeyboardKey.enter || keyboard == LogicalKeyboardKey.numpadEnter) {
      if (activeIndex < list.length) run(list[activeIndex]);
      return KeyEventResult.handled;
    }
    if (keyboard == LogicalKeyboardKey.arrowRight && activeIndex < list.length && list[activeIndex].submenu != null) {
      openSubmenu(list[activeIndex]);
      return KeyEventResult.handled;
    }
    if (keyboard == LogicalKeyboardKey.arrowLeft && submenu != null) {
      setState(() => submenu = null);
      return KeyEventResult.handled;
    }
    if (keyboard == LogicalKeyboardKey.escape) {
      if (submenu != null) {
        setState(() => submenu = null);
      } else {
        close();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Rect? rowRect(String id) {
    final box = rowKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.attached || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  Widget submenuWidget() {
    if (submenu == BlockSubmenu.turnInto) {
      return MenuSurface(
        key: FotionKeys.blockSubmenu,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in menu.turnIntoItems)
                MenuItem(
                  key: FotionKeys.command(item.id),
                  title: item.title,
                  leading: MenuIcons.of(item.icon),
                  trailing: [if (item.shortcut != null) MenuShortcut(item.shortcut!)],
                  onTap: () => turnInto(item),
                ),
            ],
          ),
        ),
      );
    }
    return MenuSurface(
      key: FotionKeys.blockSubmenu,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasText) ...[
              MenuGroupTitle(labels[LabelKey.textColor]),
              for (final token in ColorToken.values)
                MenuItem(
                  key: FotionKeys.colorOption('text', token.value),
                  title: MenuContext.colorLabel(labels, token),
                  leading: TokenSwatch(token: token, background: false),
                  onTap: () => setTextColor(token),
                ),
            ],
            MenuGroupTitle(labels[LabelKey.backgroundColor]),
            for (final token in ColorToken.values)
              MenuItem(
                key: FotionKeys.colorOption('background', token.value),
                title: MenuContext.colorLabel(labels, token),
                leading: TokenSwatch(token: token, background: true),
                onTap: () => setBackground(token),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = results;
    final rows = <Widget>[];
    int? section;
    for (var index = 0; index < list.length; index++) {
      final action = list[index];
      if (section != null && section != action.section) rows.add(const MenuSeparator());
      section = action.section;
      rows.add(
        KeyedSubtree(
          key: rowKeys.putIfAbsent(action.id, GlobalKey.new),
          child: MenuItem(
            key: FotionKeys.blockAction(action.id),
            title: action.label,
            leading: MenuIcons.of(action.icon),
            danger: action.danger,
            selected: index == activeIndex && (!EditorViewState.touchPlatform || query.text.isNotEmpty),
            trailing: [if (action.submenu != null) const FotionIcon(FotionIcons.chevronRight, size: 14) else if (action.shortcut != null) MenuShortcut(action.shortcut!)],
            onHover: () {
              if (activeIndex != index || submenuAction != action.id) {
                setState(() => activeIndex = index);
                openSubmenu(action);
              }
            },
            onTap: () => run(action),
          ),
        ),
      );
    }
    final sheet = FloatingPortal.narrow(context);
    return MenuSurface(
      key: FotionKeys.blockMenu,
      width: sheet ? null : 265,
      sheet: sheet,
      maximumHeight: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(EditorViewState.touchPlatform ? 12 : 8, 2, EditorViewState.touchPlatform ? 12 : 8, EditorViewState.touchPlatform ? 10 : 6),
            child: MenuInput(
              key: FotionKeys.blockMenuSearch,
            filled: EditorViewState.touchPlatform,
            icon: EditorViewState.touchPlatform ? FotionIcons.search : null,
            height: EditorViewState.touchPlatform ? 44 : 30,
              controller: query,
              autofocus: !EditorViewState.touchPlatform,
              placeholder: labels[LabelKey.searchActions],
              onKey: key,
              onChanged: (value) => setState(() {
                activeIndex = 0;
                submenu = null;
              }),
              onSubmitted: (value) {
                final current = results;
                if (activeIndex < current.length) run(current[activeIndex]);
              },
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [if (query.text.isEmpty) MenuGroupTitle(blockTitle), ...rows, if (list.isEmpty) MenuEmpty(labels[LabelKey.noActions])],
              ),
            ),
          ),
          if (submenu != null && submenuAction != null)
            FloatingPortal(anchor: () => rowRect(submenuAction!), placement: FloatingPlacement.rightStart, offset: 2, builder: (context) => submenuWidget()),
        ],
      ),
    );
  }
}
