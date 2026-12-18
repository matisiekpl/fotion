import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../api/nodes.dart';
import '../blocks/definition.dart';
import '../collaboration/options.dart';
import '../commands/registry.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../extensions/defaults.dart';
import '../extensions/placeholder.dart';
import '../extensions/upload.dart';
import '../i18n/labels.dart';
import '../state/state.dart' as pm;
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../menus/menus.dart';
import '../view/editor_view.dart';
import '../view/keyboard.dart';
import '../view/keys.dart';
import '../view/services.dart';

class FotionHistoryState {
  final bool canUndo;
  final bool canRedo;

  const FotionHistoryState(this.canUndo, this.canRedo);

  @override
  bool operator ==(Object other) => other is FotionHistoryState && other.canUndo == canUndo && other.canRedo == canRedo;

  @override
  int get hashCode => Object.hash(canUndo, canRedo);
}

class FotionController extends ChangeNotifier {
  EditorCore? current;
  final ValueNotifier<bool> canUndo = ValueNotifier(false);
  final ValueNotifier<bool> canRedo = ValueNotifier(false);
  final ValueNotifier<bool> isEmpty = ValueNotifier(true);
  final ValueNotifier<String> title = ValueNotifier('');

  bool get ready => current != null;

  EditorCore get editor {
    final editor = current;
    if (editor == null) throw StateError('fotion: the editor is not created yet');
    return editor;
  }

  EditorViewState? get view {
    final attached = current?.view;
    return attached is EditorViewState ? attached : null;
  }

  NodeApi get nodes => NodeApi(editor);

  void attach(EditorCore? editor) {
    current = editor;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((duration) {
        refresh();
        notifyListeners();
      });
      return;
    }
    refresh();
    notifyListeners();
  }

  void refresh() {
    final editor = current;
    if (editor == null) return;
    canUndo.value = editor.canUndo;
    canRedo.value = editor.canRedo;
    isEmpty.value = editor.isEmpty;
    title.value = editor.title;
  }

  Map<String, Object?> getJson() => editor.getJson();

  String getHtml() => editor.getHtml();

  String getMarkdown() => editor.getMarkdown();

  String getText() => editor.getText();

  bool setContent(Object? content, {ContentFormat? format}) => editor.setContent(content, format: format);

  void clear() => editor.clear();

  bool undo() {
    focus();
    return editor.undo();
  }

  bool redo() {
    focus();
    return editor.redo();
  }

  void focus([int? position]) {
    final editor = this.editor;
    if (position != null) {
      final document = editor.state.doc;
      editor.dispatch(editor.state.transaction.setSelection(pm.Selection.near(document.resolve(position.clamp(0, document.content.size)))).scrollIntoView());
    }
    final attached = view;
    if (attached != null) {
      attached.requestFocus();
    } else {
      editor.focus();
    }
  }

  void blur() {
    view?.focusNode.unfocus();
    editor.blur();
  }

  bool focusBlock(String id, {bool select = false, bool scroll = true}) {
    if (!nodes.focusNode(id, select: select, scroll: scroll)) return false;
    view?.requestFocus();
    return true;
  }

  Rect? nodeRect(String id) {
    final found = nodes.findNodeById(id);
    return found == null ? null : view?.nodeRect(found.position);
  }

  @override
  void dispose() {
    canUndo.dispose();
    canRedo.dispose();
    isEmpty.dispose();
    title.dispose();
    super.dispose();
  }
}

typedef FotionControllerBuilder = Widget Function(BuildContext context, FotionController controller);

class FotionEditor extends StatefulWidget {
  final FotionController? controller;
  final Map<String, Object?>? value;
  final ValueChanged<Map<String, Object?>>? onChanged;
  final bool editable;
  final bool autofocus;
  final Object? placeholder;
  final bool withTitle;
  final FotionThemeMode theme;
  final FotionLocale locale;
  final Map<LabelKey, String> labels;
  final List<FotionBlock> blocks;
  final List<FotionExtension> extensions;
  final bool slashMenu;
  final bool bubbleMenu;
  final bool blockHandle;
  final bool dateMentions;
  final List<CommandItem>? slashCommands;
  final List<CommandItem> Function(List<CommandItem> defaults)? transformSlashCommands;
  final List<String> lockedNodes;
  final List<ColorToken> textColors;
  final List<ColorToken> highlightColors;
  final UploadHandler? upload;
  final UploadLimits uploadLimits;
  final CollaborationOptions? collaboration;
  final String Function(String html)? transformPastedHtml;
  final void Function(String href, void Function() preventDefault)? onLinkClick;
  final ValueChanged<FotionController>? onReady;
  final VoidCallback? onFocus;
  final VoidCallback? onBlur;
  final ValueChanged<SelectionEvent>? onSelection;
  final ValueChanged<TransactionEvent>? onTransaction;
  final ValueChanged<FotionHistoryState>? onHistoryChanged;
  final ValueChanged<UploadError>? onUploadError;
  final ValueChanged<Object>? onError;
  final ValueChanged<String>? onTitleChanged;
  final ValueChanged<String>? onHtmlChanged;
  final ValueChanged<String>? onMarkdownChanged;
  final FotionControllerBuilder? headerBuilder;
  final FotionControllerBuilder? toolbarBuilder;
  final FotionControllerBuilder? emptyBuilder;
  final FotionControllerBuilder? overlayBuilder;
  final FotionControllerBuilder? bubbleMenuBuilder;
  final WidgetBuilder? loadingBuilder;
  final Widget Function(BuildContext context, FotionNodePopover popover)? nodePopoverBuilder;
  final FotionServices services;
  final FotionViewHooks hooks;
  final DateTime Function()? today;
  final FocusNode? focusNode;
  final EdgeInsets? padding;
  final Color? background;

  const FotionEditor({
    super.key,
    this.controller,
    this.value,
    this.onChanged,
    this.editable = true,
    this.autofocus = false,
    this.placeholder,
    this.withTitle = false,
    this.theme = FotionThemeMode.auto,
    this.locale = FotionLocale.en,
    this.labels = const {},
    this.blocks = const [],
    this.extensions = const [],
    this.slashMenu = true,
    this.bubbleMenu = true,
    this.blockHandle = true,
    this.dateMentions = true,
    this.slashCommands,
    this.transformSlashCommands,
    this.lockedNodes = const [],
    this.textColors = ColorToken.values,
    this.highlightColors = ColorToken.values,
    this.upload,
    this.uploadLimits = const UploadLimits(),
    this.collaboration,
    this.transformPastedHtml,
    this.onLinkClick,
    this.onReady,
    this.onFocus,
    this.onBlur,
    this.onSelection,
    this.onTransaction,
    this.onHistoryChanged,
    this.onUploadError,
    this.onError,
    this.onTitleChanged,
    this.onHtmlChanged,
    this.onMarkdownChanged,
    this.headerBuilder,
    this.toolbarBuilder,
    this.emptyBuilder,
    this.overlayBuilder,
    this.bubbleMenuBuilder,
    this.loadingBuilder,
    this.nodePopoverBuilder,
    this.services = const FotionServices(),
    this.hooks = const FotionViewHooks(),
    this.today,
    this.focusNode,
    this.padding,
    this.background,
  });

  PlaceholderOption get placeholderOption {
    final value = placeholder;
    if (value is PlaceholderOption) return value;
    if (value is String) return PlaceholderOption(text: value);
    return const PlaceholderOption();
  }

  String get structureKey => [
        withTitle,
        locale.name,
        blocks.map((block) => block.name).join(','),
        extensions.map((extension) => extension.name).join(','),
        lockedNodes.join(','),
        headerBuilder != null,
      ].join('|');

  @override
  FotionEditorState createState() => FotionEditorState();
}

class FotionEditorState extends State<FotionEditor> {
  FotionController? ownedController;
  FocusNode? ownedFocusNode;
  final List<StreamSubscription<Object?>> subscriptions = [];
  final List<Object> pendingErrors = [];
  Map<String, Object?>? lastEmitted;
  FotionHistoryState history = const FotionHistoryState(false, false);
  bool creating = false;
  final GlobalKey<FotionMenusState> menusKey = GlobalKey();
  List<CommandItem> commands = const [];

  FotionController get controller => widget.controller ?? (ownedController ??= FotionController());

  FocusNode get focusNode => widget.focusNode ?? (ownedFocusNode ??= FocusNode(debugLabel: 'fotion-editor'));

  EditorCore? editor;

  bool get readOnly => !(editor?.editable ?? widget.editable);

  String? get themeClass => switch (widget.theme) {
        FotionThemeMode.auto => null,
        FotionThemeMode.light => 'votion--light',
        FotionThemeMode.dark => 'votion--dark',
        FotionThemeMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark ? 'votion--dark' : 'votion--light',
      };

  List<String> get rootClasses => [
        'votion',
        ?themeClass,
        if (readOnly) 'votion--readonly',
        if (widget.withTitle) 'votion--with-title',
        if (widget.blockHandle && !readOnly) 'votion--with-handle',
      ];

  EditorConfig get config => EditorConfig(
        locale: widget.locale,
        labelOverrides: widget.labels,
        blocks: widget.blocks,
        withTitle: widget.withTitle,
        placeholder: widget.placeholderOption,
        lockedNodes: widget.lockedNodes,
        upload: widget.upload,
        uploadLimits: widget.uploadLimits,
        onUploadError: (error) => widget.onUploadError?.call(error),
        slashMenu: widget.slashMenu && !EditorViewState.touchPlatform,
        slashCommands: widget.slashCommands,
        transformSlashCommands: widget.transformSlashCommands,
        dateMentions: widget.dateMentions,
        today: widget.today,
        header: widget.headerBuilder != null,
        extensions: widget.extensions,
        editable: widget.editable,
        collaboration: widget.collaboration,
        transformPastedHtml: widget.transformPastedHtml,
      );

  @override
  void initState() {
    super.initState();
    create(null);
  }

  void create(Map<String, Object?>? previous) {
    creating = true;
    EditorKeyboard.configurePlatform();
    final configuration = config;
    commands = configuration.commands;
    final editor = configuration.createEditor();
    this.editor = editor;
    subscriptions.addAll([
      editor.onContentError.listen((event) => creating ? pendingErrors.add(event.error) : widget.onError?.call(event.error)),
      editor.onUpdate.listen((transaction) => emitContent(editor)),
      editor.onTransaction.listen((event) {
        widget.onTransaction?.call(event);
        updateHistory(editor);
      }),
      editor.onSelectionUpdate.listen((event) => widget.onSelection?.call(event)),
      editor.onFocusChange.listen(focusChanged),
    ]);
    if (widget.collaboration == null) {
      final content = previous ?? widget.value;
      if (content != null) editor.setContent(content, format: ContentFormat.json, emitUpdate: false);
    }
    lastEmitted = editor.getJson();
    controller.attach(editor);
    history = FotionHistoryState(editor.canUndo, editor.canRedo);
    creating = false;
    SchedulerBinding.instance.addPostFrameCallback((duration) {
      if (!mounted || !identical(this.editor, editor)) return;
      for (final error in List.of(pendingErrors)) {
        widget.onError?.call(error);
      }
      pendingErrors.clear();
      emitDerived(editor);
      widget.onReady?.call(controller);
    });
  }

  void focusChanged(bool focused) {
    final view = controller.view;
    if (focused) {
      if (view != null && !view.focusNode.hasPrimaryFocus) view.focusNode.requestFocus();
      widget.onFocus?.call();
    } else {
      if (view != null && view.focusNode.hasPrimaryFocus) view.focusNode.unfocus();
      widget.onBlur?.call();
    }
  }

  void destroy() {
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
    subscriptions.clear();
    final current = editor;
    editor = null;
    if (identical(controller.current, current)) controller.current = null;
    current?.destroy();
  }

  void emitContent(EditorCore editor) {
    final json = editor.getJson();
    lastEmitted = json;
    controller.refresh();
    widget.onChanged?.call(json);
    emitDerived(editor);
  }

  void emitDerived(EditorCore editor) {
    if (widget.onHtmlChanged != null) widget.onHtmlChanged!(editor.getHtml());
    if (widget.onMarkdownChanged != null) widget.onMarkdownChanged!(editor.getMarkdown());
    if (widget.withTitle) widget.onTitleChanged?.call(editor.title);
  }

  void updateHistory(EditorCore editor) {
    final next = FotionHistoryState(editor.canUndo, editor.canRedo);
    controller.refresh();
    if (next == history) return;
    history = next;
    widget.onHistoryChanged?.call(next);
  }

  static bool sameCollaboration(CollaborationOptions? first, CollaborationOptions? second) {
    if (first == null || second == null) return first == second;
    return identical(first.document, second.document) && first.field == second.field && identical(first.awareness, second.awareness);
  }

  @override
  void didUpdateWidget(FotionEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final previous = oldWidget.controller ?? ownedController;
      if (identical(previous?.current, editor)) previous?.current = null;
      if (oldWidget.controller == null && widget.controller != null) {
        ownedController?.dispose();
        ownedController = null;
      }
      controller.attach(editor);
    }
    final current = editor;
    if (current == null) return;
    if (oldWidget.structureKey != widget.structureKey || !sameCollaboration(oldWidget.collaboration, widget.collaboration)) {
      final previous = widget.collaboration == null && oldWidget.collaboration == null ? current.getJson() : null;
      destroy();
      create(previous);
      return;
    }
    if (oldWidget.editable != widget.editable) current.setEditable(widget.editable);
    if (oldWidget.upload != widget.upload || oldWidget.uploadLimits != widget.uploadLimits) {
      Uploader.of(current).configure(handler: widget.upload, limits: widget.uploadLimits);
    }
    final value = widget.value;
    if (widget.collaboration == null && !identical(value, oldWidget.value) && !identical(value, lastEmitted)) {
      if (!const DeepCollectionEquality().equals(value, lastEmitted)) {
        current.setContent(value, format: ContentFormat.json, emitUpdate: false);
        lastEmitted = current.getJson();
        controller.refresh();
      }
    }
  }

  @override
  void dispose() {
    destroy();
    ownedController?.dispose();
    ownedFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = this.editor;
    if (editor == null) return widget.loadingBuilder?.call(context) ?? const SizedBox.shrink();
    final data = FotionThemeData.resolve(widget.theme, context);
    final labels = FotionLabels.of(widget.locale, widget.labels);
    final headerBuilder = widget.headerBuilder;
    final hooks = widget.hooks;
    final view = EditorView(
      key: ObjectKey(editor),
      editor: editor,
      services: widget.services,
      hooks: FotionViewHooks(
        onCalloutIcon: hooks.onCalloutIcon ?? (block, anchor) => menusKey.currentState?.openEmoji(block, anchor),
        onDateChip: hooks.onDateChip ?? (block, anchor) => menusKey.currentState?.openDate(block, anchor),
        onMediaUpload: hooks.onMediaUpload ?? (box, anchor) => menusKey.currentState?.openMedia(box, anchor),
        onLongPress: (details) {
          menusKey.currentState?.longPress(details);
          hooks.onLongPress?.call(details);
        },
        onLinkClick: widget.onLinkClick ?? hooks.onLinkClick,
        onBlockDragStart: () {
          menusKey.currentState?.closeBlockMenu();
          hooks.onBlockDragStart?.call();
        },
      ),
      labels: labels,
      focusNode: focusNode,
      autofocus: widget.autofocus,
      withTitle: widget.withTitle,
      headerBuilder: headerBuilder == null ? null : (context) => headerBuilder(context, controller),
      padding: widget.padding,
    );
    final overlayBuilder = widget.overlayBuilder;
    final emptyBuilder = widget.emptyBuilder;
    return FotionTheme(
      data: data,
      child: ColoredBox(
        color: widget.background ?? data.background,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.toolbarBuilder != null) KeyedSubtree(key: FotionKeys.toolbar, child: widget.toolbarBuilder!(context, controller)),
          Stack(children: [
            view,
            if (overlayBuilder != null) Positioned.fill(child: overlayBuilder(context, controller)),
            Positioned.fill(
              child: FotionMenus(
                key: menusKey,
                editor: editor,
                view: () => controller.view,
                labels: labels,
                commands: commands,
                textColors: widget.textColors,
                highlightColors: widget.highlightColors,
                services: widget.services,
                today: widget.today ?? DateTime.now,
                slashMenu: widget.slashMenu,
                bubbleMenu: widget.bubbleMenu,
                blockHandle: widget.blockHandle,
                bubbleMenuBuilder: widget.bubbleMenuBuilder == null ? null : (context) => widget.bubbleMenuBuilder!(context, controller),
                nodePopoverBuilder: widget.nodePopoverBuilder,
              ),
            ),
          ]),
          if (emptyBuilder != null)
            ValueListenableBuilder<bool>(
              valueListenable: controller.isEmpty,
              builder: (context, empty, child) => empty ? KeyedSubtree(key: FotionKeys.empty, child: emptyBuilder(context, controller)) : const SizedBox.shrink(),
            ),
        ]),
      ),
    );
  }
}
