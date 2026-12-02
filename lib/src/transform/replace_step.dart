import '../model/model.dart';
import 'map.dart';
import 'step.dart';

class ReplaceStep extends Step {
  final int from;
  final int to;
  final Slice slice;
  final bool structure;

  static int mapBias = 1;

  ReplaceStep(this.from, this.to, this.slice, [this.structure = false]);

  @override
  StepResult apply(Node document) {
    if (structure && ReplaceStep.contentBetween(document, from, to)) {
      return StepResult.fail('Structure replace would overwrite content');
    }
    return StepResult.fromReplace(document, from, to, slice);
  }

  @override
  StepMap getMap() => StepMap([from, to - from, slice.size]);

  @override
  Step invert(Node document) {
    return ReplaceStep(from, from + slice.size, document.slice(from, to));
  }

  @override
  Step? map(Mappable mapping) {
    final mappedTo = mapping.mapResult(to, -1);
    final mappedFrom = from == to && ReplaceStep.mapBias < 0 ? mappedTo : mapping.mapResult(from, 1);
    if (mappedFrom.deletedAcross && mappedTo.deletedAcross) return null;
    return ReplaceStep(mappedFrom.pos, mappedFrom.pos > mappedTo.pos ? mappedFrom.pos : mappedTo.pos, slice, structure);
  }

  @override
  Step? merge(Step other) {
    if (other is! ReplaceStep || other.structure || structure) return null;
    if (from + slice.size == other.from && slice.openEnd == 0 && other.slice.openStart == 0) {
      final merged = slice.size + other.slice.size == 0
          ? Slice.empty
          : Slice(slice.content.append(other.slice.content), slice.openStart, other.slice.openEnd);
      return ReplaceStep(from, to + (other.to - other.from), merged, structure);
    } else if (other.to == from && slice.openStart == 0 && other.slice.openEnd == 0) {
      final merged = slice.size + other.slice.size == 0
          ? Slice.empty
          : Slice(other.slice.content.append(slice.content), other.slice.openStart, slice.openEnd);
      return ReplaceStep(other.from, to, merged, structure);
    }
    return null;
  }

  @override
  Map<String, Object?> toJson() {
    final result = <String, Object?>{'stepType': 'replace', 'from': from, 'to': to};
    if (slice.size != 0) result['slice'] = slice.toJson();
    if (structure) result['structure'] = true;
    return result;
  }

  static ReplaceStep fromJson(Schema schema, Map<String, Object?> json) {
    return ReplaceStep(
      Step.readInteger(json, 'from', 'ReplaceStep'),
      Step.readInteger(json, 'to', 'ReplaceStep'),
      Slice.fromJson(schema, json['slice']),
      json['structure'] == true,
    );
  }

  static bool contentBetween(Node document, int from, int to) {
    final resolvedFrom = document.resolve(from);
    var distance = to - from;
    var depth = resolvedFrom.depth;
    while (distance > 0 && depth > 0 && resolvedFrom.indexAfter(depth) == resolvedFrom.node(depth).childCount) {
      depth--;
      distance--;
    }
    if (distance > 0) {
      var next = resolvedFrom.node(depth).maybeChild(resolvedFrom.indexAfter(depth));
      while (distance > 0) {
        if (next == null || next.isLeaf) return true;
        next = next.firstChild;
        distance--;
      }
    }
    return false;
  }
}

class ReplaceAroundStep extends Step {
  final int from;
  final int to;
  final int gapFrom;
  final int gapTo;
  final Slice slice;
  final int insert;
  final bool structure;

  ReplaceAroundStep(this.from, this.to, this.gapFrom, this.gapTo, this.slice, this.insert, [this.structure = false]);

  @override
  StepResult apply(Node document) {
    if (structure && (ReplaceStep.contentBetween(document, from, gapFrom) || ReplaceStep.contentBetween(document, gapTo, to))) {
      return StepResult.fail('Structure gap-replace would overwrite content');
    }
    final gap = document.slice(gapFrom, gapTo);
    if (gap.openStart != 0 || gap.openEnd != 0) return StepResult.fail('Gap is not a flat range');
    final inserted = slice.insertAt(insert, gap.content);
    if (inserted == null) return StepResult.fail('Content does not fit in gap');
    return StepResult.fromReplace(document, from, to, inserted);
  }

  @override
  StepMap getMap() {
    return StepMap([from, gapFrom - from, insert, gapTo, to - gapTo, slice.size - insert]);
  }

  @override
  Step invert(Node document) {
    final gap = gapTo - gapFrom;
    return ReplaceAroundStep(
      from,
      from + slice.size + gap,
      from + insert,
      from + insert + gap,
      document.slice(from, to).removeBetween(gapFrom - from, gapTo - from),
      gapFrom - from,
      structure,
    );
  }

  @override
  Step? map(Mappable mapping) {
    final mappedFrom = mapping.mapResult(from, 1);
    final mappedTo = mapping.mapResult(to, -1);
    final mappedGapFrom = from == gapFrom ? mappedFrom.pos : mapping.map(gapFrom, -1);
    final mappedGapTo = to == gapTo ? mappedTo.pos : mapping.map(gapTo, 1);
    if ((mappedFrom.deletedAcross && mappedTo.deletedAcross) ||
        mappedGapFrom < mappedFrom.pos ||
        mappedGapTo > mappedTo.pos ||
        mappedGapFrom > mappedGapTo) {
      return null;
    }
    return ReplaceAroundStep(mappedFrom.pos, mappedTo.pos, mappedGapFrom, mappedGapTo, slice, insert, structure);
  }

  @override
  Map<String, Object?> toJson() {
    final result = <String, Object?>{
      'stepType': 'replaceAround',
      'from': from,
      'to': to,
      'gapFrom': gapFrom,
      'gapTo': gapTo,
      'insert': insert,
    };
    if (slice.size != 0) result['slice'] = slice.toJson();
    if (structure) result['structure'] = true;
    return result;
  }

  static ReplaceAroundStep fromJson(Schema schema, Map<String, Object?> json) {
    return ReplaceAroundStep(
      Step.readInteger(json, 'from', 'ReplaceAroundStep'),
      Step.readInteger(json, 'to', 'ReplaceAroundStep'),
      Step.readInteger(json, 'gapFrom', 'ReplaceAroundStep'),
      Step.readInteger(json, 'gapTo', 'ReplaceAroundStep'),
      Slice.fromJson(schema, json['slice']),
      Step.readInteger(json, 'insert', 'ReplaceAroundStep'),
      json['structure'] == true,
    );
  }
}
