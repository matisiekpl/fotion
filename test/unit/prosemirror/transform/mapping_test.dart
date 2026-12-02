import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/transform/transform.dart';

void main() {
  void testMapping(Mapping mapping, List<List<Object>> cases) {
    final inverted = mapping.invert();
    for (final entry in cases) {
      final from = entry[0] as int;
      final to = entry[1] as int;
      final bias = entry.length > 2 ? entry[2] as int : 1;
      final lossy = entry.length > 3 ? entry[3] as bool : false;
      expect(mapping.map(from, bias), to, reason: 'map $from');
      if (!lossy) expect(inverted.map(to, bias), from, reason: 'inverted map $to');
    }
  }

  void testDeletion(Mapping mapping, int position, int side, String flags) {
    final result = mapping.mapResult(position, side);
    var found = '';
    if (result.deleted) found += 'd';
    if (result.deletedBefore) found += 'b';
    if (result.deletedAfter) found += 'a';
    if (result.deletedAcross) found += 'x';
    expect(found, flags);
  }

  Mapping make(List<Object> arguments) {
    final mapping = Mapping();
    for (final argument in arguments) {
      if (argument is List<int>) {
        mapping.appendMap(StepMap(argument));
      } else {
        (argument as Map<int, int>).forEach(mapping.setMirror);
      }
    }
    return mapping;
  }

  test('can map through a single insertion', () {
    testMapping(make([
      [2, 0, 4],
    ]), [
      [0, 0],
      [2, 6],
      [2, 2, -1],
      [3, 7],
    ]);
  });

  test('can map through a single deletion', () {
    testMapping(make([
      [2, 4, 0],
    ]), [
      [0, 0],
      [2, 2, -1],
      [3, 2, 1, true],
      [6, 2, 1],
      [6, 2, -1, true],
      [7, 3],
    ]);
  });

  test('can map through a single replace', () {
    testMapping(make([
      [2, 4, 4],
    ]), [
      [0, 0],
      [2, 2, 1],
      [4, 6, 1, true],
      [4, 2, -1, true],
      [6, 6, -1],
      [8, 8],
    ]);
  });

  test('can map through a mirrorred delete-insert', () {
    testMapping(make([
      [2, 4, 0],
      [2, 0, 4],
      {0: 1},
    ]), [
      [0, 0],
      [2, 2],
      [4, 4],
      [6, 6],
      [7, 7],
    ]);
  });

  test('cap map through a mirrorred insert-delete', () {
    testMapping(make([
      [2, 0, 4],
      [2, 4, 0],
      {0: 1},
    ]), [
      [0, 0],
      [2, 2],
      [3, 3],
    ]);
  });

  test('can map through an delete-insert with an insert in between', () {
    testMapping(make([
      [2, 4, 0],
      [1, 0, 1],
      [3, 0, 4],
      {0: 2},
    ]), [
      [0, 0],
      [1, 2],
      [4, 5],
      [6, 7],
      [7, 8],
    ]);
  });

  test('assigns the correct deleted flags when deletions happen before', () {
    testDeletion(make([
      [0, 2, 0],
    ]), 2, -1, 'db');
    testDeletion(make([
      [0, 2, 0],
    ]), 2, 1, 'b');
    testDeletion(make([
      [0, 2, 2],
    ]), 2, -1, 'db');
    testDeletion(make([
      [0, 1, 0],
      [0, 1, 0],
    ]), 2, -1, 'db');
    testDeletion(make([
      [0, 1, 0],
    ]), 2, -1, '');
  });

  test('assigns the correct deleted flags when deletions happen after', () {
    testDeletion(make([
      [2, 2, 0],
    ]), 2, -1, 'a');
    testDeletion(make([
      [2, 2, 0],
    ]), 2, 1, 'da');
    testDeletion(make([
      [2, 2, 2],
    ]), 2, 1, 'da');
    testDeletion(make([
      [2, 1, 0],
      [2, 1, 0],
    ]), 2, 1, 'da');
    testDeletion(make([
      [3, 2, 0],
    ]), 2, -1, '');
  });

  test('assigns the correct deleted flags when deletions happen across', () {
    testDeletion(make([
      [0, 4, 0],
    ]), 2, -1, 'dbax');
    testDeletion(make([
      [0, 4, 0],
    ]), 2, 1, 'dbax');
    testDeletion(make([
      [0, 4, 0],
    ]), 2, 1, 'dbax');
    testDeletion(make([
      [0, 1, 0],
      [4, 1, 0],
      [0, 3, 0],
    ]), 2, 1, 'dbax');
  });

  test('assigns the correct deleted flags when deletions happen around', () {
    testDeletion(make([
      [4, 1, 0],
      [0, 1, 0],
    ]), 2, -1, '');
    testDeletion(make([
      [2, 1, 0],
      [0, 2, 0],
    ]), 2, -1, 'dba');
    testDeletion(make([
      [2, 1, 0],
      [0, 1, 0],
    ]), 2, -1, 'a');
    testDeletion(make([
      [3, 1, 0],
      [0, 2, 0],
    ]), 2, -1, 'db');
  });
}
