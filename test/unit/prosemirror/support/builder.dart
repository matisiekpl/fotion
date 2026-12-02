import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';

class NodeTagRegistry {
  static final Expando<Map<String, int>> registry = Expando<Map<String, int>>();
}

extension NodeTags on Node {
  Map<String, int> get tag => NodeTagRegistry.registry[this] ?? const <String, int>{};
}

class MarkedNodes {
  final List<Node> flat;
  final Map<String, int> tag;

  MarkedNodes(this.flat, this.tag);
}

class Flattened {
  final List<Node> nodes;
  final Map<String, int> tag;

  Flattened(this.nodes, this.tag);
}

class TestBuilders {
  static final RegExp tagPattern = RegExp(r'<(\w+)>');

  static List<Object?> collect(List<Object?> values) {
    var end = values.length;
    while (end > 0 && values[end - 1] == null) {
      end--;
    }
    return values.sublist(0, end);
  }

  static Flattened flatten(Schema schema, List<Object?> children, Node Function(Node node) mapper) {
    final result = <Node>[];
    final tag = <String, int>{};
    var position = 0;
    for (final child in children) {
      if (child is String) {
        var at = 0;
        final out = StringBuffer();
        for (final match in tagPattern.allMatches(child)) {
          out.write(child.substring(at, match.start));
          position += match.start - at;
          at = match.end;
          tag[match.group(1)!] = position;
        }
        out.write(child.substring(at));
        position += child.length - at;
        if (out.isNotEmpty) result.add(mapper(schema.text(out.toString())));
      } else if (child is MarkedNodes) {
        for (final entry in child.tag.entries) {
          tag[entry.key] = entry.value + position;
        }
        for (final node in child.flat) {
          final mapped = mapper(node);
          position += mapped.nodeSize;
          result.add(mapped);
        }
      } else if (child is NodeBuilder) {
        final mapped = mapper(child.type.create(child.attrs));
        position += mapped.nodeSize;
        result.add(mapped);
      } else if (child is Node) {
        for (final entry in child.tag.entries) {
          tag[entry.key] = entry.value + (child.isText ? 0 : 1) + position;
        }
        final mapped = mapper(child);
        position += mapped.nodeSize;
        result.add(mapped);
      } else {
        throw ArgumentError('Unsupported child $child');
      }
    }
    return Flattened(result, tag);
  }

  static Attrs? takeAttrs(Attrs? attrs, List<Object?> arguments) {
    if (arguments.isEmpty || arguments[0] is! Map) return attrs;
    final given = (arguments.removeAt(0) as Map).cast<String, Object?>();
    if (attrs == null) return given;
    return {...attrs, ...given};
  }
}

class NodeBuilder {
  final NodeType type;
  final Attrs? attrs;

  NodeBuilder(this.type, [this.attrs]);

  Node call([
    Object? first,
    Object? second,
    Object? third,
    Object? fourth,
    Object? fifth,
    Object? sixth,
    Object? seventh,
    Object? eighth,
    Object? ninth,
    Object? tenth,
    Object? eleventh,
    Object? twelfth,
  ]) {
    final arguments = TestBuilders.collect([first, second, third, fourth, fifth, sixth, seventh, eighth, ninth, tenth, eleventh, twelfth]);
    final ownAttrs = TestBuilders.takeAttrs(attrs, arguments);
    final flattened = TestBuilders.flatten(type.schema, arguments, (node) => node);
    final node = type.create(ownAttrs, flattened.nodes);
    if (flattened.tag.isNotEmpty) NodeTagRegistry.registry[node] = flattened.tag;
    return node;
  }
}

class MarkBuilder {
  final MarkType type;
  final Attrs? attrs;

  MarkBuilder(this.type, [this.attrs]);

  MarkedNodes call([
    Object? first,
    Object? second,
    Object? third,
    Object? fourth,
    Object? fifth,
    Object? sixth,
    Object? seventh,
    Object? eighth,
    Object? ninth,
    Object? tenth,
  ]) {
    final arguments = TestBuilders.collect([first, second, third, fourth, fifth, sixth, seventh, eighth, ninth, tenth]);
    final mark = type.create(TestBuilders.takeAttrs(attrs, arguments));
    final flattened = TestBuilders.flatten(type.schema, arguments, (node) {
      final newMarks = mark.addToSet(node.marks);
      return newMarks.length > node.marks.length ? node.mark(newMarks) : node;
    });
    return MarkedNodes(flattened.nodes, flattened.tag);
  }
}

class NodeMatcher extends Matcher {
  final Node expected;

  NodeMatcher(this.expected);

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) => item is Node && item.eq(expected);

  @override
  Description describe(Description description) => description.add(expected.toString());
}

Matcher equalsNode(Node expected) => NodeMatcher(expected);

class SliceMatcher extends Matcher {
  final Slice expected;

  SliceMatcher(this.expected);

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) => item is Slice && item.eq(expected);

  @override
  Description describe(Description description) => description.add(expected.toString());
}

Matcher equalsSlice(Slice expected) => SliceMatcher(expected);
