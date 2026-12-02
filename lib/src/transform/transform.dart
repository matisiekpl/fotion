import '../model/model.dart';
import 'attr_step.dart';
import 'map.dart';
import 'mark.dart';
import 'mark_step.dart';
import 'replace.dart';
import 'step.dart';
import 'structure.dart';

export 'attr_step.dart';
export 'map.dart';
export 'mark.dart';
export 'mark_step.dart';
export 'replace.dart';
export 'replace_step.dart';
export 'step.dart';
export 'structure.dart';

class TransformError implements Exception {
  final String message;

  TransformError(this.message);

  @override
  String toString() => 'TransformError: $message';
}

class NodeTypeWithAttrs {
  final NodeType type;
  final Attrs? attrs;

  const NodeTypeWithAttrs(this.type, [this.attrs]);
}

class Transform {
  final List<Step> steps = [];
  final List<Node> docs = [];
  final Mapping mapping = Mapping();
  Node doc;

  Transform(this.doc);

  Node get before => docs.isNotEmpty ? docs[0] : doc;

  Transform step(Step step) {
    final result = maybeStep(step);
    if (result.failed != null) throw TransformError(result.failed!);
    return this;
  }

  StepResult maybeStep(Step step) {
    final result = step.apply(doc);
    if (result.failed == null) addStep(step, result.doc!);
    return result;
  }

  bool get docChanged => steps.isNotEmpty;

  ({int from, int to})? changedRange() {
    var from = 1000000000;
    var to = -1000000000;
    for (var index = 0; index < mapping.maps.length; index++) {
      final map = mapping.maps[index];
      if (index > 0) {
        from = map.map(from, 1);
        to = map.map(to, -1);
      }
      map.forEach((oldStart, oldEnd, newStart, newEnd) {
        if (newStart < from) from = newStart;
        if (newEnd > to) to = newEnd;
      });
    }
    return from == 1000000000 ? null : (from: from, to: to);
  }

  void addStep(Step step, Node document) {
    docs.add(doc);
    steps.add(step);
    mapping.appendMap(step.getMap());
    doc = document;
  }

  Transform replace(int from, [int? to, Slice? slice]) {
    final step = ReplaceOperations.replaceStep(doc, from, to ?? from, slice ?? Slice.empty);
    if (step != null) this.step(step);
    return this;
  }

  Transform replaceWith(int from, int to, Object content) {
    return replace(from, to, Slice(Fragment.from(content), 0, 0));
  }

  Transform delete(int from, int to) {
    return replace(from, to, Slice.empty);
  }

  Transform insert(int position, Object content) {
    return replaceWith(position, position, content);
  }

  Transform replaceRange(int from, int to, Slice slice) {
    ReplaceOperations.replaceRange(this, from, to, slice);
    return this;
  }

  Transform replaceRangeWith(int from, int to, Node node) {
    ReplaceOperations.replaceRangeWith(this, from, to, node);
    return this;
  }

  Transform deleteRange(int from, int to) {
    ReplaceOperations.deleteRange(this, from, to);
    return this;
  }

  Transform lift(NodeRange range, int target) {
    Structure.lift(this, range, target);
    return this;
  }

  Transform join(int position, [int depth = 1]) {
    Structure.join(this, position, depth);
    return this;
  }

  Transform wrap(NodeRange range, List<NodeTypeWithAttrs> wrappers) {
    Structure.wrap(this, range, wrappers);
    return this;
  }

  Transform setBlockType(int from, int? to, NodeType type, [Object? attrs]) {
    Structure.setBlockType(this, from, to ?? from, type, attrs);
    return this;
  }

  Transform setNodeMarkup(int position, [NodeType? type, Attrs? attrs, List<Mark>? marks]) {
    Structure.setNodeMarkup(this, position, type, attrs, marks);
    return this;
  }

  Transform setNodeAttribute(int position, String attribute, Object? value) {
    step(AttrStep(position, attribute, value));
    return this;
  }

  Transform setDocAttribute(String attribute, Object? value) {
    step(DocAttrStep(attribute, value));
    return this;
  }

  Transform addNodeMark(int position, Mark mark) {
    step(AddNodeMarkStep(position, mark));
    return this;
  }

  Transform removeNodeMark(int position, Object mark) {
    final node = doc.nodeAt(position);
    if (node == null) throw RangeError('No node at position $position');
    if (mark is Mark) {
      if (mark.isInSet(node.marks)) step(RemoveNodeMarkStep(position, mark));
    } else {
      final markType = mark as MarkType;
      var set = node.marks;
      final removals = <Step>[];
      for (var found = markType.isInSet(set); found != null; found = markType.isInSet(set)) {
        removals.add(RemoveNodeMarkStep(position, found));
        set = found.removeFromSet(set);
      }
      for (var index = removals.length - 1; index >= 0; index--) {
        step(removals[index]);
      }
    }
    return this;
  }

  Transform split(int position, [int depth = 1, List<NodeTypeWithAttrs?>? typesAfter]) {
    Structure.split(this, position, depth, typesAfter);
    return this;
  }

  Transform addMark(int from, int to, Mark mark) {
    MarkOperations.addMark(this, from, to, mark);
    return this;
  }

  Transform removeMark(int from, int to, [Object? mark]) {
    MarkOperations.removeMark(this, from, to, mark);
    return this;
  }

  Transform clearIncompatible(int position, NodeType parentType, [ContentMatch? match]) {
    MarkOperations.clearIncompatible(this, position, parentType, match);
    return this;
  }
}
