import 'package:flutter/widgets.dart' hide Decoration;

import '../core/decoration.dart';
import '../model/model.dart';
import '../theme/colors.dart';
import '../theme/theme.dart';

class InlineSpans {
  static const Set<String> queryClasses = {'votion-slash-query', 'votion-mention-query'};

  final FotionThemeData theme;
  final List<Decoration> decorations;
  final Widget Function(Node node, int position) atomBuilder;

  const InlineSpans({required this.theme, required this.decorations, required this.atomBuilder});

  static TextStyle monospace(TextStyle style, double scale) => style.copyWith(
        fontFamily: FotionThemeData.monospaceFamilyFallback.first,
        fontFamilyFallback: FotionThemeData.monospaceFamilyFallback,
        fontSize: (style.fontSize ?? FotionThemeData.fontSize) * scale,
      );

  static TextStyle markStyle(TextStyle style, List<Mark> marks, FotionThemeData theme) {
    var result = style;
    final decorations = <TextDecoration>[if (style.decoration != null) style.decoration!];
    for (final mark in marks) {
      switch (mark.type.name) {
        case 'bold':
          result = result.copyWith(fontWeight: FontWeight.w600);
        case 'italic':
          result = result.copyWith(fontStyle: FontStyle.italic);
        case 'underline':
          decorations.add(TextDecoration.underline);
        case 'strike':
          decorations.add(TextDecoration.lineThrough);
        case 'code':
          result = monospace(result, 0.85).copyWith(color: FotionThemeData.inlineCode, backgroundColor: FotionThemeData.inlineCodeBackground);
        case 'link':
          decorations.add(TextDecoration.underline);
          result = result.copyWith(decorationColor: theme.textTertiary);
        case 'textColor':
          final token = ColorToken.parse(mark.attrs['color']);
          if (token != null) result = result.copyWith(color: theme.textColor(token));
        case 'highlight':
          final token = ColorToken.parse(mark.attrs['color']);
          if (token != null) result = result.copyWith(backgroundColor: theme.backgroundColor(token));
      }
    }
    if (decorations.isNotEmpty) result = result.copyWith(decoration: TextDecoration.combine(decorations));
    return result;
  }

  TextStyle decorated(TextStyle style, int from, int to) {
    for (final decoration in decorations) {
      if (decoration.kind != DecorationKind.inline || decoration.from > from || decoration.to < to) continue;
      if (decoration.classes.any(queryClasses.contains)) style = style.copyWith(backgroundColor: theme.hover);
    }
    return style;
  }

  List<int> boundaries(int from, int to) {
    final points = <int>{from, to};
    for (final decoration in decorations) {
      if (decoration.kind != DecorationKind.inline) continue;
      if (decoration.from > from && decoration.from < to) points.add(decoration.from);
      if (decoration.to > from && decoration.to < to) points.add(decoration.to);
    }
    return points.toList()..sort();
  }

  InlineSpan build(Node textblock, int contentStart, TextStyle style, {String? placeholder}) {
    if (textblock.content.size == 0) {
      return TextSpan(style: style, text: placeholder ?? '', children: null);
    }
    final children = <InlineSpan>[];
    textblock.forEach((child, offset, index) {
      final start = contentStart + offset;
      if (child.isText) {
        final base = markStyle(style, child.marks, theme);
        final text = child.text!;
        final points = boundaries(start, start + text.length);
        for (var point = 0; point + 1 < points.length; point++) {
          children.add(TextSpan(text: text.substring(points[point] - start, points[point + 1] - start), style: decorated(base, points[point], points[point + 1])));
        }
      } else if (child.type.name == 'hardBreak') {
        children.add(TextSpan(text: '\n', style: markStyle(style, child.marks, theme)));
      } else {
        children.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          style: markStyle(style, child.marks, theme),
          child: DefaultTextStyle.merge(style: const TextStyle(height: FotionThemeData.inlineLineHeight), child: atomBuilder(child, start)),
        ));
      }
    });
    return TextSpan(style: style, children: children);
  }
}
