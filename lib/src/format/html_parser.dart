import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../model/model.dart';
import 'spec.dart';

class HtmlParser {
  static final RegExp whitespaceRun = RegExp(r'[ \t\r\n\u000c]+');
  static final RegExp whitespaceOnly = RegExp(r'^[ \t\r\n\u000c]*$');
  static const Set<String> ignoredTags = {'script', 'style', 'head', 'title', 'meta', 'link', 'template'};

  final Schema schema;
  final List<(HtmlParseRule, NodeType)> nodeRules = [];
  final List<(HtmlParseRule, MarkType)> markRules = [];

  HtmlParser(this.schema) {
    for (final type in schema.nodes.values) {
      for (final rule in NodeFormat.of(type)?.parseRules ?? const <HtmlParseRule>[]) {
        nodeRules.add((rule, type));
      }
    }
    for (final type in schema.marks.values) {
      for (final rule in MarkFormat.of(type)?.parseRules ?? const <HtmlParseRule>[]) {
        markRules.add((rule, type));
      }
    }
    mergeSort(nodeRules);
    mergeSort(markRules);
  }

  static void mergeSort<T>(List<(HtmlParseRule, T)> rules) {
    final indexed = [for (var index = 0; index < rules.length; index++) (index, rules[index])];
    indexed.sort((first, second) {
      final byPriority = second.$2.$1.priority - first.$2.$1.priority;
      return byPriority != 0 ? byPriority : first.$1 - second.$1;
    });
    rules
      ..clear()
      ..addAll([for (final entry in indexed) entry.$2]);
  }

  static dom.Element parseBody(String html) {
    final fragment = html_parser.parseFragment(html);
    final body = dom.Element.tag('body');
    for (final node in List<dom.Node>.of(fragment.nodes)) {
      body.append(node);
    }
    removeNewlines(body);
    return body;
  }

  static final RegExp newlineOnly = RegExp(r'^(\n\s\s|\n)$');

  static void removeNewlines(dom.Node node) {
    for (final child in List<dom.Node>.of(node.nodes).reversed) {
      if (child is dom.Text && newlineOnly.hasMatch(child.data)) {
        child.remove();
      } else if (child is dom.Element) {
        removeNewlines(child);
      }
    }
  }

  Node parseDocument(String html, [NodeType? topType]) {
    final type = topType ?? schema.topNodeType;
    final body = parseBody(html);
    final content = fit(type, collect(body.nodes, Mark.none, type, false), false);
    return type.createAndFill(null, content) ?? type.createAndFill()!;
  }

  Fragment parseFragment(String html, [NodeType? context]) {
    final type = context ?? schema.topNodeType;
    final body = parseBody(html);
    return fit(type, collect(body.nodes, Mark.none, type, false), false, fill: false);
  }

  Slice parseSlice(String html) => Slice.maxOpen(parseFragment(html));

  (HtmlParseRule, NodeType, Attrs)? matchNode(dom.Element element) {
    for (final (rule, type) in nodeRules) {
      if (!rule.accepts(element)) continue;
      final attributes = rule.attributes == null ? <String, Object?>{} : rule.attributes!(element);
      if (attributes == null) continue;
      final attrs = Map<String, Object?>.of(attributes);
      if (type.attrs.containsKey('id') && !attrs.containsKey('id')) attrs['id'] = element.attributes['data-id'];
      attrs.removeWhere((name, value) => !type.attrs.containsKey(name));
      return (rule, type, attrs);
    }
    return null;
  }

  List<Node> collect(List<dom.Node> nodes, List<Mark> marks, NodeType context, bool preserve) {
    final result = <Node>[];
    for (final child in nodes) {
      if (child is dom.Text) {
        var text = child.data;
        if (!preserve) {
          text = text.replaceAll(whitespaceRun, ' ');
          if (whitespaceOnly.hasMatch(text) && !context.inlineContent && marks.isEmpty) continue;
        }
        if (text.isEmpty) continue;
        result.add(schema.text(text, marks));
      } else if (child is dom.Element) {
        result.addAll(collectElement(child, marks, context, preserve));
      }
    }
    return result;
  }

  List<Node> collectElement(dom.Element element, List<Mark> marks, NodeType context, bool preserve) {
    final tag = element.localName ?? '';
    if (ignoredTags.contains(tag)) return const [];
    final matched = matchNode(element);
    if (matched != null) {
      final (rule, type, attrs) = matched;
      if (type.isLeaf) return [type.create(attrs, null, type.isInline ? marks : null)];
      final inner = fit(type, collect(rule.skipContent ? const [] : element.nodes, Mark.none, type, preserve || rule.preserveWhitespace), preserve || rule.preserveWhitespace);
      final node = type.createAndFill(attrs, inner) ?? type.createAndFill(attrs);
      return node == null ? const [] : [node];
    }
    var current = marks;
    for (final (rule, type) in markRules) {
      if (!rule.accepts(element)) continue;
      final attributes = rule.attributes == null ? <String, Object?>{} : rule.attributes!(element);
      if (attributes == null) continue;
      current = type.create(attributes).addToSet(current);
    }
    return collect(element.nodes, current, context, preserve);
  }

  Fragment fit(NodeType parentType, List<Node> items, bool preserve, {bool fill = true}) {
    if (parentType.inlineContent) return fitInline(parentType, items, preserve);
    var match = parentType.contentMatch;
    final result = <Node>[];
    var index = 0;
    while (index < items.length) {
      final item = items[index];
      if (item.isInline) {
        var end = index;
        while (end < items.length && items[end].isInline) {
          end++;
        }
        final run = items.sublist(index, end);
        index = end;
        if (run.every((node) => node.isText && whitespaceOnly.hasMatch(node.text!))) continue;
        final wrapping = match.findWrapping(run.first.type);
        if (wrapping == null || wrapping.isEmpty) continue;
        final node = wrap(wrapping, run, preserve);
        if (node == null) continue;
        result.add(node);
        match = match.matchType(node.type) ?? match;
        continue;
      }
      final direct = match.matchType(item.type);
      if (direct != null) {
        result.add(item);
        match = direct;
        index++;
        continue;
      }
      final before = match.fillBefore(Fragment.from(item));
      if (before != null) {
        final placed = before.append(Fragment.from(item));
        final next = match.matchFragment(placed);
        if (next != null) {
          result.addAll(placed.content);
          match = next;
          index++;
          continue;
        }
      }
      final wrapping = match.findWrapping(item.type);
      if (wrapping != null && wrapping.isNotEmpty) {
        var end = index + 1;
        while (end < items.length && match.matchType(items[end].type) == null) {
          end++;
        }
        final node = wrap(wrapping, items.sublist(index, end), preserve);
        index = end;
        if (node != null) {
          result.add(node);
          match = match.matchType(node.type) ?? match;
        }
        continue;
      }
      index++;
      if (!item.isTextblock && !item.isLeaf) items.insertAll(index, item.children);
    }
    if (fill) {
      final after = match.fillBefore(Fragment.empty, true);
      if (after != null) result.addAll(after.content);
    }
    return Fragment.fromArray(result);
  }

  Node? wrap(List<NodeType> wrapping, List<Node> content, bool preserve) {
    final innermost = wrapping.last;
    Node? node = innermost.createAndFill(null, fit(innermost, content, preserve));
    for (var index = wrapping.length - 2; index >= 0 && node != null; index--) {
      node = wrapping[index].createAndFill(null, node);
    }
    return node;
  }

  Fragment fitInline(NodeType parentType, List<Node> items, bool preserve) {
    final flattened = <Node>[];
    for (final item in items) {
      if (item.isInline) {
        flattened.add(item);
      } else if (item.inlineContent) {
        flattened.addAll(item.children);
      }
    }
    final result = <Node>[];
    var match = parentType.contentMatch;
    for (var node in flattened) {
      node = node.mark(parentType.allowedMarks(node.marks));
      if (node.isText && !preserve) {
        var text = node.text!;
        final last = result.isEmpty ? null : result.last;
        if (text.startsWith(' ') &&
            (last == null || last.type.name == 'hardBreak' || (last.isText && last.text!.endsWith(' ')))) {
          text = text.substring(1);
        }
        if (text.isEmpty) continue;
        node = schema.text(text, node.marks);
      }
      final next = match.matchType(node.type);
      if (next == null) {
        if (node.type.name == 'hardBreak' && parentType.spec.code) {
          final newline = schema.text('\n');
          result.add(newline);
        }
        continue;
      }
      match = next;
      result.add(node);
    }
    if (!preserve && result.isNotEmpty && result.last.isText) {
      final trimmed = result.last.text!.replaceFirst(RegExp(r'[ \t\r\n\u000c]+$'), '');
      if (trimmed.isEmpty) {
        result.removeLast();
      } else {
        result[result.length - 1] = schema.text(trimmed, result.last.marks);
      }
    }
    return Fragment.fromArray(result);
  }
}
