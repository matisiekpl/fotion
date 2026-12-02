import '../model/model.dart';
import 'spec.dart';

class MarkdownSerializer {
  static const String indentation = '  ';

  static String serialize(Node document) => MarkdownSerializer().renderNode(document, const MarkdownContext());

  static String export(Node document) => serialize(document).replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();

  String renderNode(Node node, MarkdownContext context) {
    if (node.isText) return node.text!;
    final renderer = NodeFormat.of(node.type)?.toMarkdown;
    if (renderer != null) return renderer(node, this, context);
    final text = NodeFormat.of(node.type)?.toText;
    if (node.isLeaf) return text != null ? text(node) : '';
    return renderChildren(node);
  }

  String renderChildren(Node node, [String separator = '']) => renderList(node.children, node, separator);

  String renderList(List<Node> nodes, Node? parent, [String separator = '']) {
    if (nodes.isNotEmpty && nodes.every((child) => child.isInline)) return renderInline(nodes, parent);
    final parts = <String>[];
    for (var index = 0; index < nodes.length; index++) {
      parts.add(renderNode(nodes[index], MarkdownContext(parent: parent, index: index, previous: index > 0 ? nodes[index - 1] : null)));
    }
    return parts.join(separator);
  }

  String renderChild(Node parent, int index) {
    final children = parent.children;
    return renderNode(children[index], MarkdownContext(parent: parent, index: index, previous: index > 0 ? children[index - 1] : null));
  }

  String renderInline(List<Node> nodes, Node? parent) {
    final buffer = StringBuffer();
    final active = <(Mark, String)>[];
    for (var index = 0; index < nodes.length; index++) {
      final node = nodes[index];
      final marks = [for (final mark in node.marks) if (MarkFormat.of(mark.type)?.toMarkdown != null) mark];
      var keep = 0;
      while (keep < active.length && keep < marks.length && active[keep].$1.eq(marks[keep])) {
        keep++;
      }
      while (active.length > keep) {
        buffer.write(active.removeLast().$2);
      }
      for (var markIndex = keep; markIndex < marks.length; markIndex++) {
        final delimiters = MarkFormat.of(marks[markIndex].type)!.toMarkdown!(marks[markIndex]);
        buffer.write(delimiters.$1);
        active.add((marks[markIndex], delimiters.$2));
      }
      buffer.write(renderNode(node, MarkdownContext(parent: parent, index: index, previous: index > 0 ? nodes[index - 1] : null)));
    }
    while (active.isNotEmpty) {
      buffer.write(active.removeLast().$2);
    }
    return buffer.toString();
  }

  String indent(String line) => '$indentation$line';

  String renderNested(Node node, String prefix, {bool indentMainContent = false, bool alignNestedToPrefix = false}) {
    if (node.childCount == 0) return '';
    final main = renderChild(node, 0);
    final mainLines = main.split('\n');
    final buffer = StringBuffer(prefix);
    buffer.write(indentMainContent ? [for (var index = 0; index < mainLines.length; index++) index == 0 ? mainLines[index] : indent(mainLines[index])].join('\n') : main);
    final nestedIndent = alignNestedToPrefix && prefix.length > indentation.length ? ' ' * prefix.length : indentation;
    for (var index = 1; index < node.childCount; index++) {
      final child = node.child(index);
      final content = renderChild(node, index);
      final indented = content.split('\n').map((line) => '$nestedIndent$line').join('\n');
      buffer.write(child.type.name == 'paragraph' ? '\n\n$indented' : '\n$indented');
    }
    return buffer.toString();
  }
}
