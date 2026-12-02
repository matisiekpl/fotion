import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/transform/transform.dart';

import 'builder.dart';

class TransformTesting {
  static Transform invert(Transform transform) {
    final result = Transform(transform.doc);
    for (var index = transform.steps.length - 1; index >= 0; index--) {
      result.step(transform.steps[index].invert(transform.docs[index]));
    }
    return result;
  }

  static void testMapping(Mapping mapping, int position, int newPosition) {
    expect(mapping.map(position, 1), newPosition, reason: 'mapping $position');
    final remap = Mapping([for (final map in mapping.maps) map.invert()]);
    for (var index = mapping.maps.length - 1, mapFrom = mapping.maps.length; index >= 0; index--) {
      remap.appendMap(mapping.maps[index], --mapFrom);
    }
    expect(remap.map(position, 1), position, reason: 'remapping $position');
  }

  static void testStepJson(Transform transform) {
    final replayed = Transform(transform.before);
    for (final step in transform.steps) {
      replayed.step(Step.fromJson(transform.doc.type.schema, step.toJson()));
    }
    expect(replayed.doc, equalsNode(transform.doc));
  }

  static void check(Transform transform, Node expected) {
    expect(transform.doc, equalsNode(expected));
    expect(invert(transform).doc, equalsNode(transform.before));
    testStepJson(transform);
    for (final entry in expected.tag.entries) {
      final before = transform.before.tag[entry.key];
      expect(before, isNotNull, reason: 'missing tag ${entry.key} in source document');
      testMapping(transform.mapping, before!, entry.value);
    }
  }

  static Map<String, NodeSpec> update(Map<String, NodeSpec> nodes, String key, NodeSpec spec) {
    return {for (final entry in nodes.entries) entry.key: entry.key == key ? spec : entry.value};
  }

  static Map<String, NodeSpec> append(Map<String, NodeSpec> nodes, Map<String, NodeSpec> additions) {
    return {
      for (final entry in nodes.entries)
        if (!additions.containsKey(entry.key)) entry.key: entry.value,
      ...additions,
    };
  }
}
