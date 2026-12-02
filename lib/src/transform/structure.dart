import '../model/model.dart';
import 'transform.dart';

class Structure {
  static bool canCut(Node node, int start, int end) {
    return (start == 0 || node.canReplace(start, node.childCount)) && (end == node.childCount || node.canReplace(0, end));
  }

  static int? liftTarget(NodeRange range) {
    final parent = range.parent;
    final content = parent.content.cutByIndex(range.startIndex, range.endIndex);
    for (var depth = range.depth, contentBefore = 0, contentAfter = 0;; --depth) {
      final node = range.resolvedFrom.node(depth);
      final index = range.resolvedFrom.index(depth) + contentBefore;
      final endIndex = range.resolvedTo.indexAfter(depth) - contentAfter;
      if (depth < range.depth && node.canReplace(index, endIndex, content)) return depth;
      if (depth == 0 || node.type.spec.isolating || !canCut(node, index, endIndex)) break;
      if (index > 0) contentBefore = 1;
      if (endIndex < node.childCount) contentAfter = 1;
    }
    return null;
  }

  static void lift(Transform transform, NodeRange range, int target) {
    final resolvedFrom = range.resolvedFrom;
    final resolvedTo = range.resolvedTo;
    final depth = range.depth;
    final gapStart = resolvedFrom.before(depth + 1);
    final gapEnd = resolvedTo.after(depth + 1);
    var start = gapStart;
    var end = gapEnd;
    var before = Fragment.empty;
    var openStart = 0;
    for (var level = depth, splitting = false; level > target; level--) {
      if (splitting || resolvedFrom.index(level) > 0) {
        splitting = true;
        before = Fragment.from(resolvedFrom.node(level).copy(before));
        openStart++;
      } else {
        start--;
      }
    }
    var after = Fragment.empty;
    var openEnd = 0;
    for (var level = depth, splitting = false; level > target; level--) {
      if (splitting || resolvedTo.after(level + 1) < resolvedTo.end(level)) {
        splitting = true;
        after = Fragment.from(resolvedTo.node(level).copy(after));
        openEnd++;
      } else {
        end++;
      }
    }
    transform.step(
      ReplaceAroundStep(start, end, gapStart, gapEnd, Slice(before.append(after), openStart, openEnd), before.size - openStart, true),
    );
  }

  static List<NodeTypeWithAttrs>? findWrapping(NodeRange range, NodeType nodeType, [Attrs? attrs, NodeRange? innerRange]) {
    final around = findWrappingOutside(range, nodeType);
    final inner = around != null ? findWrappingInside(innerRange ?? range, nodeType) : null;
    if (inner == null) return null;
    return [
      for (final type in around!) NodeTypeWithAttrs(type),
      NodeTypeWithAttrs(nodeType, attrs),
      for (final type in inner) NodeTypeWithAttrs(type),
    ];
  }

  static List<NodeType>? findWrappingOutside(NodeRange range, NodeType type) {
    final parent = range.parent;
    final startIndex = range.startIndex;
    final endIndex = range.endIndex;
    final around = parent.contentMatchAt(startIndex).findWrapping(type);
    if (around == null) return null;
    final outer = around.isNotEmpty ? around[0] : type;
    return parent.canReplaceWith(startIndex, endIndex, outer) ? around : null;
  }

  static List<NodeType>? findWrappingInside(NodeRange range, NodeType type) {
    final parent = range.parent;
    final startIndex = range.startIndex;
    final endIndex = range.endIndex;
    final inner = parent.child(startIndex);
    final inside = type.contentMatch.findWrapping(inner.type);
    if (inside == null) return null;
    final lastType = inside.isNotEmpty ? inside[inside.length - 1] : type;
    ContentMatch? innerMatch = lastType.contentMatch;
    for (var index = startIndex; innerMatch != null && index < endIndex; index++) {
      innerMatch = innerMatch.matchType(parent.child(index).type);
    }
    if (innerMatch == null || !innerMatch.validEnd) return null;
    return inside;
  }

  static void wrap(Transform transform, NodeRange range, List<NodeTypeWithAttrs> wrappers) {
    var content = Fragment.empty;
    for (var index = wrappers.length - 1; index >= 0; index--) {
      if (content.size > 0) {
        final match = wrappers[index].type.contentMatch.matchFragment(content);
        if (match == null || !match.validEnd) {
          throw RangeError('Wrapper type given to Transform.wrap does not form valid content of its parent wrapper');
        }
      }
      content = Fragment.from(wrappers[index].type.create(wrappers[index].attrs, content));
    }
    final start = range.start;
    final end = range.end;
    transform.step(ReplaceAroundStep(start, end, start, end, Slice(content, 0, 0), wrappers.length, true));
  }

  static void setBlockType(Transform transform, int from, int to, NodeType type, Object? attrs) {
    if (!type.isTextblock) throw RangeError('Type given to setBlockType should be a textblock');
    final mapFrom = transform.steps.length;
    transform.doc.nodesBetween(from, to, (node, position, parent, index) {
      final attrsHere = attrs is Attrs Function(Node) ? attrs(node) : attrs as Attrs?;
      if (node.isTextblock &&
          !node.hasMarkup(type, attrsHere) &&
          canChangeType(transform.doc, transform.mapping.slice(mapFrom).map(position), type)) {
        bool? convertNewlines;
        final linebreak = type.schema.linebreakReplacement;
        if (linebreak != null) {
          final pre = type.whitespace == Whitespace.pre;
          final supportLinebreak = type.contentMatch.matchType(linebreak) != null;
          if (pre && !supportLinebreak) {
            convertNewlines = false;
          } else if (!pre && supportLinebreak) {
            convertNewlines = true;
          }
        }
        if (convertNewlines == false) replaceLinebreaks(transform, node, position, mapFrom);
        MarkOperations.clearIncompatible(
          transform,
          transform.mapping.slice(mapFrom).map(position, 1),
          type,
          null,
          convertNewlines == null,
        );
        final mapping = transform.mapping.slice(mapFrom);
        final startMapped = mapping.map(position, 1);
        final endMapped = mapping.map(position + node.nodeSize, 1);
        transform.step(
          ReplaceAroundStep(
            startMapped,
            endMapped,
            startMapped + 1,
            endMapped - 1,
            Slice(Fragment.from(type.create(attrsHere, null, node.marks)), 0, 0),
            1,
            true,
          ),
        );
        if (convertNewlines == true) replaceNewlines(transform, node, position, mapFrom);
        return false;
      }
      return null;
    });
  }

  static void replaceNewlines(Transform transform, Node node, int position, int mapFrom) {
    node.forEach((child, offset, index) {
      if (child.isText) {
        for (final found in MarkOperations.newline.allMatches(child.text!)) {
          final start = transform.mapping.slice(mapFrom).map(position + 1 + offset + found.start);
          transform.replaceWith(start, start + 1, node.type.schema.linebreakReplacement!.create());
        }
      }
    });
  }

  static void replaceLinebreaks(Transform transform, Node node, int position, int mapFrom) {
    node.forEach((child, offset, index) {
      if (identical(child.type, child.type.schema.linebreakReplacement)) {
        final start = transform.mapping.slice(mapFrom).map(position + 1 + offset);
        transform.replaceWith(start, start + 1, node.type.schema.text('\n'));
      }
    });
  }

  static bool canChangeType(Node document, int position, NodeType type) {
    final resolved = document.resolve(position);
    final index = resolved.index();
    return resolved.parent.canReplaceWith(index, index + 1, type);
  }

  static void setNodeMarkup(Transform transform, int position, NodeType? type, Attrs? attrs, List<Mark>? marks) {
    final node = transform.doc.nodeAt(position);
    if (node == null) throw RangeError('No node at given position');
    final nodeType = type ?? node.type;
    final newNode = nodeType.create(attrs, null, marks ?? node.marks);
    if (node.isLeaf) {
      transform.replaceWith(position, position + node.nodeSize, newNode);
      return;
    }
    if (!nodeType.validContent(node.content)) throw RangeError('Invalid content for node type ${nodeType.name}');
    transform.step(
      ReplaceAroundStep(
        position,
        position + node.nodeSize,
        position + 1,
        position + node.nodeSize - 1,
        Slice(Fragment.from(newNode), 0, 0),
        1,
        true,
      ),
    );
  }

  static bool canSplit(Node document, int position, [int depth = 1, List<NodeTypeWithAttrs?>? typesAfter]) {
    final resolved = document.resolve(position);
    final base = resolved.depth - depth;
    final innerType = (typesAfter != null && typesAfter.isNotEmpty ? typesAfter[typesAfter.length - 1] : null)?.type ?? resolved.parent.type;
    if (base < 0 ||
        resolved.parent.type.spec.isolating ||
        !resolved.parent.canReplace(resolved.index(), resolved.parent.childCount) ||
        !innerType.validContent(resolved.parent.content.cutByIndex(resolved.index(), resolved.parent.childCount))) {
      return false;
    }
    for (var level = resolved.depth - 1, typeIndex = depth - 2; level > base; level--, typeIndex--) {
      final node = resolved.node(level);
      final index = resolved.index(level);
      if (node.type.spec.isolating) return false;
      var rest = node.content.cutByIndex(index, node.childCount);
      final overrideChild = typesAfter != null && typeIndex + 1 >= 0 && typeIndex + 1 < typesAfter.length ? typesAfter[typeIndex + 1] : null;
      if (overrideChild != null) rest = rest.replaceChild(0, overrideChild.type.create(overrideChild.attrs));
      final afterType = (typesAfter != null && typeIndex >= 0 && typeIndex < typesAfter.length ? typesAfter[typeIndex] : null)?.type ?? node.type;
      if (!node.canReplace(index + 1, node.childCount) || !afterType.validContent(rest)) return false;
    }
    final index = resolved.indexAfter(base);
    final baseType = typesAfter != null && typesAfter.isNotEmpty ? typesAfter[0] : null;
    return resolved.node(base).canReplaceWith(index, index, baseType != null ? baseType.type : resolved.node(base + 1).type);
  }

  static void split(Transform transform, int position, [int depth = 1, List<NodeTypeWithAttrs?>? typesAfter]) {
    final resolved = transform.doc.resolve(position);
    var before = Fragment.empty;
    var after = Fragment.empty;
    for (var level = resolved.depth, end = resolved.depth - depth, typeIndex = depth - 1; level > end; level--, typeIndex--) {
      before = Fragment.from(resolved.node(level).copy(before));
      final typeAfter = typesAfter != null && typeIndex >= 0 && typeIndex < typesAfter.length ? typesAfter[typeIndex] : null;
      after = Fragment.from(typeAfter != null ? typeAfter.type.create(typeAfter.attrs, after) : resolved.node(level).copy(after));
    }
    transform.step(ReplaceStep(position, position, Slice(before.append(after), depth, depth), true));
  }

  static bool canJoin(Node document, int position) {
    final resolved = document.resolve(position);
    final index = resolved.index();
    return joinable(resolved.nodeBefore, resolved.nodeAfter) && resolved.parent.canReplace(index, index + 1);
  }

  static bool canAppendWithSubstitutedLinebreaks(Node first, Node second) {
    ContentMatch? match = first.contentMatchAt(first.childCount);
    final linebreakReplacement = first.type.schema.linebreakReplacement;
    for (var index = 0; index < second.childCount; index++) {
      final child = second.child(index);
      final type = identical(child.type, linebreakReplacement) ? first.type.schema.nodes['text']! : child.type;
      match = match!.matchType(type);
      if (match == null) return false;
      if (!first.type.allowsMarks(child.marks)) return false;
    }
    return match!.validEnd;
  }

  static bool joinable(Node? first, Node? second) {
    return first != null && second != null && !first.isLeaf && canAppendWithSubstitutedLinebreaks(first, second);
  }

  static int? joinPoint(Node document, int position, [int direction = -1]) {
    final resolved = document.resolve(position);
    var current = position;
    for (var depth = resolved.depth;; depth--) {
      Node? before;
      Node? after;
      var index = resolved.index(depth);
      if (depth == resolved.depth) {
        before = resolved.nodeBefore;
        after = resolved.nodeAfter;
      } else if (direction > 0) {
        before = resolved.node(depth + 1);
        index++;
        after = resolved.node(depth).maybeChild(index);
      } else {
        before = resolved.node(depth).maybeChild(index - 1);
        after = resolved.node(depth + 1);
      }
      if (before != null && !before.isTextblock && joinable(before, after) && resolved.node(depth).canReplace(index, index + 1)) {
        return current;
      }
      if (depth == 0) break;
      current = direction < 0 ? resolved.before(depth) : resolved.after(depth);
    }
    return null;
  }

  static Transform join(Transform transform, int position, int depth) {
    bool? convertNewlines;
    final linebreakReplacement = transform.doc.type.schema.linebreakReplacement;
    final resolvedBefore = transform.doc.resolve(position - depth);
    final beforeType = resolvedBefore.node().type;
    if (linebreakReplacement != null && beforeType.inlineContent) {
      final pre = beforeType.whitespace == Whitespace.pre;
      final supportLinebreak = beforeType.contentMatch.matchType(linebreakReplacement) != null;
      if (pre && !supportLinebreak) {
        convertNewlines = false;
      } else if (!pre && supportLinebreak) {
        convertNewlines = true;
      }
    }
    final mapFrom = transform.steps.length;
    if (convertNewlines == false) {
      final resolvedAfter = transform.doc.resolve(position + depth);
      replaceLinebreaks(transform, resolvedAfter.node(), resolvedAfter.before(), mapFrom);
    }
    if (beforeType.inlineContent) {
      MarkOperations.clearIncompatible(
        transform,
        position + depth - 1,
        beforeType,
        resolvedBefore.node().contentMatchAt(resolvedBefore.index()),
        convertNewlines == null,
      );
    }
    final mapping = transform.mapping.slice(mapFrom);
    final start = mapping.map(position - depth);
    transform.step(ReplaceStep(start, mapping.map(position + depth, -1), Slice.empty, true));
    if (convertNewlines == true) {
      final resolvedFull = transform.doc.resolve(start);
      replaceNewlines(transform, resolvedFull.node(), resolvedFull.before(), transform.steps.length);
    }
    return transform;
  }

  static int? insertPoint(Node document, int position, NodeType nodeType) {
    final resolved = document.resolve(position);
    if (resolved.parent.canReplaceWith(resolved.index(), resolved.index(), nodeType)) return position;
    if (resolved.parentOffset == 0) {
      for (var depth = resolved.depth - 1; depth >= 0; depth--) {
        final index = resolved.index(depth);
        if (resolved.node(depth).canReplaceWith(index, index, nodeType)) return resolved.before(depth + 1);
        if (index > 0) return null;
      }
    }
    if (resolved.parentOffset == resolved.parent.content.size) {
      for (var depth = resolved.depth - 1; depth >= 0; depth--) {
        final index = resolved.indexAfter(depth);
        if (resolved.node(depth).canReplaceWith(index, index, nodeType)) return resolved.after(depth + 1);
        if (index < resolved.node(depth).childCount) return null;
      }
    }
    return null;
  }

  static int? dropPoint(Node document, int position, Slice slice) {
    final resolved = document.resolve(position);
    if (slice.content.size == 0) return position;
    var content = slice.content;
    for (var index = 0; index < slice.openStart; index++) {
      content = content.firstChild!.content;
    }
    for (var pass = 1; pass <= (slice.openStart == 0 && slice.size != 0 ? 2 : 1); pass++) {
      for (var depth = resolved.depth; depth >= 0; depth--) {
        var bias = depth == resolved.depth
            ? 0
            : resolved.pos <= (resolved.start(depth + 1) + resolved.end(depth + 1)) / 2
                ? -1
                : 1;
        for (var attempt = 0; attempt < 2; attempt++) {
          if (attempt > 0) {
            if (bias == 0) break;
            bias = -bias;
          }
          final insertPosition = resolved.index(depth) + (bias > 0 ? 1 : 0);
          final parent = resolved.node(depth);
          var fits = false;
          if (pass == 1) {
            fits = parent.canReplace(insertPosition, insertPosition, content);
          } else {
            final wrapping = parent.contentMatchAt(insertPosition).findWrapping(content.firstChild!.type);
            fits = wrapping != null && wrapping.isNotEmpty && parent.canReplaceWith(insertPosition, insertPosition, wrapping[0]);
          }
          if (fits) {
            return bias == 0
                ? resolved.pos
                : bias < 0
                    ? resolved.before(depth + 1)
                    : resolved.after(depth + 1);
          }
        }
      }
    }
    return null;
  }
}
