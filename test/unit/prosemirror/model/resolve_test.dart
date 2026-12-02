import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';

import '../support/schema.dart';

class Expected {
  final Node node;
  final int start;
  final int end;

  Expected(this.node, this.start, this.end);
}

void main() {
  final testDocument = doc(p('ab'), blockquote(p(em('cd'), 'ef')));
  final documentEntry = Expected(testDocument, 0, 12);
  final firstParagraph = Expected(testDocument.child(0), 1, 3);
  final quote = Expected(testDocument.child(1), 5, 11);
  final secondParagraph = Expected(quote.node.child(0), 6, 10);

  test('reflects the document structure', () {
    final expected = <int, List<Object?>>{
      0: [documentEntry, 0, null, firstParagraph.node],
      1: [documentEntry, firstParagraph, 0, null, 'ab'],
      2: [documentEntry, firstParagraph, 1, 'a', 'b'],
      3: [documentEntry, firstParagraph, 2, 'ab', null],
      4: [documentEntry, 4, firstParagraph.node, quote.node],
      5: [documentEntry, quote, 0, null, secondParagraph.node],
      6: [documentEntry, quote, secondParagraph, 0, null, 'cd'],
      7: [documentEntry, quote, secondParagraph, 1, 'c', 'd'],
      8: [documentEntry, quote, secondParagraph, 2, 'cd', 'ef'],
      9: [documentEntry, quote, secondParagraph, 3, 'e', 'f'],
      10: [documentEntry, quote, secondParagraph, 4, 'ef', null],
      11: [documentEntry, quote, 6, secondParagraph.node, null],
      12: [documentEntry, 12, quote.node, null],
    };
    for (var position = 0; position <= testDocument.content.size; position++) {
      final resolved = testDocument.resolve(position);
      final entry = expected[position]!;
      expect(resolved.depth, entry.length - 4);
      for (var index = 0; index < entry.length - 3; index++) {
        final level = entry[index] as Expected;
        expect(resolved.node(index).eq(level.node), isTrue);
        expect(resolved.start(index), level.start);
        expect(resolved.end(index), level.end);
        if (index > 0) {
          expect(resolved.before(index), level.start - 1);
          expect(resolved.after(index), level.end + 1);
        }
      }
      expect(resolved.parentOffset, entry[entry.length - 3]);
      void check(Node? actual, Object? wanted) {
        if (wanted is String) {
          expect(actual!.textContent, wanted);
        } else if (wanted == null) {
          expect(actual, isNull);
        } else {
          expect(identical(actual, wanted), isTrue);
        }
      }

      check(resolved.nodeBefore, entry[entry.length - 2]);
      check(resolved.nodeAfter, entry[entry.length - 1]);
    }
  });

  test('has a working posAtIndex method', () {
    final document = doc(blockquote(p('one'), blockquote(p('two ', em('three')), p('four'))));
    final resolved = document.resolve(12);
    expect(resolved.posAtIndex(0), 8);
    expect(resolved.posAtIndex(1), 12);
    expect(resolved.posAtIndex(2), 17);
    expect(resolved.posAtIndex(0, 2), 7);
    expect(resolved.posAtIndex(1, 2), 18);
    expect(resolved.posAtIndex(2, 2), 24);
    expect(resolved.posAtIndex(0, 1), 1);
    expect(resolved.posAtIndex(1, 1), 6);
    expect(resolved.posAtIndex(2, 1), 25);
    expect(resolved.posAtIndex(0, 0), 0);
    expect(resolved.posAtIndex(1, 0), 26);
  });

  test('caches resolved positions', () {
    final document = doc(p('abc'));
    expect(identical(document.resolve(2), document.resolve(2)), isTrue);
    expect(identical(document.resolveNoCache(2), document.resolve(2)), isFalse);
  });

  test('throws on out of range positions', () {
    expect(() => doc(p('a')).resolve(10), throwsRangeError);
  });
}
