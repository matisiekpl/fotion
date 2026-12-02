import 'diff.dart';
import 'node.dart';
import 'schema.dart';

typedef NodeVisitor = bool? Function(Node node, int position, Node? parent, int index);

class Fragment {
  final List<Node> content;
  final int size;

  Fragment(this.content, [int? size]) : size = size ?? Fragment.sumSizes(content);

  static int sumSizes(List<Node> content) {
    var total = 0;
    for (final node in content) {
      total += node.nodeSize;
    }
    return total;
  }

  static final Fragment empty = Fragment(const <Node>[], 0);

  void nodesBetween(int from, int to, NodeVisitor visitor, [int nodeStart = 0, Node? parent]) {
    for (var index = 0, position = 0; position < to; index++) {
      final child = content[index];
      final end = position + child.nodeSize;
      if (end > from && visitor(child, nodeStart + position, parent, index) != false && child.content.size > 0) {
        final start = position + 1;
        child.nodesBetween(
          from - start < 0 ? 0 : from - start,
          child.content.size < to - start ? child.content.size : to - start,
          visitor,
          nodeStart + start,
        );
      }
      position = end;
    }
  }

  void descendants(NodeVisitor visitor) {
    nodesBetween(0, size, visitor);
  }

  String textBetween(int from, int to, [String? blockSeparator, Object? leafText]) {
    final buffer = StringBuffer();
    var first = true;
    nodesBetween(from, to, (node, position, parent, index) {
      String nodeText;
      if (node.isText) {
        final text = node.text!;
        final start = (from > position ? from : position) - position;
        final end = (to - position).clamp(0, text.length);
        nodeText = start < end ? text.substring(start, end) : '';
      } else if (!node.isLeaf) {
        nodeText = '';
      } else if (leafText != null && leafText != '') {
        nodeText = leafText is String Function(Node) ? leafText(node) : leafText as String;
      } else if (node.type.spec.leafText != null) {
        nodeText = node.type.spec.leafText!(node);
      } else {
        nodeText = '';
      }
      if (node.isBlock && ((node.isLeaf && nodeText.isNotEmpty) || node.isTextblock) && blockSeparator != null && blockSeparator.isNotEmpty) {
        if (first) {
          first = false;
        } else {
          buffer.write(blockSeparator);
        }
      }
      buffer.write(nodeText);
      return null;
    }, 0);
    return buffer.toString();
  }

  Fragment append(Fragment other) {
    if (other.size == 0) return this;
    if (size == 0) return other;
    final last = lastChild!;
    final first = other.firstChild!;
    final copy = List<Node>.of(content);
    var index = 0;
    if (last.isText && last.sameMarkup(first)) {
      copy[copy.length - 1] = (last as TextNode).withText(last.text + first.text!);
      index = 1;
    }
    for (; index < other.content.length; index++) {
      copy.add(other.content[index]);
    }
    return Fragment(copy, size + other.size);
  }

  Fragment cut(int from, [int? to]) {
    final end = to ?? size;
    if (from == 0 && end == size) return this;
    final result = <Node>[];
    var resultSize = 0;
    if (end > from) {
      for (var index = 0, position = 0; position < end; index++) {
        var child = content[index];
        final childEnd = position + child.nodeSize;
        if (childEnd > from) {
          if (position < from || childEnd > end) {
            if (child.isText) {
              final textLength = child.text!.length;
              child = child.cut(from - position < 0 ? 0 : from - position, textLength < end - position ? textLength : end - position);
            } else {
              final innerSize = child.content.size;
              child = child.cut(from - position - 1 < 0 ? 0 : from - position - 1, innerSize < end - position - 1 ? innerSize : end - position - 1);
            }
          }
          result.add(child);
          resultSize += child.nodeSize;
        }
        position = childEnd;
      }
    }
    return Fragment(result, resultSize);
  }

  Fragment cutByIndex(int from, int to) {
    if (from == to) return Fragment.empty;
    if (from == 0 && to == content.length) return this;
    return Fragment(content.sublist(from, to));
  }

  Fragment replaceChild(int index, Node node) {
    final current = content[index];
    if (identical(current, node)) return this;
    final copy = List<Node>.of(content);
    final newSize = size + node.nodeSize - current.nodeSize;
    copy[index] = node;
    return Fragment(copy, newSize);
  }

  Fragment addToStart(Node node) {
    return Fragment([node, ...content], size + node.nodeSize);
  }

  Fragment addToEnd(Node node) {
    return Fragment([...content, node], size + node.nodeSize);
  }

  bool eq(Fragment other) {
    if (content.length != other.content.length) return false;
    for (var index = 0; index < content.length; index++) {
      if (!content[index].eq(other.content[index])) return false;
    }
    return true;
  }

  Node? get firstChild => content.isNotEmpty ? content[0] : null;

  Node? get lastChild => content.isNotEmpty ? content[content.length - 1] : null;

  int get childCount => content.length;

  Node child(int index) {
    if (index < 0 || index >= content.length) throw RangeError('Index $index out of range for $this');
    return content[index];
  }

  Node? maybeChild(int index) {
    if (index < 0 || index >= content.length) return null;
    return content[index];
  }

  void forEach(void Function(Node node, int offset, int index) visitor) {
    for (var index = 0, offset = 0; index < content.length; index++) {
      final child = content[index];
      visitor(child, offset, index);
      offset += child.nodeSize;
    }
  }

  int? findDiffStart(Fragment other, [int position = 0]) {
    return FragmentDiff.findDiffStart(this, other, position);
  }

  ({int a, int b})? findDiffEnd(Fragment other, [int? position, int? otherPosition]) {
    return FragmentDiff.findDiffEnd(this, other, position ?? size, otherPosition ?? other.size);
  }

  ({int index, int offset}) findIndex(int position) {
    if (position == 0) return (index: 0, offset: position);
    if (position == size) return (index: content.length, offset: position);
    if (position > size || position < 0) throw RangeError('Position $position outside of fragment ($this)');
    for (var index = 0, currentPosition = 0;; index++) {
      final current = child(index);
      final end = currentPosition + current.nodeSize;
      if (end >= position) {
        if (end == position) return (index: index + 1, offset: end);
        return (index: index, offset: currentPosition);
      }
      currentPosition = end;
    }
  }

  @override
  String toString() => '<${toStringInner()}>';

  String toStringInner() => content.join(', ');

  List<Map<String, Object?>>? toJson() {
    return content.isNotEmpty ? [for (final node in content) node.toJson()] : null;
  }

  static Fragment fromJson(Schema schema, Object? value) {
    if (value == null) return Fragment.empty;
    if (value is! List) throw RangeError('Invalid input for Fragment.fromJSON');
    return Fragment.fromArray([for (final item in value) schema.nodeFromJson(item)]);
  }

  static Fragment fromArray(List<Node> array) {
    if (array.isEmpty) return Fragment.empty;
    List<Node>? joined;
    var total = 0;
    for (var index = 0; index < array.length; index++) {
      final node = array[index];
      total += node.nodeSize;
      if (index > 0 && node.isText && array[index - 1].sameMarkup(node)) {
        joined ??= array.sublist(0, index);
        joined[joined.length - 1] = (node as TextNode).withText(joined[joined.length - 1].text! + node.text);
      } else if (joined != null) {
        joined.add(node);
      }
    }
    return Fragment(joined ?? array, total);
  }

  static Fragment from(Object? nodes) {
    if (nodes == null) return Fragment.empty;
    if (nodes is Fragment) return nodes;
    if (nodes is List<Node>) return fromArray(nodes);
    if (nodes is List) return fromArray(nodes.cast<Node>());
    if (nodes is Node) return Fragment([nodes], nodes.nodeSize);
    throw RangeError('Can not convert $nodes to a Fragment');
  }
}
