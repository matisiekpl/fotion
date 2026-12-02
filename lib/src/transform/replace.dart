import '../model/model.dart';
import 'transform.dart';

class Fittable {
  final int sliceDepth;
  final int frontierDepth;
  final Node? parent;
  final Fragment? inject;
  final List<NodeType>? wrap;

  Fittable(this.sliceDepth, this.frontierDepth, this.parent, {this.inject, this.wrap});
}

class FrontierEntry {
  final NodeType type;
  ContentMatch match;

  FrontierEntry(this.type, this.match);
}

class CloseLevel {
  final int depth;
  final Fragment fit;
  final ResolvedPos move;

  CloseLevel(this.depth, this.fit, this.move);
}

class Fitter {
  final ResolvedPos resolvedFrom;
  final ResolvedPos resolvedTo;
  Slice unplaced;
  final List<FrontierEntry> frontier = [];
  Fragment placed = Fragment.empty;

  Fitter(this.resolvedFrom, this.resolvedTo, this.unplaced) {
    for (var index = 0; index <= resolvedFrom.depth; index++) {
      final node = resolvedFrom.node(index);
      frontier.add(FrontierEntry(node.type, node.contentMatchAt(resolvedFrom.indexAfter(index))));
    }
    for (var index = resolvedFrom.depth; index > 0; index--) {
      placed = Fragment.from(resolvedFrom.node(index).copy(placed));
    }
  }

  int get depth => frontier.length - 1;

  Step? fit() {
    while (unplaced.size > 0) {
      final fittable = findFittable();
      if (fittable != null) {
        placeNodes(fittable);
      } else if (!openMore()) {
        dropNode();
      }
    }
    final moveInline = mustMoveInline();
    final placedSize = placed.size - depth - resolvedFrom.depth;
    final from = resolvedFrom;
    final to = close(moveInline < 0 ? resolvedTo : from.doc.resolve(moveInline));
    if (to == null) return null;
    var content = placed;
    var openStart = from.depth;
    var openEnd = to.depth;
    while (openStart > 0 && openEnd > 0 && content.childCount == 1) {
      content = content.firstChild!.content;
      openStart--;
      openEnd--;
    }
    final slice = Slice(content, openStart, openEnd);
    if (moveInline > -1) {
      return ReplaceAroundStep(from.pos, moveInline, resolvedTo.pos, resolvedTo.end(), slice, placedSize);
    }
    if (slice.size > 0 || from.pos != resolvedTo.pos) return ReplaceStep(from.pos, to.pos, slice);
    return null;
  }

  Fittable? findFittable() {
    var startDepth = unplaced.openStart;
    for (var current = unplaced.content, level = 0, openEnd = unplaced.openEnd; level < startDepth; level++) {
      final node = current.firstChild!;
      if (current.childCount > 1) openEnd = 0;
      if (node.type.spec.isolating && openEnd <= level) {
        startDepth = level;
        break;
      }
      current = node.content;
    }
    for (var pass = 1; pass <= 2; pass++) {
      for (var sliceDepth = pass == 1 ? startDepth : unplaced.openStart; sliceDepth >= 0; sliceDepth--) {
        Fragment fragment;
        Node? parent;
        if (sliceDepth > 0) {
          parent = ReplaceOperations.contentAt(unplaced.content, sliceDepth - 1).firstChild;
          fragment = parent!.content;
        } else {
          fragment = unplaced.content;
        }
        final first = fragment.firstChild;
        for (var frontierDepth = depth; frontierDepth >= 0; frontierDepth--) {
          final entry = frontier[frontierDepth];
          final type = entry.type;
          final match = entry.match;
          if (pass == 1) {
            Fragment? inject;
            var found = false;
            if (first != null) {
              found = match.matchType(first.type) != null;
              if (!found) {
                inject = match.fillBefore(Fragment.from(first), false);
                found = inject != null;
              }
            } else {
              found = parent != null && type.compatibleContent(parent.type);
            }
            if (found) return Fittable(sliceDepth, frontierDepth, parent, inject: inject);
          } else if (first != null) {
            final wrap = match.findWrapping(first.type);
            if (wrap != null) return Fittable(sliceDepth, frontierDepth, parent, wrap: wrap);
          }
          if (parent != null && match.matchType(parent.type) != null) break;
        }
      }
    }
    return null;
  }

  bool openMore() {
    final content = unplaced.content;
    final openStart = unplaced.openStart;
    var openEnd = unplaced.openEnd;
    if (ReplaceOperations.maxOpen(content, -1) <= openStart) return false;
    if (unplaced.size > 1 && ReplaceOperations.maxOpen(content, 1) > openEnd) openEnd++;
    unplaced = Slice(content, openStart + 1, openEnd);
    return true;
  }

  void dropNode() {
    final content = unplaced.content;
    final openStart = unplaced.openStart;
    final openEnd = unplaced.openEnd;
    final inner = ReplaceOperations.contentAt(content, openStart);
    if (inner.childCount <= 1 && openStart > 0) {
      final openAtEnd = content.size - openStart <= openStart + inner.size;
      unplaced = Slice(ReplaceOperations.dropFromFragment(content, openStart - 1, 1), openStart - 1, openAtEnd ? openStart - 1 : openEnd);
    } else {
      unplaced = Slice(ReplaceOperations.dropFromFragment(content, openStart, 1), openStart, openEnd);
    }
  }

  void placeNodes(Fittable fittable) {
    final sliceDepth = fittable.sliceDepth;
    final frontierDepth = fittable.frontierDepth;
    final parent = fittable.parent;
    final inject = fittable.inject;
    final wrap = fittable.wrap;
    while (depth > frontierDepth) {
      closeFrontierNode();
    }
    if (wrap != null) {
      for (final type in wrap) {
        openFrontierNode(type);
      }
    }
    final slice = unplaced;
    final fragment = parent != null ? parent.content : slice.content;
    final openStart = slice.openStart - sliceDepth;
    var taken = 0;
    final add = <Node>[];
    var match = frontier[frontierDepth].match;
    final type = frontier[frontierDepth].type;
    if (inject != null) {
      for (var index = 0; index < inject.childCount; index++) {
        add.add(inject.child(index));
      }
      match = match.matchFragment(inject)!;
    }
    var openEndCount = (fragment.size + sliceDepth) - (slice.content.size - slice.openEnd);
    while (taken < fragment.childCount) {
      final next = fragment.child(taken);
      final matches = match.matchType(next.type);
      if (matches == null) break;
      taken++;
      if (taken > 1 || openStart == 0 || next.content.size > 0) {
        match = matches;
        add.add(ReplaceOperations.closeNodeStart(
          next.mark(type.allowedMarks(next.marks)),
          taken == 1 ? openStart : 0,
          taken == fragment.childCount ? openEndCount : -1,
        ));
      }
    }
    final toEnd = taken == fragment.childCount;
    if (!toEnd) openEndCount = -1;
    placed = ReplaceOperations.addToFragment(placed, frontierDepth, Fragment.from(add));
    frontier[frontierDepth].match = match;
    if (toEnd && openEndCount < 0 && parent != null && identical(parent.type, frontier[depth].type) && frontier.length > 1) {
      closeFrontierNode();
    }
    Node? current = add.isNotEmpty ? add[add.length - 1] : null;
    for (var index = 0; current != null && index < openEndCount; index++) {
      frontier.add(FrontierEntry(current.type, current.contentMatchAt(current.childCount)));
      current = current.lastChild;
    }
    unplaced = !toEnd
        ? Slice(ReplaceOperations.dropFromFragment(slice.content, sliceDepth, taken), sliceDepth, slice.openEnd)
        : sliceDepth == 0
            ? Slice.empty
            : Slice(
                ReplaceOperations.dropFromFragment(slice.content, sliceDepth - 1, 1),
                sliceDepth - 1,
                openEndCount < 0 ? slice.openEnd : sliceDepth - 1,
              );
  }

  int mustMoveInline() {
    if (!resolvedTo.parent.isTextblock) return -1;
    final top = frontier[depth];
    if (!top.type.isTextblock || ReplaceOperations.contentAfterFits(resolvedTo, resolvedTo.depth, top.type, top.match, false) == null) {
      return -1;
    }
    if (resolvedTo.depth == depth) {
      final level = findCloseLevel(resolvedTo);
      if (level != null && level.depth == depth) return -1;
    }
    var level = resolvedTo.depth;
    var after = resolvedTo.after(level);
    while (level > 1 && after == resolvedTo.end(--level)) {
      ++after;
    }
    return after;
  }

  CloseLevel? findCloseLevel(ResolvedPos to) {
    scan:
    for (var index = depth < to.depth ? depth : to.depth; index >= 0; index--) {
      final match = frontier[index].match;
      final type = frontier[index].type;
      final dropInner = index < to.depth && to.end(index + 1) == to.pos + (to.depth - (index + 1));
      final fit = ReplaceOperations.contentAfterFits(to, index, type, match, dropInner);
      if (fit == null) continue;
      for (var level = index - 1; level >= 0; level--) {
        final outer = frontier[level];
        final matches = ReplaceOperations.contentAfterFits(to, level, outer.type, outer.match, true);
        if (matches == null || matches.childCount > 0) continue scan;
      }
      return CloseLevel(index, fit, dropInner ? to.doc.resolve(to.after(index + 1)) : to);
    }
    return null;
  }

  ResolvedPos? close(ResolvedPos to) {
    final closeLevel = findCloseLevel(to);
    if (closeLevel == null) return null;
    while (depth > closeLevel.depth) {
      closeFrontierNode();
    }
    if (closeLevel.fit.childCount > 0) placed = ReplaceOperations.addToFragment(placed, closeLevel.depth, closeLevel.fit);
    final moved = closeLevel.move;
    for (var level = closeLevel.depth + 1; level <= moved.depth; level++) {
      final node = moved.node(level);
      final add = node.type.contentMatch.fillBefore(node.content, true, moved.index(level));
      openFrontierNode(node.type, node.attrs, add);
    }
    return moved;
  }

  void openFrontierNode(NodeType type, [Attrs? attrs, Fragment? content]) {
    final top = frontier[depth];
    top.match = top.match.matchType(type) ?? top.match;
    placed = ReplaceOperations.addToFragment(placed, depth, Fragment.from(type.create(attrs, content)));
    frontier.add(FrontierEntry(type, type.contentMatch));
  }

  void closeFrontierNode() {
    final open = frontier.removeLast();
    final add = open.match.fillBefore(Fragment.empty, true)!;
    if (add.childCount > 0) placed = ReplaceOperations.addToFragment(placed, frontier.length, add);
  }
}

class ReplaceOperations {
  static Step? replaceStep(Node document, int from, [int? to, Slice? slice]) {
    final end = to ?? from;
    final content = slice ?? Slice.empty;
    if (from == end && content.size == 0) return null;
    final resolvedFrom = document.resolve(from);
    final resolvedTo = document.resolve(end);
    if (fitsTrivially(resolvedFrom, resolvedTo, content)) return ReplaceStep(from, end, content);
    return Fitter(resolvedFrom, resolvedTo, content).fit();
  }

  static bool fitsTrivially(ResolvedPos resolvedFrom, ResolvedPos resolvedTo, Slice slice) {
    return slice.openStart == 0 &&
        slice.openEnd == 0 &&
        resolvedFrom.start() == resolvedTo.start() &&
        resolvedFrom.parent.canReplace(resolvedFrom.index(), resolvedTo.index(), slice.content);
  }

  static Fragment dropFromFragment(Fragment fragment, int depth, int count) {
    if (depth == 0) return fragment.cutByIndex(count, fragment.childCount);
    return fragment.replaceChild(0, fragment.firstChild!.copy(dropFromFragment(fragment.firstChild!.content, depth - 1, count)));
  }

  static Fragment addToFragment(Fragment fragment, int depth, Fragment content) {
    if (depth == 0) return fragment.append(content);
    return fragment.replaceChild(
      fragment.childCount - 1,
      fragment.lastChild!.copy(addToFragment(fragment.lastChild!.content, depth - 1, content)),
    );
  }

  static Fragment contentAt(Fragment fragment, int depth) {
    var current = fragment;
    for (var index = 0; index < depth; index++) {
      current = current.firstChild!.content;
    }
    return current;
  }

  static Node closeNodeStart(Node node, int openStart, int openEnd) {
    if (openStart <= 0) return node;
    var fragment = node.content;
    if (openStart > 1) {
      fragment = fragment.replaceChild(0, closeNodeStart(fragment.firstChild!, openStart - 1, fragment.childCount == 1 ? openEnd - 1 : 0));
    }
    if (openStart > 0) {
      fragment = node.type.contentMatch.fillBefore(fragment)!.append(fragment);
      if (openEnd <= 0) fragment = fragment.append(node.type.contentMatch.matchFragment(fragment)!.fillBefore(Fragment.empty, true)!);
    }
    return node.copy(fragment);
  }

  static Fragment? contentAfterFits(ResolvedPos to, int depth, NodeType type, ContentMatch match, bool open) {
    final node = to.node(depth);
    final index = open ? to.indexAfter(depth) : to.index(depth);
    if (index == node.childCount && !type.compatibleContent(node.type)) return null;
    final fit = match.fillBefore(node.content, true, index);
    return fit != null && !invalidMarks(type, node.content, index) ? fit : null;
  }

  static bool invalidMarks(NodeType type, Fragment fragment, int start) {
    for (var index = start; index < fragment.childCount; index++) {
      if (!type.allowsMarks(fragment.child(index).marks)) return true;
    }
    return false;
  }

  static bool definesContent(NodeType type) {
    return type.spec.definingForContent;
  }

  static int maxOpen(Fragment fragment, int side) {
    var current = fragment;
    for (var count = 0;; count++) {
      final child = side < 0 ? current.firstChild : current.lastChild;
      if (child == null || child.isAtom) return count;
      current = child.content;
    }
  }

  static void replaceRange(Transform transform, int from, int to, Slice slice) {
    if (slice.size == 0) {
      transform.deleteRange(from, to);
      return;
    }
    final resolvedFrom = transform.doc.resolve(from);
    final resolvedTo = transform.doc.resolve(to);
    if (fitsTrivially(resolvedFrom, resolvedTo, slice)) {
      transform.step(ReplaceStep(from, to, slice));
      return;
    }
    final targetDepths = coveredDepths(resolvedFrom, resolvedTo);
    if (targetDepths.isNotEmpty && targetDepths[targetDepths.length - 1] == 0) targetDepths.removeLast();
    var preferredTarget = -(resolvedFrom.depth + 1);
    targetDepths.insert(0, preferredTarget);
    for (var depth = resolvedFrom.depth, position = resolvedFrom.pos - 1; depth > 0; depth--, position--) {
      final spec = resolvedFrom.node(depth).type.spec;
      if (spec.definingAsContext || spec.isolating) break;
      if (targetDepths.contains(depth)) {
        preferredTarget = depth;
      } else if (resolvedFrom.before(depth) == position) {
        targetDepths.insert(1, -depth);
      }
    }
    final preferredTargetIndex = targetDepths.indexOf(preferredTarget);
    final leftNodes = <Node?>[];
    var preferredDepth = slice.openStart;
    for (var content = slice.content, index = 0;; index++) {
      final node = content.firstChild;
      leftNodes.add(node);
      if (index == slice.openStart) break;
      content = node!.content;
    }
    for (var depth = preferredDepth - 1; depth >= 0; depth--) {
      final leftNode = leftNodes[depth]!;
      final defines = definesContent(leftNode.type);
      if (defines && !leftNode.sameMarkup(resolvedFrom.node(preferredTarget.abs() - 1))) {
        preferredDepth = depth;
      } else if (defines || !leftNode.type.isTextblock) {
        break;
      }
    }
    for (var level = slice.openStart; level >= 0; level--) {
      final openDepth = (level + preferredDepth + 1) % (slice.openStart + 1);
      final insert = openDepth < leftNodes.length ? leftNodes[openDepth] : null;
      if (insert == null) continue;
      for (var index = 0; index < targetDepths.length; index++) {
        var targetDepth = targetDepths[(index + preferredTargetIndex) % targetDepths.length];
        var expand = true;
        if (targetDepth < 0) {
          expand = false;
          targetDepth = -targetDepth;
        }
        final parent = resolvedFrom.node(targetDepth - 1);
        final parentIndex = resolvedFrom.index(targetDepth - 1);
        if (parent.canReplaceWith(parentIndex, parentIndex, insert.type, insert.marks)) {
          transform.replace(
            resolvedFrom.before(targetDepth),
            expand ? resolvedTo.after(targetDepth) : to,
            Slice(closeFragment(slice.content, 0, slice.openStart, openDepth, null), openDepth, slice.openEnd),
          );
          return;
        }
      }
    }
    final startSteps = transform.steps.length;
    var currentFrom = from;
    var currentTo = to;
    for (var index = targetDepths.length - 1; index >= 0; index--) {
      transform.replace(currentFrom, currentTo, slice);
      if (transform.steps.length > startSteps) break;
      final depth = targetDepths[index];
      if (depth < 0) continue;
      currentFrom = resolvedFrom.before(depth);
      currentTo = resolvedTo.after(depth);
    }
  }

  static Fragment closeFragment(Fragment fragment, int depth, int oldOpen, int newOpen, Node? parent) {
    var result = fragment;
    if (depth < oldOpen) {
      final first = result.firstChild!;
      result = result.replaceChild(0, first.copy(closeFragment(first.content, depth + 1, oldOpen, newOpen, first)));
    }
    if (depth > newOpen) {
      final match = parent!.contentMatchAt(0);
      final start = match.fillBefore(result)!.append(result);
      result = start.append(match.matchFragment(start)!.fillBefore(Fragment.empty, true)!);
    }
    return result;
  }

  static void replaceRangeWith(Transform transform, int from, int to, Node node) {
    var start = from;
    var end = to;
    if (!node.isInline && start == end && transform.doc.resolve(start).parent.content.size > 0) {
      final point = Structure.insertPoint(transform.doc, start, node.type);
      if (point != null) {
        start = point;
        end = point;
      }
    }
    transform.replaceRange(start, end, Slice(Fragment.from(node), 0, 0));
  }

  static void deleteRange(Transform transform, int from, int to) {
    var start = from;
    var end = to;
    var resolvedFrom = transform.doc.resolve(start);
    var resolvedTo = transform.doc.resolve(end);
    if (resolvedFrom.parent.isTextblock &&
        resolvedTo.parent.isTextblock &&
        resolvedFrom.start() != resolvedTo.start() &&
        resolvedFrom.parentOffset == 0 &&
        resolvedTo.parentOffset == 0) {
      final shared = resolvedFrom.sharedDepth(end);
      var isolated = false;
      for (var depth = resolvedFrom.depth; depth > shared; depth--) {
        if (resolvedFrom.node(depth).type.spec.isolating) isolated = true;
      }
      for (var depth = resolvedTo.depth; depth > shared; depth--) {
        if (resolvedTo.node(depth).type.spec.isolating) isolated = true;
      }
      if (!isolated) {
        for (var depth = resolvedFrom.depth; depth > 0 && start == resolvedFrom.start(depth); depth--) {
          start = resolvedFrom.before(depth);
        }
        for (var depth = resolvedTo.depth; depth > 0 && end == resolvedTo.start(depth); depth--) {
          end = resolvedTo.before(depth);
        }
        resolvedFrom = transform.doc.resolve(start);
        resolvedTo = transform.doc.resolve(end);
      }
    }
    final covered = coveredDepths(resolvedFrom, resolvedTo);
    for (var index = 0; index < covered.length; index++) {
      final depth = covered[index];
      final last = index == covered.length - 1;
      if ((last && depth == 0) || resolvedFrom.node(depth).type.contentMatch.validEnd) {
        transform.delete(resolvedFrom.start(depth), resolvedTo.end(depth));
        return;
      }
      if (depth > 0 && (last || resolvedFrom.node(depth - 1).canReplace(resolvedFrom.index(depth - 1), resolvedTo.indexAfter(depth - 1)))) {
        transform.delete(resolvedFrom.before(depth), resolvedTo.after(depth));
        return;
      }
    }
    for (var depth = 1; depth <= resolvedFrom.depth && depth <= resolvedTo.depth; depth++) {
      if (start - resolvedFrom.start(depth) == resolvedFrom.depth - depth &&
          end > resolvedFrom.end(depth) &&
          resolvedTo.end(depth) - end != resolvedTo.depth - depth &&
          resolvedFrom.start(depth - 1) == resolvedTo.start(depth - 1) &&
          resolvedFrom.node(depth - 1).canReplace(resolvedFrom.index(depth - 1), resolvedTo.index(depth - 1))) {
        transform.delete(resolvedFrom.before(depth), end);
        return;
      }
    }
    transform.delete(start, end);
  }

  static List<int> coveredDepths(ResolvedPos resolvedFrom, ResolvedPos resolvedTo) {
    final result = <int>[];
    final minimumDepth = resolvedFrom.depth < resolvedTo.depth ? resolvedFrom.depth : resolvedTo.depth;
    for (var depth = minimumDepth; depth >= 0; depth--) {
      final start = resolvedFrom.start(depth);
      if (start < resolvedFrom.pos - (resolvedFrom.depth - depth) ||
          resolvedTo.end(depth) > resolvedTo.pos + (resolvedTo.depth - depth) ||
          resolvedFrom.node(depth).type.spec.isolating ||
          resolvedTo.node(depth).type.spec.isolating) {
        break;
      }
      if (start == resolvedTo.start(depth) ||
          (depth == resolvedFrom.depth &&
              depth == resolvedTo.depth &&
              resolvedFrom.parent.inlineContent &&
              resolvedTo.parent.inlineContent &&
              depth > 0 &&
              resolvedTo.start(depth - 1) == start - 1)) {
        result.add(depth);
      }
    }
    return result;
  }
}
