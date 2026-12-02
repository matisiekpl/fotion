import '../model/model.dart';
import 'spec.dart';

class HtmlTree {
  final String tag;
  final Map<String, String?> attributes;
  final List<Object> children = [];

  HtmlTree(this.tag, this.attributes);

  static const Set<String> voidElements = {
    'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr',
  };

  void write(StringBuffer buffer) {
    buffer.write('<$tag');
    attributes.forEach((name, value) {
      if (value != null) buffer.write(' $name="${HtmlSerializer.escapeAttribute(value)}"');
    });
    buffer.write('>');
    if (voidElements.contains(tag)) return;
    for (final child in children) {
      if (child is HtmlTree) {
        child.write(buffer);
      } else {
        buffer.write(HtmlSerializer.escapeText(child as String));
      }
    }
    buffer.write('</$tag>');
  }
}

class HtmlSerializer {
  static String escapeText(String text) {
    return text.replaceAll('&', '&amp;').replaceAll(' ', '&nbsp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  }

  static String escapeAttribute(String value) {
    return value.replaceAll('&', '&amp;').replaceAll(' ', '&nbsp;').replaceAll('"', '&quot;');
  }

  static String serializeDocument(Node document) => serializeFragment(document.content);

  static String serializeFragment(Fragment fragment) {
    final root = HtmlTree('root', const {});
    appendFragment(fragment, root);
    final buffer = StringBuffer();
    for (final child in root.children) {
      if (child is HtmlTree) {
        child.write(buffer);
      } else {
        buffer.write(escapeText(child as String));
      }
    }
    return buffer.toString();
  }

  static void appendFragment(Fragment fragment, HtmlTree target) {
    var top = target;
    final active = <(Mark, HtmlTree)>[];
    fragment.forEach((node, offset, index) {
      if (active.isNotEmpty || node.marks.isNotEmpty) {
        var keep = 0;
        var rendered = 0;
        while (keep < active.length && rendered < node.marks.length) {
          final next = node.marks[rendered];
          if (MarkFormat.of(next.type)?.toHtml == null) {
            rendered++;
            continue;
          }
          if (!next.eq(active[keep].$1) || !next.type.spec.spanning) break;
          keep++;
          rendered++;
        }
        while (keep < active.length) {
          top = active.removeLast().$2;
        }
        while (rendered < node.marks.length) {
          final added = node.marks[rendered++];
          final output = MarkFormat.of(added.type)?.toHtml?.call(added);
          if (output == null) continue;
          final built = build(output);
          active.add((added, top));
          top.children.add(built.$1);
          top = built.$2 ?? built.$1;
        }
      }
      top.children.addAll(serializeNode(node));
    });
  }

  static List<Object> serializeNode(Node node) {
    if (node.isText) return [node.text!];
    final output = NodeFormat.of(node.type)?.toHtml?.call(node);
    if (output == null) {
      final holder = HtmlTree('root', const {});
      appendFragment(node.content, holder);
      return holder.children;
    }
    final built = build(output);
    if (built.$2 != null) appendFragment(node.content, built.$2!);
    return [built.$1];
  }

  static (HtmlTree, HtmlTree?) build(HtmlOutput output) {
    final element = HtmlTree(output.tag, output.attributes);
    HtmlTree? hole;
    for (final child in output.children) {
      if (child is HtmlHole) {
        hole = element;
      } else if (child is HtmlOutput) {
        final inner = build(child);
        element.children.add(inner.$1);
        hole ??= inner.$2;
      } else if (child is String) {
        element.children.add(child);
      }
    }
    return (element, hole);
  }
}
