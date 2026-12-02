import 'mark.dart';
import 'node.dart';

class ResolvedPos {
  final int pos;
  final List<Node> pathNodes;
  final List<int> pathIndices;
  final List<int> pathOffsets;
  final int parentOffset;
  final int depth;

  ResolvedPos(this.pos, this.pathNodes, this.pathIndices, this.pathOffsets, this.parentOffset) : depth = pathNodes.length - 1;

  int resolveDepth(int? value) {
    if (value == null) return depth;
    if (value < 0) return depth + value;
    return value;
  }

  Node get parent => node(depth);

  Node get doc => node(0);

  Node node([int? depth]) => pathNodes[resolveDepth(depth)];

  int index([int? depth]) => pathIndices[resolveDepth(depth)];

  int indexAfter([int? depth]) {
    final resolved = resolveDepth(depth);
    return index(resolved) + (resolved == this.depth && textOffset == 0 ? 0 : 1);
  }

  int start([int? depth]) {
    final resolved = resolveDepth(depth);
    return resolved == 0 ? 0 : pathOffsets[resolved - 1] + 1;
  }

  int end([int? depth]) {
    final resolved = resolveDepth(depth);
    return start(resolved) + node(resolved).content.size;
  }

  int before([int? depth]) {
    final resolved = resolveDepth(depth);
    if (resolved == 0) throw RangeError('There is no position before the top-level node');
    return resolved == this.depth + 1 ? pos : pathOffsets[resolved - 1];
  }

  int after([int? depth]) {
    final resolved = resolveDepth(depth);
    if (resolved == 0) throw RangeError('There is no position after the top-level node');
    return resolved == this.depth + 1 ? pos : pathOffsets[resolved - 1] + pathNodes[resolved].nodeSize;
  }

  int get textOffset => pos - pathOffsets[pathOffsets.length - 1];

  Node? get nodeAfter {
    final parentNode = parent;
    final childIndex = index(depth);
    if (childIndex == parentNode.childCount) return null;
    final offset = pos - pathOffsets[pathOffsets.length - 1];
    final child = parentNode.child(childIndex);
    return offset > 0 ? child.cut(offset) : child;
  }

  Node? get nodeBefore {
    final childIndex = index(depth);
    final offset = pos - pathOffsets[pathOffsets.length - 1];
    if (offset > 0) return parent.child(childIndex).cut(0, offset);
    return childIndex == 0 ? null : parent.child(childIndex - 1);
  }

  int posAtIndex(int index, [int? depth]) {
    final resolved = resolveDepth(depth);
    final ancestor = pathNodes[resolved];
    var position = resolved == 0 ? 0 : pathOffsets[resolved - 1] + 1;
    for (var childIndex = 0; childIndex < index; childIndex++) {
      position += ancestor.child(childIndex).nodeSize;
    }
    return position;
  }

  List<Mark> marks() {
    final parentNode = parent;
    final childIndex = index();
    if (parentNode.content.size == 0) return Mark.none;
    if (textOffset > 0) return parentNode.child(childIndex).marks;
    var main = parentNode.maybeChild(childIndex - 1);
    var other = parentNode.maybeChild(childIndex);
    if (main == null) {
      final swap = main;
      main = other;
      other = swap;
    }
    var result = main!.marks;
    for (var markIndex = 0; markIndex < result.length; markIndex++) {
      if (result[markIndex].type.spec.inclusive == false && (other == null || !result[markIndex].isInSet(other.marks))) {
        result = result[markIndex--].removeFromSet(result);
      }
    }
    return result;
  }

  List<Mark>? marksAcross(ResolvedPos resolvedEnd) {
    final after = parent.maybeChild(index());
    if (after == null || !after.isInline) return null;
    var result = after.marks;
    final next = resolvedEnd.parent.maybeChild(resolvedEnd.index());
    for (var markIndex = 0; markIndex < result.length; markIndex++) {
      if (result[markIndex].type.spec.inclusive == false && (next == null || !result[markIndex].isInSet(next.marks))) {
        result = result[markIndex--].removeFromSet(result);
      }
    }
    return result;
  }

  int sharedDepth(int position) {
    for (var level = depth; level > 0; level--) {
      if (start(level) <= position && end(level) >= position) return level;
    }
    return 0;
  }

  NodeRange? blockRange([ResolvedPos? other, bool Function(Node node)? predicate]) {
    final target = other ?? this;
    if (target.pos < pos) return target.blockRange(this);
    for (var level = depth - (parent.inlineContent || pos == target.pos ? 1 : 0); level >= 0; level--) {
      if (target.pos <= end(level) && (predicate == null || predicate(node(level)))) {
        return NodeRange(this, target, level);
      }
    }
    return null;
  }

  bool sameParent(ResolvedPos other) {
    return pos - parentOffset == other.pos - other.parentOffset;
  }

  ResolvedPos max(ResolvedPos other) => other.pos > pos ? other : this;

  ResolvedPos min(ResolvedPos other) => other.pos < pos ? other : this;

  @override
  String toString() {
    var result = '';
    for (var level = 1; level <= depth; level++) {
      result += '${result.isNotEmpty ? '/' : ''}${node(level).type.name}_${index(level - 1)}';
    }
    return '$result:$parentOffset';
  }

  static ResolvedPos resolve(Node document, int position) {
    if (!(position >= 0 && position <= document.content.size)) throw RangeError('Position $position out of range');
    final nodes = <Node>[];
    final indices = <int>[];
    final offsets = <int>[];
    var start = 0;
    var parentOffset = position;
    for (var node = document;;) {
      final found = node.content.findIndex(parentOffset);
      final remaining = parentOffset - found.offset;
      nodes.add(node);
      indices.add(found.index);
      offsets.add(start + found.offset);
      if (remaining == 0) break;
      node = node.child(found.index);
      if (node.isText) break;
      parentOffset = remaining - 1;
      start += found.offset + 1;
    }
    return ResolvedPos(position, nodes, indices, offsets, parentOffset);
  }

  static const int resolveCacheSize = 12;

  static final Expando<ResolveCache> resolveCache = Expando<ResolveCache>();

  static ResolvedPos resolveCached(Node document, int position) {
    var cache = resolveCache[document];
    if (cache != null) {
      for (final element in cache.elements) {
        if (element.pos == position) return element;
      }
    } else {
      cache = ResolveCache();
      resolveCache[document] = cache;
    }
    final result = resolve(document, position);
    if (cache.next < cache.elements.length) {
      cache.elements[cache.next] = result;
    } else {
      cache.elements.add(result);
    }
    cache.next = (cache.next + 1) % resolveCacheSize;
    return result;
  }
}

class ResolveCache {
  final List<ResolvedPos> elements = [];
  int next = 0;
}

class NodeRange {
  final ResolvedPos resolvedFrom;
  final ResolvedPos resolvedTo;
  final int depth;

  NodeRange(this.resolvedFrom, this.resolvedTo, this.depth);

  int get start => resolvedFrom.before(depth + 1);

  int get end => resolvedTo.after(depth + 1);

  Node get parent => resolvedFrom.node(depth);

  int get startIndex => resolvedFrom.index(depth);

  int get endIndex => resolvedTo.indexAfter(depth);
}
