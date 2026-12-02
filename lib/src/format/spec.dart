import 'package:html/dom.dart' as dom;

import '../model/model.dart';
import 'markdown_serializer.dart';

class HtmlHole {
  const HtmlHole();
}

class HtmlOutput {
  static const HtmlHole hole = HtmlHole();

  final String tag;
  final Map<String, String?> attributes;
  final List<Object> children;

  const HtmlOutput(this.tag, [this.attributes = const {}, this.children = const []]);

  static Map<String, String?> idAttributes(Node node) {
    final id = node.attrs['id'];
    return id is String && id.isNotEmpty ? {'data-id': id} : const {};
  }
}

class HtmlParseRule {
  final String tag;
  final bool Function(dom.Element element)? matches;
  final Attrs? Function(dom.Element element)? attributes;
  final int priority;
  final bool preserveWhitespace;
  final bool skipContent;

  const HtmlParseRule(
    this.tag, {
    this.matches,
    this.attributes,
    this.priority = 50,
    this.preserveWhitespace = false,
    this.skipContent = false,
  });

  bool accepts(dom.Element element) => element.localName == tag && (matches == null || matches!(element));
}

class MarkdownContext {
  final Node? parent;
  final int index;
  final Node? previous;

  const MarkdownContext({this.parent, this.index = 0, this.previous});
}

typedef NodeMarkdownRenderer = String Function(Node node, MarkdownSerializer serializer, MarkdownContext context);

class NodeFormat {
  static const String key = 'fotion.format';

  final HtmlOutput Function(Node node)? toHtml;
  final List<HtmlParseRule> parseRules;
  final NodeMarkdownRenderer? toMarkdown;
  final String Function(Node node)? toText;

  const NodeFormat({this.toHtml, this.parseRules = const [], this.toMarkdown, this.toText});

  static NodeFormat? of(NodeType type) => type.spec.extra[key] as NodeFormat?;
}

class MarkFormat {
  static const String key = 'fotion.format';

  final HtmlOutput Function(Mark mark)? toHtml;
  final List<HtmlParseRule> parseRules;
  final (String, String) Function(Mark mark)? toMarkdown;

  const MarkFormat({this.toHtml, this.parseRules = const [], this.toMarkdown});

  static MarkFormat? of(MarkType type) => type.spec.extra[key] as MarkFormat?;
}

class AttributeValues {
  static final RegExp numeric = RegExp(r'^[+-]?(?:\d*\.)?\d+$');

  static Object? fromString(String? value) {
    if (value == null) return null;
    if (numeric.hasMatch(value)) return num.parse(value);
    if (value == 'true') return true;
    if (value == 'false') return false;
    return value;
  }

  static int? integer(String? value) => value == null ? null : int.tryParse(value.trim());
}
