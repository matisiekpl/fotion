import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/transform/transform.dart';

import '../support/schema.dart';

void main() {
  final testDocument = doc(p('foobar'));

  Step makeStep(int from, int to, String? value) {
    if (value == '+em') return AddMarkStep(from, to, schema.marks['em']!.create());
    if (value == '-em') return RemoveMarkStep(from, to, schema.marks['em']!.create());
    return ReplaceStep(from, to, value == null ? Slice.empty : Slice(Fragment.from(schema.text(value)), 0, 0));
  }

  void yes(int firstFrom, int firstTo, String? firstValue, int secondFrom, int secondTo, String? secondValue) {
    final first = makeStep(firstFrom, firstTo, firstValue);
    final second = makeStep(secondFrom, secondTo, secondValue);
    final merged = first.merge(second);
    expect(merged, isNotNull);
    expect(merged!.apply(testDocument).doc, equalsNode(second.apply(first.apply(testDocument).doc!).doc!));
  }

  void no(int firstFrom, int firstTo, String? firstValue, int secondFrom, int secondTo, String? secondValue) {
    final first = makeStep(firstFrom, firstTo, firstValue);
    final second = makeStep(secondFrom, secondTo, secondValue);
    expect(first.merge(second), isNull);
  }

  group('merge', () {
    test('merges typing changes', () => yes(2, 2, 'a', 3, 3, 'b'));
    test('merges inverse typing', () => yes(2, 2, 'a', 2, 2, 'b'));
    test("doesn't merge separated typing", () => no(2, 2, 'a', 4, 4, 'b'));
    test("doesn't merge inverted separated typing", () => no(3, 3, 'a', 2, 2, 'b'));
    test('merges adjacent backspaces', () => yes(3, 4, null, 2, 3, null));
    test('merges adjacent deletes', () => yes(2, 3, null, 2, 3, null));
    test("doesn't merge separate backspaces", () => no(1, 2, null, 2, 3, null));
    test('merges backspace and type', () => yes(2, 3, null, 2, 2, 'x'));
    test('merges longer adjacent inserts', () => yes(2, 2, 'quux', 6, 6, 'baz'));
    test('merges inverted longer inserts', () => yes(2, 2, 'quux', 2, 2, 'baz'));
    test('merges longer deletes', () => yes(2, 5, null, 2, 4, null));
    test('merges inverted longer deletes', () => yes(4, 6, null, 2, 4, null));
    test('merges overwrites', () => yes(3, 4, 'x', 4, 5, 'y'));
    test('merges adding adjacent styles', () => yes(1, 2, '+em', 2, 4, '+em'));
    test('merges adding overlapping styles', () => yes(1, 3, '+em', 2, 4, '+em'));
    test("doesn't merge separate styles", () => no(1, 2, '+em', 3, 4, '+em'));
    test('merges removing adjacent styles', () => yes(1, 2, '-em', 2, 4, '-em'));
    test('merges removing overlapping styles', () => yes(1, 3, '-em', 2, 4, '-em'));
    test("doesn't merge removing separate styles", () => no(1, 2, '-em', 3, 4, '-em'));
  });

  group('json', () {
    test('round trips every step type', () {
      final steps = <Step>[
        ReplaceStep(1, 3, Slice(Fragment.from(schema.text('x')), 0, 0), true),
        ReplaceAroundStep(0, 8, 1, 7, Slice(Fragment.from(blockquote()), 0, 0), 1, true),
        AddMarkStep(1, 3, schema.marks['em']!.create()),
        RemoveMarkStep(1, 3, schema.marks['link']!.create({'href': 'x'})),
        AddNodeMarkStep(1, schema.marks['em']!.create()),
        RemoveNodeMarkStep(1, schema.marks['em']!.create()),
        AttrStep(0, 'level', 2),
        DocAttrStep('meta', 'x'),
      ];
      for (final step in steps) {
        final json = step.toJson();
        expect(Step.fromJson(schema, json).toJson(), json);
      }
      expect(ReplaceStep(1, 1, Slice.empty).toJson(), {'stepType': 'replace', 'from': 1, 'to': 1});
    });

    test('rejects unknown step types', () {
      expect(() => Step.fromJson(schema, {'stepType': 'nope'}), throwsRangeError);
      expect(() => Step.jsonID('replace', ReplaceStep.fromJson), throwsRangeError);
    });
  });
}
