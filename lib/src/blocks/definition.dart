import 'dart:convert';

import 'package:html/dom.dart' as dom;

import '../core/editor.dart';
import '../core/extension.dart';
import '../format/markdown_serializer.dart';
import '../format/spec.dart';
import '../model/model.dart';
import '../view/scope.dart';

enum BlockKind { block, inline }

enum BlockContent { none, inline, blocks }

enum BlockPlacement { flow, pinnedStart, pinnedEnd }

enum BlockSticky { none, top, bottom }

enum BlockAttributeType { string, number, boolean, json }

class BlockAttribute {
  final Object? defaultValue;
  final BlockAttributeType? declaredType;

  const BlockAttribute(this.defaultValue, {BlockAttributeType? type}) : declaredType = type;

  BlockAttributeType get type {
    if (declaredType != null) return declaredType!;
    final value = defaultValue;
    if (value is String) return BlockAttributeType.string;
    if (value is num) return BlockAttributeType.number;
    if (value is bool) return BlockAttributeType.boolean;
    return BlockAttributeType.json;
  }

  static String? encode(Object? value, BlockAttributeType type) {
    if (value == null) return null;
    if (type == BlockAttributeType.json) return jsonEncode(value);
    if (value is double && value == value.roundToDouble() && value.isFinite) return value.toInt().toString();
    return value.toString();
  }

  Object? decode(String? raw) {
    if (raw == null) return defaultValue;
    switch (type) {
      case BlockAttributeType.string:
        return raw;
      case BlockAttributeType.number:
        final trimmed = raw.trim();
        if (trimmed.isEmpty) return 0;
        return num.tryParse(trimmed) ?? defaultValue;
      case BlockAttributeType.boolean:
        return raw == 'true';
      case BlockAttributeType.json:
        try {
          return jsonDecode(raw);
        } on FormatException {
          return raw;
        }
    }
  }
}

class LocalizedText {
  final String? text;
  final Map<String, String> translations;

  const LocalizedText(String this.text) : translations = const {};

  const LocalizedText.translated(this.translations) : text = null;

  String resolve(String locale) {
    if (text != null) return text!;
    return translations[locale] ?? translations['en'] ?? (translations.isEmpty ? '' : translations.values.first);
  }
}

class BlockEvent {
  final String type;
  final Object? original;

  const BlockEvent(this.type, [this.original]);
}

class BlockInsertContext {
  final EditorCore editor;
  final ({int from, int to}) range;
  final void Function([Attrs attributes]) insert;

  const BlockInsertContext(this.editor, this.range, this.insert);
}

class BlockSlash {
  final LocalizedText title;
  final LocalizedText? description;
  final Object? icon;
  final List<String> keywords;
  final String? group;
  final void Function(BlockInsertContext context)? onInsert;

  const BlockSlash({required this.title, this.description, this.icon, this.keywords = const [], this.group, this.onInsert});
}

class BlockMenuContext {
  final EditorCore editor;
  final Node node;
  final int position;

  const BlockMenuContext(this.editor, this.node, this.position);
}

class BlockMenuAction {
  final String id;
  final LocalizedText label;
  final Object? icon;
  final void Function(BlockMenuContext context) run;

  const BlockMenuAction({required this.id, required this.label, this.icon, required this.run});
}

typedef BlockMarkdownSerializer = String Function(Node node, MarkdownSerializer helpers);

class FotionBlock {
  static final RegExp namePattern = RegExp(r'^[a-z][a-zA-Z0-9]*$');
  static const String optionKey = 'fotion.block';

  final String name;
  final BlockKind kind;
  final BlockContent content;
  final Map<String, BlockAttribute> attrs;
  final BlockPlacement requestedPlacement;
  final bool pinnedNeighbour;
  final BlockSticky requestedSticky;
  final bool locked;
  final bool? requestedDraggable;
  final bool selectable;
  final bool Function(BlockEvent event)? stopEvent;
  final BlockSlash? slash;
  final List<BlockMenuAction> menu;
  final String Function(Attrs attributes)? renderText;
  final BlockMarkdownSerializer? markdownSerialize;
  final String? htmlTag;
  final FotionBlockBuilder? widgetBuilder;

  FotionBlock({
    required this.name,
    this.kind = BlockKind.block,
    this.content = BlockContent.none,
    this.attrs = const {},
    BlockPlacement placement = BlockPlacement.flow,
    this.pinnedNeighbour = false,
    BlockSticky sticky = BlockSticky.none,
    this.locked = false,
    bool? draggable,
    this.selectable = true,
    this.stopEvent,
    this.slash,
    this.menu = const [],
    this.renderText,
    this.markdownSerialize,
    this.htmlTag,
    this.widgetBuilder,
  })  : requestedPlacement = placement,
        requestedSticky = sticky,
        requestedDraggable = draggable {
    if (!namePattern.hasMatch(name)) throw ArgumentError('fotion: block name "$name" must be camelCase and start with a letter');
    if (kind == BlockKind.inline && content == BlockContent.blocks) {
      throw ArgumentError('fotion: inline block "$name" cannot contain blocks');
    }
  }

  BlockPlacement get placement => kind == BlockKind.inline ? BlockPlacement.flow : requestedPlacement;

  BlockSticky get sticky => kind == BlockKind.inline ? BlockSticky.none : requestedSticky;

  bool get draggable => !locked && (requestedDraggable ?? kind == BlockKind.block);

  bool get isAtom => content == BlockContent.none;

  bool get isPinned => placement != BlockPlacement.flow;

  String get tag => htmlTag ?? (kind == BlockKind.inline ? 'span' : 'div');

  bool stopsEvent(BlockEvent event) => stopEvent != null ? stopEvent!(event) : isAtom;

  static String dataAttribute(String name) {
    return 'data-${name.replaceAllMapped(RegExp('[A-Z]'), (match) => '-${match.group(0)!.toLowerCase()}')}';
  }

  String? get contentExpression => switch (content) {
        BlockContent.none => null,
        BlockContent.inline => 'inline*',
        BlockContent.blocks => 'block+',
      };

  HtmlOutput toHtml(Node node) {
    final attributes = <String, String?>{'data-block': name, ...HtmlOutput.idAttributes(node)};
    attrs.forEach((attributeName, attribute) {
      attributes[dataAttribute(attributeName)] = BlockAttribute.encode(node.attrs[attributeName], attribute.type);
    });
    return HtmlOutput(tag, attributes, isAtom ? const [] : const [HtmlOutput.hole]);
  }

  Attrs parseAttributes(dom.Element element) {
    return {
      for (final entry in attrs.entries) entry.key: entry.value.decode(element.attributes[dataAttribute(entry.key)]),
    };
  }

  String toMarkdown(Node node, MarkdownSerializer serializer, MarkdownContext context) {
    if (markdownSerialize != null) return markdownSerialize!(node, serializer);
    if (!isAtom) return serializer.renderChildren(node);
    return renderText != null ? renderText!(node.attrs) : '';
  }

  NodeSpec get nodeSpec => NodeSpec(
        group: kind == BlockKind.inline ? 'inline' : 'block',
        inline: kind == BlockKind.inline,
        content: contentExpression,
        atom: isAtom,
        selectable: selectable,
        draggable: draggable,
        isolating: content == BlockContent.blocks,
        defining: content != BlockContent.none,
        attrs: {for (final entry in attrs.entries) entry.key: AttributeSpec(defaultValue: entry.value.defaultValue)},
        extra: {
          optionKey: this,
          NodeFormat.key: NodeFormat(
            toHtml: toHtml,
            parseRules: [
              HtmlParseRule(tag, matches: (element) => element.attributes['data-block'] == name, attributes: parseAttributes, priority: 100),
            ],
            toMarkdown: toMarkdown,
            toText: renderText != null ? (node) => renderText!(node.attrs) : (isAtom ? (node) => '' : null),
          ),
        },
      );

  FotionExtension get extension => FotionExtension(name: name, nodes: {name: nodeSpec}, options: {optionKey: this});

  static FotionBlock? of(NodeType type) => type.spec.extra[optionKey] as FotionBlock?;

  static bool isCustomContainer(Node node) => of(node.type) != null && !node.isAtom;
}
