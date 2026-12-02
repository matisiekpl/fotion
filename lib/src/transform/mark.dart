import '../model/model.dart';
import 'transform.dart';

class MatchedMark {
  final Mark style;
  final int from;
  int to;
  int step;

  MatchedMark(this.style, this.from, this.to, this.step);
}

class MarkOperations {
  static final RegExp newline = RegExp(r'\r?\n|\r');

  static void addMark(Transform transform, int from, int to, Mark mark) {
    final added = <RangeMarkStep>[];
    transform.doc.nodesBetween(from, to, (node, position, parent, index) {
      if (!node.isInline) return null;
      final marks = node.marks;
      if (!mark.isInSet(marks) && parent!.type.allowsMarkType(mark.type)) {
        final start = position > from ? position : from;
        final end = position + node.nodeSize < to ? position + node.nodeSize : to;
        RangeMarkStep.push(added, true, start, end, mark);
      }
      return null;
    });
    for (final step in added) {
      transform.step(step);
    }
  }

  static void removeMark(Transform transform, int from, int to, [Object? mark]) {
    final matched = <MatchedMark>[];
    var step = 0;
    transform.doc.nodesBetween(from, to, (node, position, parent, index) {
      if (!node.isInline || !node.isAtom) return null;
      step++;
      List<Mark>? toRemove;
      if (mark is MarkType) {
        var set = node.marks;
        for (var found = mark.isInSet(set); found != null; found = mark.isInSet(set)) {
          (toRemove ??= []).add(found);
          set = found.removeFromSet(set);
        }
      } else if (mark is Mark) {
        if (mark.isInSet(node.marks)) toRemove = [mark];
      } else {
        toRemove = node.marks;
      }
      if (toRemove != null && toRemove.isNotEmpty) {
        final end = position + node.nodeSize < to ? position + node.nodeSize : to;
        for (final style in toRemove) {
          MatchedMark? found;
          for (final candidate in matched) {
            if (candidate.step == step - 1 && style.eq(candidate.style)) found = candidate;
          }
          if (found != null) {
            found.to = end;
            found.step = step;
          } else {
            matched.add(MatchedMark(style, position > from ? position : from, end, step));
          }
        }
      }
      return null;
    });
    for (final item in matched) {
      transform.step(RemoveMarkStep(item.from, item.to, item.style));
    }
  }

  static void clearIncompatible(Transform transform, int position, NodeType parentType, [ContentMatch? match, bool clearNewlines = true]) {
    var currentMatch = match ?? parentType.contentMatch;
    final node = transform.doc.nodeAt(position)!;
    final replaceSteps = <Step>[];
    var current = position + 1;
    for (var index = 0; index < node.childCount; index++) {
      final child = node.child(index);
      final end = current + child.nodeSize;
      final allowed = currentMatch.matchType(child.type);
      if (allowed == null) {
        replaceSteps.add(ReplaceStep(current, end, Slice.empty));
      } else {
        currentMatch = allowed;
        for (final childMark in child.marks) {
          if (!parentType.allowsMarkType(childMark.type)) transform.step(RemoveMarkStep(current, end, childMark));
        }
        if (clearNewlines && child.isText && parentType.whitespace != Whitespace.pre) {
          Slice? slice;
          for (final found in newline.allMatches(child.text!)) {
            slice ??= Slice(Fragment.from(parentType.schema.text(' ', parentType.allowedMarks(child.marks))), 0, 0);
            replaceSteps.add(ReplaceStep(current + found.start, current + found.end, slice));
          }
        }
      }
      current = end;
    }
    if (!currentMatch.validEnd) {
      final fill = currentMatch.fillBefore(Fragment.empty, true);
      transform.replace(current, current, Slice(fill!, 0, 0));
    }
    for (var index = replaceSteps.length - 1; index >= 0; index--) {
      transform.step(replaceSteps[index]);
    }
  }
}
