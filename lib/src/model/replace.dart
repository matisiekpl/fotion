import 'fragment.dart';
import 'node.dart';
import 'resolved.dart';
import 'schema.dart';

class ReplaceError implements Exception {
  final String message;

  ReplaceError(this.message);

  @override
  String toString() => 'ReplaceError: $message';
}

class Slice {
  final Fragment content;
  final int openStart;
  final int openEnd;

  Slice(this.content, this.openStart, this.openEnd);

  static final Slice empty = Slice(Fragment.empty, 0, 0);

  int get size => content.size - openStart - openEnd;

  Slice? insertAt(int position, Fragment fragment) {
    final inserted = ReplaceAlgorithm.insertInto(content, position + openStart, fragment, openStart + 1, openEnd + 1, null);
    return inserted == null ? null : Slice(inserted, openStart, openEnd);
  }

  Slice removeBetween(int from, int to) {
    return Slice(ReplaceAlgorithm.removeRange(content, from + openStart, to + openStart), openStart, openEnd);
  }

  bool eq(Slice other) {
    return content.eq(other.content) && openStart == other.openStart && openEnd == other.openEnd;
  }

  @override
  String toString() => '$content($openStart,$openEnd)';

  Map<String, Object?>? toJson() {
    if (content.size == 0) return null;
    final result = <String, Object?>{'content': content.toJson()};
    if (openStart > 0) result['openStart'] = openStart;
    if (openEnd > 0) result['openEnd'] = openEnd;
    return result;
  }

  static Slice fromJson(Schema schema, Object? json) {
    if (json == null) return Slice.empty;
    if (json is! Map) throw RangeError('Invalid input for Slice.fromJSON');
    final openStart = json['openStart'] ?? 0;
    final openEnd = json['openEnd'] ?? 0;
    if (openStart is! num || openEnd is! num) throw RangeError('Invalid input for Slice.fromJSON');
    return Slice(Fragment.fromJson(schema, json['content']), openStart.toInt(), openEnd.toInt());
  }

  static Slice maxOpen(Fragment fragment, [bool openIsolating = true]) {
    var openStart = 0;
    var openEnd = 0;
    for (var node = fragment.firstChild; node != null && !node.isLeaf && (openIsolating || !node.type.spec.isolating); node = node.firstChild) {
      openStart++;
    }
    for (var node = fragment.lastChild; node != null && !node.isLeaf && (openIsolating || !node.type.spec.isolating); node = node.lastChild) {
      openEnd++;
    }
    return Slice(fragment, openStart, openEnd);
  }
}

class ReplaceAlgorithm {
  static Fragment removeRange(Fragment content, int from, int to) {
    final start = content.findIndex(from);
    final child = content.maybeChild(start.index);
    final end = content.findIndex(to);
    if (start.offset == from || child!.isText) {
      if (end.offset != to && !content.child(end.index).isText) throw RangeError('Removing non-flat range');
      return content.cut(0, from).append(content.cut(to));
    }
    if (start.index != end.index) throw RangeError('Removing non-flat range');
    return content.replaceChild(start.index, child.copy(removeRange(child.content, from - start.offset - 1, to - start.offset - 1)));
  }

  static Fragment? insertInto(Fragment content, int distance, Fragment insert, int openStart, int openEnd, Node? parent) {
    final found = content.findIndex(distance);
    final child = content.maybeChild(found.index);
    if (found.offset == distance || child!.isText) {
      if (parent != null && openStart <= 0 && openEnd <= 0 && !parent.canReplace(found.index, found.index, insert)) return null;
      return content.cut(0, distance).append(insert).append(content.cut(distance));
    }
    final inner = insertInto(
      child.content,
      distance - found.offset - 1,
      insert,
      found.index == 0 ? openStart - 1 : 0,
      found.index == content.childCount - 1 ? openEnd - 1 : 0,
      child,
    );
    return inner == null ? null : content.replaceChild(found.index, child.copy(inner));
  }

  static Node replace(ResolvedPos resolvedFrom, ResolvedPos resolvedTo, Slice slice) {
    if (slice.openStart > resolvedFrom.depth) throw ReplaceError('Inserted content deeper than insertion position');
    if (resolvedFrom.depth - slice.openStart != resolvedTo.depth - slice.openEnd) throw ReplaceError('Inconsistent open depths');
    return replaceOuter(resolvedFrom, resolvedTo, slice, 0);
  }

  static Node replaceOuter(ResolvedPos resolvedFrom, ResolvedPos resolvedTo, Slice slice, int depth) {
    final index = resolvedFrom.index(depth);
    final node = resolvedFrom.node(depth);
    if (index == resolvedTo.index(depth) && depth < resolvedFrom.depth - slice.openStart) {
      final inner = replaceOuter(resolvedFrom, resolvedTo, slice, depth + 1);
      return node.copy(node.content.replaceChild(index, inner));
    } else if (slice.content.size == 0) {
      return close(node, replaceTwoWay(resolvedFrom, resolvedTo, depth));
    } else if (slice.openStart == 0 && slice.openEnd == 0 && resolvedFrom.depth == depth && resolvedTo.depth == depth) {
      final parent = resolvedFrom.parent;
      final content = parent.content;
      return close(parent, content.cut(0, resolvedFrom.parentOffset).append(slice.content).append(content.cut(resolvedTo.parentOffset)));
    } else {
      final prepared = prepareSliceForReplace(slice, resolvedFrom);
      return close(node, replaceThreeWay(resolvedFrom, prepared.start, prepared.end, resolvedTo, depth));
    }
  }

  static void checkJoin(Node main, Node sub) {
    if (!sub.type.compatibleContent(main.type)) throw ReplaceError('Cannot join ${sub.type.name} onto ${main.type.name}');
  }

  static Node joinable(ResolvedPos before, ResolvedPos after, int depth) {
    final node = before.node(depth);
    checkJoin(node, after.node(depth));
    return node;
  }

  static void addNode(Node child, List<Node> target) {
    final last = target.length - 1;
    if (last >= 0 && child.isText && child.sameMarkup(target[last])) {
      target[last] = (child as TextNode).withText(target[last].text! + child.text);
    } else {
      target.add(child);
    }
  }

  static void addRange(ResolvedPos? start, ResolvedPos? end, int depth, List<Node> target) {
    final node = (end ?? start)!.node(depth);
    var startIndex = 0;
    final endIndex = end != null ? end.index(depth) : node.childCount;
    if (start != null) {
      startIndex = start.index(depth);
      if (start.depth > depth) {
        startIndex++;
      } else if (start.textOffset > 0) {
        addNode(start.nodeAfter!, target);
        startIndex++;
      }
    }
    for (var index = startIndex; index < endIndex; index++) {
      addNode(node.child(index), target);
    }
    if (end != null && end.depth == depth && end.textOffset > 0) addNode(end.nodeBefore!, target);
  }

  static Node close(Node node, Fragment content) {
    if (!node.type.validContent(content)) throw ReplaceError('Invalid content for node ${node.type.name}');
    return node.copy(content);
  }

  static Fragment replaceThreeWay(ResolvedPos resolvedFrom, ResolvedPos resolvedStart, ResolvedPos resolvedEnd, ResolvedPos resolvedTo, int depth) {
    final openStart = resolvedFrom.depth > depth ? joinable(resolvedFrom, resolvedStart, depth + 1) : null;
    final openEnd = resolvedTo.depth > depth ? joinable(resolvedEnd, resolvedTo, depth + 1) : null;
    final content = <Node>[];
    addRange(null, resolvedFrom, depth, content);
    if (openStart != null && openEnd != null && resolvedStart.index(depth) == resolvedEnd.index(depth)) {
      checkJoin(openStart, openEnd);
      addNode(close(openStart, replaceThreeWay(resolvedFrom, resolvedStart, resolvedEnd, resolvedTo, depth + 1)), content);
    } else {
      if (openStart != null) addNode(close(openStart, replaceTwoWay(resolvedFrom, resolvedStart, depth + 1)), content);
      addRange(resolvedStart, resolvedEnd, depth, content);
      if (openEnd != null) addNode(close(openEnd, replaceTwoWay(resolvedEnd, resolvedTo, depth + 1)), content);
    }
    addRange(resolvedTo, null, depth, content);
    return Fragment(content);
  }

  static Fragment replaceTwoWay(ResolvedPos resolvedFrom, ResolvedPos resolvedTo, int depth) {
    final content = <Node>[];
    addRange(null, resolvedFrom, depth, content);
    if (resolvedFrom.depth > depth) {
      final type = joinable(resolvedFrom, resolvedTo, depth + 1);
      addNode(close(type, replaceTwoWay(resolvedFrom, resolvedTo, depth + 1)), content);
    }
    addRange(resolvedTo, null, depth, content);
    return Fragment(content);
  }

  static ({ResolvedPos start, ResolvedPos end}) prepareSliceForReplace(Slice slice, ResolvedPos along) {
    final extra = along.depth - slice.openStart;
    final parent = along.node(extra);
    var node = parent.copy(slice.content);
    for (var index = extra - 1; index >= 0; index--) {
      node = along.node(index).copy(Fragment.from(node));
    }
    return (
      start: node.resolveNoCache(slice.openStart + extra),
      end: node.resolveNoCache(node.content.size - slice.openEnd - extra),
    );
  }
}
