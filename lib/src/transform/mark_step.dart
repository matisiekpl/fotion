import '../model/model.dart';
import 'map.dart';
import 'step.dart';

abstract class RangeMarkStep extends Step {
  int get from;

  int get to;

  Mark get mark;

  static Fragment mapFragment(Fragment fragment, Node Function(Node child, Node parent, int index) mapper, Node parent) {
    final mapped = <Node>[];
    for (var index = 0; index < fragment.childCount; index++) {
      var child = fragment.child(index);
      if (child.content.size > 0) child = child.copy(mapFragment(child.content, mapper, child));
      if (child.isInline) child = mapper(child, parent, index);
      mapped.add(child);
    }
    return Fragment.fromArray(mapped);
  }

  static void push(List<RangeMarkStep> target, bool adding, int from, int to, Mark mark) {
    final last = target.isNotEmpty ? target[target.length - 1] : null;
    if (last != null && (adding ? last is AddMarkStep : last is RemoveMarkStep) && last.to == from && last.mark.eq(mark)) {
      target[target.length - 1] = adding ? AddMarkStep(last.from, to, mark) : RemoveMarkStep(last.from, to, mark);
    } else {
      target.add(adding ? AddMarkStep(from, to, mark) : RemoveMarkStep(from, to, mark));
    }
  }
}

class AddMarkStep extends RangeMarkStep {
  @override
  final int from;
  @override
  final int to;
  @override
  final Mark mark;

  AddMarkStep(this.from, this.to, this.mark);

  @override
  StepResult apply(Node document) {
    final oldSlice = document.slice(from, to);
    final resolvedFrom = document.resolve(from);
    final parent = resolvedFrom.node(resolvedFrom.sharedDepth(to));
    final slice = Slice(
      RangeMarkStep.mapFragment(oldSlice.content, (node, parent, index) {
        if (!node.isAtom || !parent.type.allowsMarkType(mark.type)) return node;
        return node.mark(mark.addToSet(node.marks));
      }, parent),
      oldSlice.openStart,
      oldSlice.openEnd,
    );
    return StepResult.fromReplace(document, from, to, slice);
  }

  @override
  Step invert(Node document) {
    final steps = <RangeMarkStep>[];
    document.nodesBetween(from, to, (node, position, parent, index) {
      if (node.isInline && node.isAtom) {
        final added = mark.addToSet(node.marks);
        if (!Mark.sameSet(added, node.marks)) {
          final start = from > position ? from : position;
          final end = to < position + node.nodeSize ? to : position + node.nodeSize;
          RangeMarkStep.push(steps, false, start, end, mark);
          for (final existing in node.marks) {
            if (!existing.isInSet(added)) RangeMarkStep.push(steps, true, start, end, existing);
          }
        }
      }
      return null;
    });
    return steps.length == 1 ? steps[0] : MarkSetStep(steps);
  }

  @override
  Step? map(Mappable mapping) {
    final mappedFrom = mapping.map(from, 1);
    final mappedTo = mapping.map(to, -1);
    if (mappedFrom >= mappedTo) return null;
    return AddMarkStep(mappedFrom, mappedTo, mark);
  }

  @override
  Step? merge(Step other) {
    if (other is AddMarkStep && other.mark.eq(mark) && from <= other.to && to >= other.from) {
      return AddMarkStep(from < other.from ? from : other.from, to > other.to ? to : other.to, mark);
    }
    return null;
  }

  @override
  Map<String, Object?> toJson() {
    return {'stepType': 'addMark', 'mark': mark.toJson(), 'from': from, 'to': to};
  }

  static AddMarkStep fromJson(Schema schema, Map<String, Object?> json) {
    return AddMarkStep(
      Step.readInteger(json, 'from', 'AddMarkStep'),
      Step.readInteger(json, 'to', 'AddMarkStep'),
      schema.markFromJson(json['mark']),
    );
  }
}

class RemoveMarkStep extends RangeMarkStep {
  @override
  final int from;
  @override
  final int to;
  @override
  final Mark mark;

  RemoveMarkStep(this.from, this.to, this.mark);

  @override
  StepResult apply(Node document) {
    final oldSlice = document.slice(from, to);
    final slice = Slice(
      RangeMarkStep.mapFragment(oldSlice.content, (node, parent, index) => node.mark(mark.removeFromSet(node.marks)), document),
      oldSlice.openStart,
      oldSlice.openEnd,
    );
    return StepResult.fromReplace(document, from, to, slice);
  }

  @override
  Step invert(Node document) {
    final steps = <RangeMarkStep>[];
    document.nodesBetween(from, to, (node, position, parent, index) {
      if (node.isInline && node.isAtom && mark.isInSet(node.marks)) {
        RangeMarkStep.push(
          steps,
          true,
          from > position ? from : position,
          to < position + node.nodeSize ? to : position + node.nodeSize,
          mark,
        );
      }
      return null;
    });
    return steps.length == 1 ? steps[0] : MarkSetStep(steps);
  }

  @override
  Step? map(Mappable mapping) {
    final mappedFrom = mapping.map(from, 1);
    final mappedTo = mapping.map(to, -1);
    if (mappedFrom >= mappedTo) return null;
    return RemoveMarkStep(mappedFrom, mappedTo, mark);
  }

  @override
  Step? merge(Step other) {
    if (other is RemoveMarkStep && other.mark.eq(mark) && from <= other.to && to >= other.from) {
      return RemoveMarkStep(from < other.from ? from : other.from, to > other.to ? to : other.to, mark);
    }
    return null;
  }

  @override
  Map<String, Object?> toJson() {
    return {'stepType': 'removeMark', 'mark': mark.toJson(), 'from': from, 'to': to};
  }

  static RemoveMarkStep fromJson(Schema schema, Map<String, Object?> json) {
    return RemoveMarkStep(
      Step.readInteger(json, 'from', 'RemoveMarkStep'),
      Step.readInteger(json, 'to', 'RemoveMarkStep'),
      schema.markFromJson(json['mark']),
    );
  }
}

class MarkSetStep extends Step {
  final List<RangeMarkStep> steps;

  MarkSetStep(this.steps);

  @override
  StepResult apply(Node document) {
    var current = document;
    for (final step in steps) {
      final result = step.apply(current);
      if (result.doc == null) return result;
      current = result.doc!;
    }
    return StepResult(current, null);
  }

  @override
  Step invert(Node document) {
    final documents = <Node>[];
    var current = document;
    for (final step in steps) {
      documents.add(current);
      current = step.apply(current).doc ?? current;
    }
    final inverted = <RangeMarkStep>[];
    for (var index = steps.length - 1; index >= 0; index--) {
      final step = steps[index].invert(documents[index]);
      if (step is MarkSetStep) {
        inverted.addAll(step.steps);
      } else if (step is RangeMarkStep) {
        inverted.add(step);
      }
    }
    return MarkSetStep(inverted);
  }

  @override
  Step? map(Mappable mapping) {
    final result = <RangeMarkStep>[];
    for (final step in steps) {
      final mapped = step.map(mapping);
      if (mapped != null) result.add(mapped as RangeMarkStep);
    }
    return result.isNotEmpty ? MarkSetStep(result) : null;
  }

  @override
  Map<String, Object?> toJson() {
    return {
      'stepType': 'markSet',
      'steps': [for (final step in steps) step.toJson()],
    };
  }

  static MarkSetStep fromJson(Schema schema, Map<String, Object?> json) {
    final stepsJson = json['steps'];
    if (stepsJson is! List ||
        !stepsJson.every((step) => step is Map && (step['stepType'] == 'addMark' || step['stepType'] == 'removeMark'))) {
      throw RangeError('Invalid JSON for MarkSetStep');
    }
    return MarkSetStep([for (final step in stepsJson) Step.fromJson(schema, step) as RangeMarkStep]);
  }
}

class AddNodeMarkStep extends Step {
  final int pos;
  final Mark mark;

  AddNodeMarkStep(this.pos, this.mark);

  @override
  StepResult apply(Node document) {
    final node = document.nodeAt(pos);
    if (node == null) return StepResult.fail("No node at mark step's position");
    final updated = node.type.create(node.attrs, null, mark.addToSet(node.marks));
    return StepResult.fromReplace(document, pos, pos + 1, Slice(Fragment.from(updated), 0, node.isLeaf ? 0 : 1));
  }

  @override
  Step invert(Node document) {
    final node = document.nodeAt(pos);
    if (node != null) {
      final newSet = mark.addToSet(node.marks);
      if (newSet.length == node.marks.length) {
        for (final existing in node.marks) {
          if (!existing.isInSet(newSet)) return AddNodeMarkStep(pos, existing);
        }
        return AddNodeMarkStep(pos, mark);
      }
    }
    return RemoveNodeMarkStep(pos, mark);
  }

  @override
  Step? map(Mappable mapping) {
    final mapped = mapping.mapResult(pos, 1);
    return mapped.deletedAfter ? null : AddNodeMarkStep(mapped.pos, mark);
  }

  @override
  Map<String, Object?> toJson() {
    return {'stepType': 'addNodeMark', 'pos': pos, 'mark': mark.toJson()};
  }

  static AddNodeMarkStep fromJson(Schema schema, Map<String, Object?> json) {
    return AddNodeMarkStep(Step.readInteger(json, 'pos', 'AddNodeMarkStep'), schema.markFromJson(json['mark']));
  }
}

class RemoveNodeMarkStep extends Step {
  final int pos;
  final Mark mark;

  RemoveNodeMarkStep(this.pos, this.mark);

  @override
  StepResult apply(Node document) {
    final node = document.nodeAt(pos);
    if (node == null) return StepResult.fail("No node at mark step's position");
    final updated = node.type.create(node.attrs, null, mark.removeFromSet(node.marks));
    return StepResult.fromReplace(document, pos, pos + 1, Slice(Fragment.from(updated), 0, node.isLeaf ? 0 : 1));
  }

  @override
  Step invert(Node document) {
    final node = document.nodeAt(pos);
    if (node == null || !mark.isInSet(node.marks)) return this;
    return AddNodeMarkStep(pos, mark);
  }

  @override
  Step? map(Mappable mapping) {
    final mapped = mapping.mapResult(pos, 1);
    return mapped.deletedAfter ? null : RemoveNodeMarkStep(mapped.pos, mark);
  }

  @override
  Map<String, Object?> toJson() {
    return {'stepType': 'removeNodeMark', 'pos': pos, 'mark': mark.toJson()};
  }

  static RemoveNodeMarkStep fromJson(Schema schema, Map<String, Object?> json) {
    return RemoveNodeMarkStep(Step.readInteger(json, 'pos', 'RemoveNodeMarkStep'), schema.markFromJson(json['mark']));
  }
}
