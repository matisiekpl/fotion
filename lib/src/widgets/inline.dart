import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../blocks/definition.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../extensions/defaults.dart';
import '../extensions/inline.dart';
import '../i18n/labels.dart';
import '../menus/date.dart';
import '../menus/floating.dart';
import '../menus/menus.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';
import '../view/editor_view.dart';
import '../view/keyboard.dart';
import '../view/services.dart';
import 'editor.dart';

class FotionInline extends StatefulWidget {
  final FotionController? controller;
  final Map<String, Object?>? value;
  final ValueChanged<Map<String, Object?>>? onChanged;
  final ValueChanged<Map<String, Object?>>? onSubmit;
  final bool editable;
  final bool autofocus;
  final String placeholder;
  final InlineAllow allow;
  final bool dateMentions;
  final List<FotionBlock> blocks;
  final List<FotionExtension> extensions;
  final bool bubbleMenu;
  final List<ColorToken> textColors;
  final List<ColorToken> highlightColors;
  final void Function(String href, void Function() preventDefault)? onLinkClick;
  final FotionThemeMode theme;
  final FotionLocale locale;
  final Map<LabelKey, String> labels;
  final VoidCallback? onFocus;
  final VoidCallback? onBlur;
  final ValueChanged<FotionController>? onReady;
  final FotionServices services;
  final DateTime Function()? today;
  final FocusNode? focusNode;

  const FotionInline({
    super.key,
    this.controller,
    this.value,
    this.onChanged,
    this.onSubmit,
    this.editable = true,
    this.autofocus = false,
    this.placeholder = '',
    this.allow = const InlineAllow(),
    this.dateMentions = true,
    this.blocks = const [],
    this.extensions = const [],
    this.bubbleMenu = true,
    this.textColors = ColorToken.values,
    this.highlightColors = ColorToken.values,
    this.onLinkClick,
    this.theme = FotionThemeMode.auto,
    this.locale = FotionLocale.en,
    this.labels = const {},
    this.onFocus,
    this.onBlur,
    this.onReady,
    this.services = const FotionServices(),
    this.today,
    this.focusNode,
  });

  bool get datesOnly => allow.datesOnly(dateMentions: dateMentions);

  String get structureKey => [
    locale.name,
    placeholder,
    dateMentions,
    allow.text,
    allow.dates,
    allow.mentionGroups?.join(','),
    blocks.map((block) => block.name).join(','),
    extensions.map((extension) => extension.name).join(','),
  ].join('|');

  @override
  FotionInlineState createState() => FotionInlineState();
}

class FotionInlineState extends State<FotionInline> {
  final GlobalKey fieldKey = GlobalKey();
  final GlobalKey<FotionMenusState> menusKey = GlobalKey();
  final List<StreamSubscription<Object?>> subscriptions = [];
  FotionController? ownedController;
  FocusNode? ownedFocusNode;
  Map<String, Object?>? lastEmitted;
  bool pickerOpen = false;

  FotionController get controller => widget.controller ?? (ownedController ??= FotionController());

  FocusNode get focusNode => widget.focusNode ?? (ownedFocusNode ??= FocusNode(debugLabel: 'fotion-inline'));

  EditorCore? get editor => controller.current;

  @override
  void initState() {
    super.initState();
    create();
  }

  void create() {
    EditorKeyboard.configurePlatform();
    final editor = InlineConfig(
      locale: widget.locale,
      labelOverrides: widget.labels,
      placeholder: widget.placeholder,
      allow: widget.allow,
      dateMentions: widget.dateMentions,
      today: widget.today,
      blocks: widget.blocks,
      extensions: widget.extensions,
      editable: widget.editable,
      onSubmit: (json) => widget.onSubmit?.call(json),
    ).createEditor();
    subscriptions.addAll([
      editor.onUpdate.listen((transaction) {
        lastEmitted = editor.getJson();
        if (pickerOpen && !editor.isEmpty) setState(() => pickerOpen = false);
        controller.refresh();
        widget.onChanged?.call(lastEmitted!);
      }),
      editor.onFocusChange.listen(focusChanged),
    ]);
    if (widget.value != null) editor.setContent(widget.value, format: ContentFormat.json, emitUpdate: false);
    lastEmitted = editor.getJson();
    controller.attach(editor);
    SchedulerBinding.instance.addPostFrameCallback((duration) {
      if (mounted && identical(this.editor, editor)) widget.onReady?.call(controller);
    });
  }

  void focusChanged(bool focused) {
    final view = controller.view;
    if (focused) {
      if (view != null && !view.focusNode.hasPrimaryFocus) view.focusNode.requestFocus();
      openPicker();
      widget.onFocus?.call();
    } else {
      if (view != null && view.focusNode.hasPrimaryFocus) view.focusNode.unfocus();
      widget.onBlur?.call();
    }
  }

  void openPicker() {
    final current = editor;
    if (!widget.datesOnly || !widget.editable || current == null || !current.isEmpty || pickerOpen) return;
    setState(() => pickerOpen = true);
  }

  void closePicker() {
    if (mounted && pickerOpen) setState(() => pickerOpen = false);
  }

  void pick(String date, String? time) {
    final current = editor;
    if (current == null) return;
    closePicker();
    current.setContent({
      'type': 'doc',
      'content': [
        {
          'type': 'paragraph',
          'content': [
            {
              'type': 'date',
              'attrs': {'date': date, 'time': time},
            },
          ],
        },
      ],
    });
    controller.blur();
  }

  void destroy() {
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
    subscriptions.clear();
    final current = editor;
    controller.current = null;
    current?.destroy();
  }

  @override
  void didUpdateWidget(FotionInline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.structureKey != widget.structureKey) {
      final previous = editor?.getJson();
      destroy();
      create();
      if (previous != null) editor!.setContent(previous, format: ContentFormat.json, emitUpdate: false);
      return;
    }
    final current = editor;
    if (current == null) return;
    if (oldWidget.editable != widget.editable) current.setEditable(widget.editable);
    final value = widget.value;
    if (!identical(value, oldWidget.value) && !identical(value, lastEmitted) && !const DeepCollectionEquality().equals(value, lastEmitted)) {
      current.setContent(value, format: ContentFormat.json, emitUpdate: false);
      lastEmitted = current.getJson();
      controller.refresh();
    }
  }

  @override
  void dispose() {
    destroy();
    ownedController?.dispose();
    ownedFocusNode?.dispose();
    super.dispose();
  }

  Rect? get fieldRect {
    final box = fieldKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.attached || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final current = editor;
    if (current == null) return const SizedBox.shrink();
    final data = FotionThemeData.resolve(widget.theme, context);
    final labels = FotionLabels.of(widget.locale, widget.labels);
    final narrow = FloatingPortal.narrow(context);
    return FotionTheme(
      data: data,
      child: Listener(
        onPointerDown: (event) => openPicker(),
        child: Stack(
          key: fieldKey,
          children: [
            EditorView(
              key: ObjectKey(current),
              editor: current,
              services: widget.services,
              labels: labels,
              focusNode: focusNode,
              autofocus: widget.autofocus,
              padding: EdgeInsets.zero,
              keyboardAccessory: false,
              softKeyboard: !(EditorViewState.touchPlatform && widget.datesOnly),
              hooks: FotionViewHooks(onDateChip: (block, anchor) => menusKey.currentState?.openDate(block, anchor), onLinkClick: widget.onLinkClick),
            ),
            Positioned.fill(
              child: FotionMenus(
                key: menusKey,
                editor: current,
                view: () => controller.view,
                labels: labels,
                commands: const [],
                textColors: widget.textColors,
                highlightColors: widget.highlightColors,
                services: widget.services,
                today: widget.today ?? DateTime.now,
                slashMenu: false,
                blockHandle: false,
                keyboardToolbar: false,
                bubbleMenu: widget.bubbleMenu && widget.editable,
              ),
            ),
            if (pickerOpen)
              FloatingPortal(
                anchor: () => fieldRect,
                placement: FloatingPlacement.bottomStart,
                offset: 6,
                sheet: narrow,
                onDismiss: closePicker,
                builder: (context) => MenuSurface(
                  minimumWidth: 0,
                  sheet: narrow,
                  padding: EdgeInsets.zero,
                  child: SingleChildScrollView(
                    child: FotionDatePicker(sheet: narrow, locale: widget.locale.languageTag, labels: labels, today: widget.today, onChange: pick, onClear: closePicker),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
