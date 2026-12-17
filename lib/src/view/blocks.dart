import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' hide Decoration;

import '../blocks/definition.dart';
import '../core/decoration.dart';
import '../core/editor.dart';
import '../extensions/block_selection.dart';
import '../extensions/dates.dart';
import '../extensions/mention.dart';
import '../extensions/placeholder.dart';
import '../extensions/upload.dart';
import '../i18n/labels.dart';
import '../model/model.dart';
import '../state/state.dart' as pm;
import '../theme/colors.dart';
import '../theme/theme.dart';
import 'controls.dart';
import 'editor_view.dart';
import 'keys.dart';
import 'media.dart';
import 'render.dart';
import 'scope.dart';
import 'spans.dart';

class BlockContext {
  final TextStyle style;
  final EdgeInsets paragraphPadding;
  final int depth;
  final int bulletDepth;
  final int orderedDepth;
  final bool checked;

  const BlockContext({
    required this.style,
    this.paragraphPadding = const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
    this.depth = 1,
    this.bulletDepth = 0,
    this.orderedDepth = 0,
    this.checked = false,
  });

  BlockContext copyWith({TextStyle? style, EdgeInsets? paragraphPadding, int? bulletDepth, int? orderedDepth, bool? checked}) {
    return BlockContext(
      style: style ?? this.style,
      paragraphPadding: paragraphPadding ?? this.paragraphPadding,
      depth: depth + 1,
      bulletDepth: bulletDepth ?? this.bulletDepth,
      orderedDepth: orderedDepth ?? this.orderedDepth,
      checked: checked ?? this.checked,
    );
  }
}

class FotionBlockWrapper extends StatelessWidget {
  final FotionBlock definition;
  final bool selected;
  final bool highlighted;
  final Widget child;

  const FotionBlockWrapper({super.key, required this.definition, required this.selected, this.highlighted = false, required this.child});

  String get name => definition.name;

  BlockSticky get sticky => definition.sticky;

  List<String> get classes => [
        'votion-block',
        'votion-block--$name',
        if (selected) 'votion-block--selected',
        if (sticky != BlockSticky.none) 'votion-sticky',
        if (sticky == BlockSticky.top) 'votion-sticky--top',
        if (sticky == BlockSticky.bottom) 'votion-sticky--bottom',
      ];

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    Widget result = child;
    if (selected && !highlighted) {
      result = DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), boxShadow: [BoxShadow(color: theme.selection, spreadRadius: 2)]),
        child: result,
      );
    }
    if (sticky != BlockSticky.none && definition.kind == BlockKind.block) result = StickyBlock(edge: sticky, background: theme.background, child: result);
    return result;
  }
}

class BlockBuilder {
  static const Set<String> mediaTypes = {'image', 'video', 'youtube'};

  final EditorViewState view;
  final FotionThemeData theme;
  final pm.EditorState state;
  final List<Decoration> decorations;
  final Set<int> selectedPositions;
  final Map<int, PlaceholderInfo> placeholders;
  final bool spansBlocks;

  BlockBuilder(this.view, this.theme, this.decorations)
      : state = view.editor.state,
        selectedPositions = touchText(view) ? const {} : {for (final block in BlockSelection.selectedBlocks(view.editor.state)) block.position},
        placeholders = {
          for (final decoration in decorations)
            if (decoration.key == 'placeholder' && decoration.payload is PlaceholderInfo) decoration.from: decoration.payload as PlaceholderInfo,
        },
        spansBlocks = !touchText(view) && BlockSelection.spansBlocks(view.editor.state);

  static bool touchText(EditorViewState view) => view.touchSelection && view.editor.state.selection is pm.TextSelection;

  EditorCore get editor => view.editor;

  FotionLabels get labels => view.widget.labels;

  bool get withTitle => view.widget.withTitle;

  TextStyle get baseStyle => TextStyle(
        color: theme.text,
        fontSize: FotionThemeData.fontSize,
        height: FotionThemeData.lineHeight,
        fontFamilyFallback: FotionThemeData.fontFamilyFallback,
      );

  BlockContext get root => BlockContext(style: baseStyle);

  bool nodeSelected(int position) {
    final selection = state.selection;
    return selection is pm.NodeSelection && selection.from == position;
  }

  static double headingScale(int level) => const [1.875, 1.5, 1.25, 1.1, 1.0, 0.9][(level - 1).clamp(0, 5)];

  static const List<double> headingMargins = [1.4, 1.1, 1.0, 0.8, 0.8, 0.8];

  double marginTop(Node node) {
    switch (node.type.name) {
      case 'heading':
        final level = (node.attrs['level'] as num? ?? 1).toInt().clamp(1, 6);
        return headingMargins[level - 1] * FotionThemeData.fontSize * headingScale(level);
      case 'blockquote' || 'codeBlock':
        return 4;
      case 'horizontalRule':
        return 7;
      case 'mediaUpload':
        return 4;
      default:
        return mediaTypes.contains(node.type.name) ? 8 : 2;
    }
  }

  double marginBottom(Node node, bool isTitle) {
    if (isTitle) return 12;
    if (node.type.name == 'horizontalRule') return 7;
    if (node.type.name == 'mediaUpload') return 4;
    return mediaTypes.contains(node.type.name) ? 8 : 0;
  }

  List<Widget> boundary(int position) {
    final result = <Widget>[];
    for (final decoration in decorations) {
      if (decoration.kind != DecorationKind.widget || decoration.from != position) continue;
      final widget = boundaryWidget(decoration);
      if (widget != null) result.add(widget);
    }
    return result;
  }

  Widget? boundaryWidget(Decoration decoration) {
    if (decoration.payload is UploadPlaceholder) {
      return UploadPlaceholderView(key: ValueKey(decoration.key), placeholder: decoration.payload as UploadPlaceholder);
    }
    if (decoration.key == 'header') {
      final builder = view.widget.headerBuilder;
      if (builder == null) return null;
      return Padding(
        key: FotionKeys.header,
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        child: StopEventRegion(stops: StopEventRegion.all, child: Builder(builder: builder)),
      );
    }
    if (decoration.key == 'gap-cursor' && editor.focused) return GapCursorLine(visible: view.caretVisible, color: theme.text);
    return null;
  }

  List<Widget> children(Node parent, int contentStart, BlockContext context, {bool topLevel = false, String Function(int index)? marker}) {
    final result = <Widget>[];
    final used = <String>{};
    var offset = 0;
    Node? previous;
    var previousTitle = false;
    for (var index = 0; index < parent.childCount; index++) {
      final child = parent.child(index);
      final position = contentStart + offset;
      result.addAll(boundary(position));
      final isTitle = topLevel && withTitle && index == 0 && child.type.name == 'heading';
      final top = index == 0 ? (topLevel ? 0.0 : (marginTop(child) == 2 ? 0.0 : marginTop(child))) : math.max(math.max(marginTop(child), marginBottom(previous!, previousTitle)), 2.0);
      final id = child.attrs['id'];
      final key = id is String && used.add(id) ? FotionKeys.block(id) : null;
      result.add(Padding(key: key, padding: EdgeInsets.only(top: top), child: block(child, position, context, isTitle: isTitle, marker: marker?.call(index))));
      previous = child;
      previousTitle = isTitle;
      offset += child.nodeSize;
    }
    result.addAll(boundary(contentStart + parent.content.size));
    if (previous != null && marginBottom(previous, previousTitle) > 0) result.add(SizedBox(height: marginBottom(previous, previousTitle)));
    return result;
  }

  Widget column(List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);

  Widget block(Node node, int position, BlockContext context, {bool isTitle = false, String? marker}) {
    final selected = selectedPositions.contains(position);
    final type = node.type.name;
    var child = blockContent(node, position, context, isTitle: isTitle, selected: selected);
    if (marker != null) child = listRow(child, marker, context.style);
    final highlight = selected && !mediaTypes.contains(type) ? theme.blockSelection : null;
    return BlockFrame(
      registry: view.registry,
      node: node,
      position: position,
      depth: context.depth,
      highlight: highlight,
      radius: type == 'callout' || type == 'mediaUpload' ? 10 : 4,
      flip: view.flip,
      child: child,
    );
  }

  Widget blockContent(Node node, int position, BlockContext context, {required bool isTitle, required bool selected}) {
    final type = node.type.name;
    final mediaSelected = selected || nodeSelected(position);
    switch (type) {
      case 'paragraph':
        return textBlock(node, position, context.checked ? checkedStyle(context.style) : context.style, context.paragraphPadding);
      case 'heading':
        return textBlock(node, position, headingStyle(node, context.style, isTitle), const EdgeInsets.symmetric(horizontal: 2, vertical: 3));
      case 'blockquote':
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 3, 2, 3),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: context.style.color ?? theme.text, width: 3))),
          child: column(children(node, position + 1, context.copyWith(style: context.style.copyWith(fontSize: (context.style.fontSize ?? 16) * 1.05), paragraphPadding: EdgeInsets.zero, checked: false))),
        );
      case 'bulletList' || 'orderedList':
        return list(node, position, context);
      case 'taskList':
        return Padding(
          padding: EdgeInsets.only(left: isNestedTaskList(position) ? 25.6 : 0),
          child: column(children(node, position + 1, context.copyWith(checked: false))),
        );
      case 'taskItem':
        return taskItem(node, position, context);
      case 'listItem':
        return column(children(node, position + 1, context.copyWith(paragraphPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2), checked: false)));
      case 'details':
        return details(node, position, context);
      case 'detailsSummary':
        return textBlock(node, position, context.style, const EdgeInsets.symmetric(horizontal: 2, vertical: 3));
      case 'detailsContent':
        return Padding(padding: const EdgeInsets.only(left: 2), child: column(children(node, position + 1, context.copyWith(checked: false))));
      case 'codeBlock':
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: theme.codeBackground, borderRadius: BorderRadius.circular(4)),
          child: textBlock(node, position, InlineSpans.monospace(context.style, 0.85).copyWith(height: 1.5), EdgeInsets.zero),
        );
      case 'horizontalRule':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Container(height: 1, color: nodeSelected(position) ? FotionThemeData.accent : theme.border),
        );
      case 'image':
        return ImageBlockView(key: ValueKey('image-${node.attrs['id']}'), block: controller(node, position), selected: mediaSelected);
      case 'video':
        return VideoBlockView(block: controller(node, position), selected: mediaSelected);
      case 'youtube':
        return YoutubeBlockView(block: controller(node, position), selected: nodeSelected(position));
      case 'callout':
        return callout(node, position, context);
      case 'file':
        return FileBlockView(key: ValueKey('file-${node.attrs['id']}'), block: controller(node, position));
      case 'mediaUpload':
        return MediaUploadView(key: ValueKey('upload-${node.attrs['id']}'), block: controller(node, position));
      case 'unsupported':
        return Align(alignment: Alignment.centerLeft, child: UnsupportedChip(label: unsupportedLabel(node)));
    }
    final definition = FotionBlock.of(node.type);
    if (definition != null) return custom(definition, node, position, context, selected: selected);
    if (node.isTextblock) return textBlock(node, position, context.style, context.paragraphPadding);
    if (node.isAtom || node.isLeaf) return Align(alignment: Alignment.centerLeft, child: UnsupportedChip(label: type));
    return column(children(node, position + 1, context.copyWith()));
  }

  bool isNestedTaskList(int position) {
    final resolved = state.doc.resolve(position);
    for (var depth = resolved.depth; depth > 0; depth--) {
      if (resolved.node(depth).type.name == 'taskList') return true;
    }
    return false;
  }

  String unsupportedLabel(Node node) => '${labels[LabelKey.blockUnsupported]}: ${node.attrs['originalType'] ?? node.type.name}';

  FotionBlockController controller(Node node, int position, {Widget Function(BuildContext context)? content, BlockContext? context}) {
    return FotionBlockController(
      editor: editor,
      node: node,
      position: position,
      selected: nodeSelected(position) || selectedPositions.contains(position),
      contentBuilder: content,
      textStyle: context?.style ?? const TextStyle(),
      textPadding: context?.paragraphPadding ?? EdgeInsets.zero,
    );
  }

  TextStyle headingStyle(Node node, TextStyle style, bool isTitle) {
    if (isTitle) return style.copyWith(fontSize: 40, fontWeight: FontWeight.w700, height: 1.2, color: theme.text);
    final level = (node.attrs['level'] as num? ?? 1).toInt().clamp(1, 6);
    return style.copyWith(
      fontSize: FotionThemeData.fontSize * headingScale(level),
      fontWeight: FontWeight.w600,
      height: 1.3,
      color: level == 6 ? theme.textSecondary : style.color,
    );
  }

  TextStyle checkedStyle(TextStyle style) => style.copyWith(color: theme.textTertiary, decoration: TextDecoration.lineThrough, decorationColor: theme.textTertiary);

  static String alphabetic(int value) {
    var number = value;
    var result = '';
    while (number > 0) {
      number -= 1;
      result = String.fromCharCode(97 + number % 26) + result;
      number ~/= 26;
    }
    return result;
  }

  static String roman(int value) {
    const numerals = [(1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), (90, 'xc'), (50, 'l'), (40, 'xl'), (10, 'x'), (9, 'ix'), (5, 'v'), (4, 'iv'), (1, 'i')];
    var number = value;
    final buffer = StringBuffer();
    for (final (amount, numeral) in numerals) {
      while (number >= amount) {
        buffer.write(numeral);
        number -= amount;
      }
    }
    return buffer.toString();
  }

  static String marker(bool ordered, int depth, int index, int start) {
    if (!ordered) return const ['•', '◦', '▪'][depth % 3];
    final number = start + index;
    return switch (depth % 3) {
      0 => '$number.',
      1 => '${alphabetic(number)}.',
      _ => '${roman(number)}.',
    };
  }

  Widget list(Node node, int position, BlockContext context) {
    final ordered = node.type.name == 'orderedList';
    final depth = ordered ? context.orderedDepth : context.bulletDepth;
    final start = (node.attrs['start'] as num? ?? 1).toInt();
    final nested = ordered ? context.copyWith(orderedDepth: depth + 1, checked: false) : context.copyWith(bulletDepth: depth + 1, checked: false);
    return column(children(node, position + 1, nested, marker: (index) => marker(ordered, depth, index, start)));
  }

  Widget listRow(Widget item, String marker, TextStyle style) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 25.6,
        child: Padding(
          padding: const EdgeInsets.only(top: 2, right: 6),
          child: Text(marker, textAlign: TextAlign.right, style: style.copyWith(decoration: TextDecoration.none)),
        ),
      ),
      Expanded(child: Padding(padding: const EdgeInsets.only(left: 1.6), child: item)),
    ]);
  }

  Widget taskItem(Node node, int position, BlockContext context) {
    final checked = node.attrs['checked'] == true;
    final id = node.attrs['id'] as String? ?? '';
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: SizedBox(
          height: 24,
          child: Center(
            child: TaskCheckbox(key: FotionKeys.checkbox(id), checked: checked, onTap: editor.editable ? () => view.toggleTask(position) : null),
          ),
        ),
      ),
      const SizedBox(width: 6),
      Expanded(child: column(children(node, position + 1, context.copyWith(paragraphPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3), checked: checked)))),
    ]);
  }

  Widget details(Node node, int position, BlockContext context) {
    final open = view.isToggleOpenAt(position);
    final id = node.attrs['id'] as String? ?? '';
    final summary = node.childCount > 0 ? node.child(0) : null;
    final content = node.childCount > 1 ? node.child(1) : null;
    final nested = context.copyWith(checked: false);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 3), child: ToggleButton(key: FotionKeys.toggle(id), open: open, onTap: () => view.toggleDetails(position))),
      const SizedBox(width: 2),
      Expanded(
        child: column([
          if (summary != null) block(summary, position + 1, nested),
          if (content != null && open) block(content, position + 1 + summary!.nodeSize, nested),
        ]),
      ),
    ]);
  }

  Widget callout(Node node, int position, BlockContext context) {
    final token = ColorToken.parse(node.attrs['color']) ?? ColorToken.gray;
    final id = node.attrs['id'] as String? ?? '';
    final block = controller(node, position);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 16, 16, 16),
      decoration: BoxDecoration(
        color: theme.backgroundColor(token),
        borderRadius: BorderRadius.circular(10),
        border: token == ColorToken.defaultColor ? Border.all(color: theme.border) : null,
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Builder(builder: (iconContext) {
            return PointerTap(
              key: FotionKeys.calloutIcon(id),
              onTap: editor.editable && view.widget.hooks.onCalloutIcon != null ? () => view.widget.hooks.onCalloutIcon!(block, globalRect(iconContext)) : null,
              child: SizedBox.square(dimension: 24, child: Center(child: Text('${node.attrs['icon'] ?? ''}', style: const TextStyle(fontSize: 18, height: 24 / 18)))),
            );
          }),
        ),
        const SizedBox(width: 8),
        Expanded(child: column(children(node, position + 1, context.copyWith(paragraphPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1), checked: false)))),
      ]),
    );
  }

  static Rect globalRect(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize ? Rect.zero : box.localToGlobal(Offset.zero) & box.size;
  }

  Widget custom(FotionBlock definition, Node node, int position, BlockContext context, {required bool selected}) {
    Widget Function(BuildContext context)? content;
    if (definition.content == BlockContent.inline) {
      content = (buildContext) => textBlock(node, position, context.style, context.paragraphPadding);
    } else if (definition.content == BlockContent.blocks) {
      content = (buildContext) => column(children(node, position + 1, context.copyWith(checked: false)));
    }
    final block = controller(node, position, content: content, context: context);
    final builder = definition.widgetBuilder;
    Widget body;
    if (builder != null) {
      body = Builder(builder: (buildContext) => builder(buildContext, block));
    } else if (content != null) {
      body = Builder(builder: content);
    } else {
      body = InlineChip(child: Text(definition.renderText?.call(node.attrs) ?? definition.name));
    }
    body = FotionBlockScope(controller: block, child: body);
    if (definition.isAtom || definition.stopEvent != null) {
      body = StopEventRegion(stops: (type) => definition.stopsEvent(BlockEvent(type)), atom: definition.isAtom && node.isBlock ? position : null, child: body);
    }
    return FotionBlockWrapper(definition: definition, selected: nodeSelected(position), highlighted: spansBlocks, child: body);
  }

  Widget atom(Node node, int position) {
    switch (node.type.name) {
      case 'date':
        return dateChip(node, position);
      case 'unsupportedInline':
        return UnsupportedChip(label: unsupportedLabel(node));
    }
    final definition = FotionBlock.of(node.type);
    if (definition != null) return custom(definition, node, position, root, selected: nodeSelected(position));
    return InlineChip(child: Text(node.type.name));
  }

  Widget dateChip(Node node, int position) {
    final value = node.attrs['date'] as String?;
    final config = Mentions.dateConfig(editor);
    final locale = config?.locale() ?? view.widget.labels.locale.languageTag;
    final text = value == null ? '' : DateQuery.format(value, node.attrs['time'] as String?, locale, labels, config?.today() ?? DateTime.now());
    final style = TextStyle(color: theme.textSecondary);
    final hook = view.widget.hooks.onDateChip;
    return Builder(builder: (chipContext) {
      return PointerTap(
        key: FotionKeys.dateChip(position),
        onTap: editor.editable && hook != null ? () => hook(controller(node, position), globalRect(chipContext)) : null,
        child: InlineChip(
          child: Text.rich(TextSpan(style: style, children: [
            TextSpan(text: '@', style: TextStyle(color: theme.textSecondary.withValues(alpha: theme.textSecondary.a * 0.6))),
            TextSpan(text: text),
          ])),
        ),
      );
    });
  }

  Widget textBlock(Node node, int position, TextStyle style, EdgeInsets padding) {
    final contentStart = position + 1;
    final contentEnd = contentStart + node.content.size;
    final selection = state.selection;
    final placeholder = placeholders[position];
    final caretLine = placeholder != null && EditorViewState.touchPlatform && placeholder.kind == PlaceholderKind.paragraph && placeholder.inside(focused: editor.focused, selectionHead: selection.head);
    final showPlaceholder = placeholder != null && !caretLine && placeholder.visible(focused: editor.focused, selectionHead: selection.head);
    final inline = [
      for (final decoration in decorations)
        if (decoration.kind == DecorationKind.inline && decoration.to >= contentStart && decoration.from <= contentEnd) decoration,
    ];
    final spans = InlineSpans(theme: theme, decorations: inline, atomBuilder: atom)
        .build(node, contentStart, showPlaceholder ? style.copyWith(color: theme.placeholder, decoration: TextDecoration.none) : style, placeholder: showPlaceholder ? placeholder.textFor(focused: editor.focused, selectionHead: selection.head) : null);
    int? selectionStart;
    int? selectionEnd;
    if (!spansBlocks && selection is pm.TextSelection && !selection.empty && selection.to >= contentStart && selection.from <= contentEnd) {
      selectionStart = math.max(selection.from, contentStart) - contentStart;
      selectionEnd = math.min(selection.to, contentEnd) - contentStart;
    }
    final head = selection.resolvedHead;
    final caret = editor.focused && editor.editable && selection is pm.TextSelection && selection.empty && identical(head.parent, node) && head.pos >= contentStart && head.pos <= contentEnd
        ? head.pos - contentStart
        : null;
    final paint = TextBlockPaint(
      selectionStart: selectionStart,
      selectionEnd: selectionEnd,
      caret: caret,
      selectionColor: theme.selection,
      caretColor: FotionThemeData.accent,
      caretVisible: caret != null ? view.caretVisible : null,
      placeholder: showPlaceholder,
    );
    Widget result = Padding(
      padding: padding,
      child: TextBlockRender(
        registry: view.registry,
        node: node,
        position: position,
        decoration: paint,
        child: RichText(text: spans, textScaler: MediaQuery.maybeTextScalerOf(view.context) ?? TextScaler.noScaling),
      ),
    );
    final uploads = [
      for (final decoration in decorations)
        if (decoration.kind == DecorationKind.widget && decoration.payload is UploadPlaceholder && decoration.from >= contentStart && decoration.from <= contentEnd)
          UploadPlaceholderView(key: ValueKey(decoration.key), placeholder: decoration.payload as UploadPlaceholder),
    ];
    if (uploads.isNotEmpty) result = column([...uploads, result]);
    return result;
  }
}

class GapCursorLine extends StatelessWidget {
  final ValueListenable<bool> visible;
  final Color color;

  const GapCursorLine({super.key = FotionKeys.gapCursor, required this.visible, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 0,
      child: OverflowBox(
        alignment: Alignment.topLeft,
        maxHeight: 2,
        child: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, value, child) => Opacity(opacity: value ? 1 : 0, child: Container(width: 20, height: 1, color: color)),
        ),
      ),
    );
  }
}

class StickyBlock extends SingleChildRenderObjectWidget {
  final BlockSticky edge;
  final Color background;

  const StickyBlock({super.key, required this.edge, required this.background, super.child});

  @override
  RenderStickyBlock createRenderObject(BuildContext context) => RenderStickyBlock(edge, background, Scrollable.maybeOf(context)?.position);

  @override
  void updateRenderObject(BuildContext context, RenderStickyBlock renderObject) {
    renderObject
      ..edge = edge
      ..background = background
      ..scroll = Scrollable.maybeOf(context)?.position;
  }
}
