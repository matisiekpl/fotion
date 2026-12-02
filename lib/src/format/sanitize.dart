import '../model/model.dart';

typedef JsonContent = Map<String, Object?>;

class ContentSanitizer {
  static const Set<String> unsupportedTypes = {'unsupported', 'unsupportedInline'};

  static JsonContent wrapUnknown(JsonContent node, bool inline) {
    return {
      'type': inline ? 'unsupportedInline' : 'unsupported',
      'attrs': {'originalType': node['type'], 'data': node},
    };
  }

  static bool hasUnknownMark(JsonContent node, Schema schema) {
    final marks = node['marks'];
    if (marks is! List) return false;
    return marks.any((mark) => mark is! Map || !schema.marks.containsKey(mark['type']));
  }

  static JsonContent sanitizeNode(JsonContent node, Schema schema, bool inline) {
    final type = schema.nodes[node['type']];
    if (type == null) return wrapUnknown(node, inline);
    if (node['type'] == 'text') return hasUnknownMark(node, schema) ? wrapUnknown(node, true) : node;
    final content = node['content'];
    if (content is! List) return node;
    return {
      ...node,
      'content': [
        for (final child in content)
          child is Map ? sanitizeNode(child.cast<String, Object?>(), schema, type.inlineContent) : child,
      ],
    };
  }

  static JsonContent sanitize(JsonContent content, Schema schema) => sanitizeNode(content, schema, false);

  static JsonContent restore(JsonContent content) {
    if (unsupportedTypes.contains(content['type'])) {
      final attrs = content['attrs'];
      final data = attrs is Map ? attrs['data'] : null;
      return data is Map ? data.cast<String, Object?>() : content;
    }
    final children = content['content'];
    if (children is! List) return content;
    return {
      ...content,
      'content': [for (final child in children) child is Map ? restore(child.cast<String, Object?>()) : child],
    };
  }

  static bool containsUnsupported(JsonContent content) {
    if (unsupportedTypes.contains(content['type'])) return true;
    final children = content['content'];
    if (children is! List) return false;
    return children.any((child) => child is Map && containsUnsupported(child.cast<String, Object?>()));
  }
}
