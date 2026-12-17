import 'dart:async';

import 'package:flutter/widgets.dart';

import '../commands/registry.dart';
import '../core/editor.dart';
import '../extensions/block_move.dart';
import '../extensions/block_selection.dart';
import '../extensions/mention.dart';
import '../extensions/slash.dart';
import '../extensions/ui.dart';
import '../i18n/labels.dart';
import '../state/state.dart' as pm;
import '../theme/colors.dart';
import '../view/controls.dart';
import '../view/editor_view.dart';
import '../view/keys.dart';
import '../view/media.dart';
import '../view/scope.dart';
import '../view/services.dart';
import 'block.dart';
import 'bubble.dart';
import 'context.dart';
import 'date.dart';
import 'emoji.dart';
import 'floating.dart';
import 'media.dart';
import 'mobile.dart';
import 'suggestions.dart';

class FotionMenus extends StatefulWidget {
  final EditorCore editor;
  final EditorViewState? Function() view;
  final FotionLabels labels;
  final List<CommandItem> commands;
  final List<ColorToken> textColors;
  final List<ColorToken> highlightColors;
  final FotionServices services;
  final DateTime Function() today;
  final bool slashMenu;
  final bool bubbleMenu;
  final bool blockHandle;
  final bool keyboardToolbar;
  final WidgetBuilder? bubbleMenuBuilder;
  final Widget Function(BuildContext context, FotionNodePopover popover)? nodePopoverBuilder;

  const FotionMenus({
    super.key,
    required this.editor,
    required this.view,
    required this.labels,
    required this.commands,
    required this.textColors,
    required this.highlightColors,
    required this.services,
    required this.today,
    this.slashMenu = true,
    this.bubbleMenu = true,
    this.blockHandle = true,
    this.keyboardToolbar = true,
    this.bubbleMenuBuilder,
    this.nodePopoverBuilder,
  });

  @override
  FotionMenusState createState() => FotionMenusState();
}

class FotionMenusState extends State<FotionMenus> {
  final GlobalKey<BubbleMenuState> bubbleKey = GlobalKey();
  final GlobalKey gripKey = GlobalKey();
  final GlobalKey<KeyboardToolbarState> toolbarKey = GlobalKey();
  final List<StreamSubscription<Object?>> subscriptions = [];
  EditorViewState? attachedView;
  (FotionBlockController, Rect? Function())? emoji;
  FotionBlockController? date;
  MediaUploadViewState? media;
  (BlockTarget, Rect? Function())? blockMenu;
  HoveredBlock? handleBlock;
  bool handleHovered = false;

  EditorCore get editor => widget.editor;

  MenuContext? get menu {
    final view = widget.view();
    if (view == null) return null;
    return MenuContext(
      editor: editor,
      view: view,
      labels: widget.labels,
      commands: widget.commands,
      textColors: widget.textColors,
      highlightColors: widget.highlightColors,
      services: widget.services,
      locale: widget.labels.locale.languageTag,
      today: widget.today,
    );
  }

  @override
  void initState() {
    super.initState();
    subscribe();
  }

  @override
  void didUpdateWidget(FotionMenus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.editor, widget.editor)) {
      unsubscribe(oldWidget.editor);
      closeAll();
      subscribe();
    }
  }

  @override
  void dispose() {
    unsubscribe(editor);
    super.dispose();
  }

  void subscribe() {
    subscriptions.add(editor.onTransaction.listen((event) => refresh()));
    subscriptions.add(editor.onFocusChange.listen((focused) => refresh()));
    UiStorage.of(editor).openLink = widget.bubbleMenu ? () => bubbleKey.currentState?.openLink() : null;
    UiStorage.of(editor).openBlockMenu = openCurrentBlockMenu;
    WidgetsBinding.instance.addPostFrameCallback((duration) => attachView());
  }

  void attachView() {
    if (!mounted) return;
    final view = widget.view();
    if (identical(view, attachedView)) return;
    attachedView?.keyHandlers.remove(handleKey);
    attachedView = view;
    view?.keyHandlers.insert(0, handleKey);
    setState(() {});
  }

  void unsubscribe(EditorCore target) {
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
    subscriptions.clear();
    attachedView?.keyHandlers.remove(handleKey);
    attachedView = null;
    if (!target.destroyed) {
      UiStorage.of(target).openLink = null;
      UiStorage.of(target).openBlockMenu = null;
    }
  }

  void refresh() {
    if (!mounted) return;
    final current = date;
    if (current != null && current.getPos() == null) date = null;
    setState(() {});
  }

  bool get anyPopover => emoji != null || date != null || media != null || blockMenu != null;

  void closeAll() {
    emoji = null;
    date = null;
    media = null;
    blockMenu = null;
  }

  bool handleKey(pm.EditorKeyEvent event) {
    if (event.key != 'Escape' || !anyPopover) return false;
    setState(closeAll);
    return true;
  }

  void releaseKeyboard() {
    final toolbar = toolbarKey.currentState;
    if (toolbar?.panel != null) {
      FocusManager.instance.primaryFocus?.unfocus();
      toolbar!.close();
    }
    if (EditorViewState.touchPlatform) editor.blur();
  }

  Rect? Function() followBlock(FotionBlockController block, Rect anchor) {
    final view = widget.view();
    final start = block.getPos();
    final origin = start == null ? null : view?.nodeRect(start);
    final delta = origin == null ? Offset.zero : anchor.topLeft - origin.topLeft;
    return () {
      final position = block.getPos();
      final current = position == null ? null : widget.view()?.nodeRect(position);
      return current == null ? null : (current.topLeft + delta) & anchor.size;
    };
  }

  void openEmoji(FotionBlockController block, Rect anchor) => setState(() {
    releaseKeyboard();
    closeAll();
    emoji = (block, followBlock(block, anchor));
  });

  void openDate(FotionBlockController block, Rect anchor) => setState(() {
    final same = date?.getPos() == block.getPos() && date != null;
    releaseKeyboard();
    closeAll();
    date = same ? null : block;
  });

  void openMedia(MediaUploadViewState box, Rect anchor) => setState(() {
    closeAll();
    media = box;
  });

  void openBlockMenu(BlockTarget target, Rect? Function() anchor, {bool select = true}) {
    final view = widget.view();
    if (select) BlockSelection.selectBlock(editor, target.position);
    EditorViewState.touchPlatform ? releaseKeyboard() : view?.requestFocus();
    setState(() {
      closeAll();
      blockMenu = (target, anchor);
    });
  }

  void longPress(FotionLongPress details) {
    final view = widget.view();
    if (view == null || !editor.editable) return;
    final grabbed = view.grabAt(details.globalPosition);
    final resolved = editor.state.doc.resolve(details.position);
    final locked = List.generate(resolved.depth + 1, resolved.node).any((node) => BlockMove.isFixed(editor, node));
    final found = grabbed == null && !details.selectsText && !locked ? BlockMove.find(pm.TextSelection.create(editor.state.doc, details.position)) : null;
    final block = grabbed != null ? BlockTarget(grabbed.position, grabbed.node) : found != null ? BlockTarget(found.position, found.node) : null;
    if (block == null || !BlockHandleRules.visible(menu!, block.node)) return;
    openBlockMenu(block, () => view.nodeRect(block.position), select: false);
  }

  void openCurrentBlockMenu() {
    final view = widget.view();
    final block = BlockMove.find(editor.state.selection);
    if (view == null || block == null) return;
    openBlockMenu(BlockTarget(block.position, block.node), () => view.nodeRect(block.position), select: false);
  }

  void closeBlockMenu() {
    if (mounted) setState(() => blockMenu = null);
  }

  Rect? get gripRect {
    final box = gripKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.attached || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  Rect? union(Rect? first, Rect? second) => first == null || second == null ? first ?? second : first.expandToInclude(second);

  Widget? handle(MenuContext menu, Offset? hover) {
    final view = menu.view;
    final narrow = (MediaQuery.maybeSizeOf(context)?.width ?? 1000) <= 640;
    if (menu.mobile || narrow || !widget.blockHandle || !editor.editable) return null;
    final open = blockMenu;
    HoveredBlock? target;
    if (open != null) {
      target = handleBlock;
    } else if (hover != null) {
      target = view.blockAt(hover);
    } else if (handleHovered) {
      target = handleBlock;
    }
    if (target == null || !BlockHandleRules.visible(menu, target.node)) return null;
    if (target.position < editor.state.doc.content.size) {
      final fresh = view.registry.frameAt(target.position);
      if (fresh != null && fresh.hasSize) target = HoveredBlock(target.position, fresh.node, fresh.globalRect);
    }
    handleBlock = target;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final local = box.globalToLocal(target.rect.topLeft);
    final listShift = target.node.type.name == 'listItem' ? 3.2 : 0.0;
    final block = target;
    return Positioned(
      left: local.dx - BlockHandleRules.width + listShift,
      top: local.dy,
      child: KeyedSubtree(
        key: gripKey,
        child: BlockHandle(
          menu: menu,
          block: block,
          lineCenter: BlockHandleRules.lineCenter(view, block),
          menuOpen: open != null,
          onHover: (value) => setState(() => handleHovered = value),
          onGripTap: () => openBlockMenu(BlockTarget(block.position, block.node), () => gripRect),
        ),
      ),
    );
  }

  List<Widget> portals(MenuContext menu) {
    final view = menu.view;
    final state = editor.state;
    final selection = state.selection;
    final narrow = FloatingPortal.narrow(context);
    final result = <Widget>[];
    final focused = view.focusNode.hasPrimaryFocus;
    final slash = SlashMenu.controller(editor);
    final slashState = slash?.state;
    if (widget.slashMenu && focused && slash != null && slashState != null && slashState.active) {
      result.add(
        FloatingPortal(
          key: const ValueKey('slash'),
          anchor: () => union(view.coordsAtPos(slashState.range.from), view.coordsAtPos(slashState.range.to)),
          placement: FloatingPlacement.bottomStart,
          offset: 6,
          builder: (context) => SlashMenuView(menu: menu, controller: slash),
        ),
      );
    }
    final mention = focused ? Mentions.active(editor) : null;
    final toolbar = widget.keyboardToolbar && menu.mobile && editor.editable && (focused || toolbarKey.currentState?.panel != null) && blockMenu == null && !view.keyboardPending.value;
    final current = mention?.controller.state;
    if (mention != null && current != null && !toolbar) {
      result.add(
        FloatingPortal(
          key: const ValueKey('mention'),
          anchor: () => union(view.coordsAtPos(current.range.from), view.coordsAtPos(current.range.to)),
          placement: FloatingPlacement.bottomStart,
          offset: 6,
          builder: (context) => MentionMenuView(menu: menu, controller: mention.controller, options: mention.options),
        ),
      );
    }
    final touch = menu.mobile && view.touchSelection && selection is pm.TextSelection && (view.contextMenu.value ?? !selection.empty) && !anyPopover;
    final bubble = widget.bubbleMenu && BubbleRules.shows(menu) && (focused || bubbleKey.currentState?.panel != null);
    if (touch || bubble) {
      result.add(
        FloatingPortal(
          key: const ValueKey('bubble'),
          anchor: () => view.selectionRect,
          placement: FloatingPlacement.topStart,
          offset: touch ? 28 : 8,
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              if (touch && !view.scrolling.value) ContextMenu(menu: menu),
              if (bubble) widget.bubbleMenuBuilder?.call(context) ?? BubbleMenu(key: bubbleKey, menu: menu, compact: menu.mobile),
            ],
          ),
        ),
      );
    }
    if (toolbar) {
      result.add(
        FloatingPortal(
          key: const ValueKey('toolbar'),
          anchor: () => null,
          sheet: true,
          builder: (context) => KeyboardToolbar(key: toolbarKey, menu: menu, onBlockActions: openCurrentBlockMenu),
        ),
      );
    }
    final open = blockMenu;
    if (open != null) {
      result.add(
        FloatingPortal(
          key: const ValueKey('blockMenu'),
          anchor: open.$2,
          placement: FloatingPlacement.bottomEnd,
          sheet: narrow,
          onDismiss: closeBlockMenu,
          builder: (context) => BlockMenu(menu: menu, target: open.$1, onClose: closeBlockMenu),
        ),
      );
    }
    final picker = emoji;
    if (picker != null) {
      void close() => setState(() => emoji = null);
      result.add(
        FloatingPortal(
          key: const ValueKey('emoji'),
          anchor: picker.$2,
          placement: FloatingPlacement.bottomStart,
          offset: 6,
          sheet: narrow,
          onDismiss: close,
          builder: (context) => EmojiPopover(
            picker: FotionEmojiPicker(
              locale: menu.locale,
              labels: menu.labels,
              services: menu.services,
              onClose: () {
                close();
                menu.refocus();
              },
              onSelect: (value) {
                picker.$1.update({'icon': value});
                close();
                menu.refocus();
              },
            ),
          ),
        ),
      );
    }
    final chip = date;
    if (chip != null) {
      void close() => setState(() => date = null);
      final node = chip.currentNode ?? chip.node;
      result.add(
        FloatingPortal(
          key: const ValueKey('date'),
          anchor: () {
            final position = chip.getPos();
            return position == null ? null : view.nodeRect(position);
          },
          placement: FloatingPlacement.bottomStart,
          offset: 6,
          sheet: narrow,
          onDismiss: close,
          builder: (context) => MenuSurface(
            minimumWidth: 0,
            sheet: narrow,
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              child: FotionDatePicker(
                sheet: narrow,
                date: node.attrs['date'] as String?,
                time: node.attrs['time'] as String?,
                locale: menu.locale,
                labels: menu.labels,
                today: menu.today,
                onChange: (value, time) => chip.update({'date': value, 'time': time}),
                onClear: () {
                  close();
                  chip.remove();
                  menu.refocus();
                },
                onClose: close,
              ),
            ),
          ),
        ),
      );
    }
    final box = media;
    if (box != null && box.mounted) {
      void close() => setState(() => media = null);
      result.add(
        FloatingPortal(
          key: const ValueKey('media'),
          anchor: () => box.mounted ? box.anchor : null,
          placement: FloatingPlacement.bottom,
          offset: 6,
          onDismiss: close,
          builder: (context) => MediaUploadPopover(menu: menu, box: box, onClose: close),
        ),
      );
    }
    final popoverBuilder = widget.nodePopoverBuilder;
    final popoverPosition = UiStorage.of(editor).popoverPosition;
    if (popoverBuilder != null && popoverPosition != null && popoverPosition < state.doc.content.size) {
      final node = state.doc.nodeAt(popoverPosition);
      if (node != null) {
        final block = FotionBlockController(editor: editor, node: node, position: popoverPosition);
        final details = FotionNodePopover(block, () => UiStorage.of(editor).togglePopover(editor, null));
        result.add(
          FloatingPortal(
            key: const ValueKey('nodePopover'),
            anchor: () => view.nodeRect(popoverPosition),
            placement: FloatingPlacement.bottomStart,
            offset: 6,
            onDismiss: details.close,
            builder: (context) => KeyedSubtree(
              key: FotionKeys.nodePopover,
              child: FotionBlockScope(
                controller: block,
                child: StopEventRegion(
                  stops: StopEventRegion.all,
                  child: Builder(builder: (context) => popoverBuilder(context, details)),
                ),
              ),
            ),
          ),
        );
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final current = menu;
    if (current == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([current.view.hover, current.view.accessoryExtent, current.view.keyboardInset, current.view.keyboardSuppressed, current.view.keyboardPending, current.view.scrolling, current.view.contextMenu]),
      builder: (context, child) {
        final handleWidget = handle(current, current.view.hover.value);
        final toolbar = widget.keyboardToolbar && current.mobile && current.editor.editable && current.view.focusNode.hasPrimaryFocus;
        return FloatingInsets(
          bottom: toolbar ? current.view.accessoryExtent.value : 0,
          keyboard: current.view.keyboardSuppressed.value ? 0 : current.view.keyboardInset.value,
          child: Stack(clipBehavior: Clip.none, children: [?handleWidget, ...portals(current)]),
        );
      },
    );
  }
}
