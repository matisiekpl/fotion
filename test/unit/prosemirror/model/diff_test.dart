import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';

import '../support/schema.dart';

void main() {
  group('findDiffStart', () {
    void start(Node first, Node second) => expect(first.content.findDiffStart(second.content), first.tag['a']);

    test('returns null for identical nodes', () {
      start(doc(p('a', em('b')), p('hello'), blockquote(h1('bye'))), doc(p('a', em('b')), p('hello'), blockquote(h1('bye'))));
    });
    test('notices when one node is longer', () {
      start(doc(p('a', em('b')), p('hello'), blockquote(h1('bye')), '<a>'), doc(p('a', em('b')), p('hello'), blockquote(h1('bye')), p('oops')));
    });
    test('notices when one node is shorter', () {
      start(doc(p('a', em('b')), p('hello'), blockquote(h1('bye')), '<a>', p('oops')), doc(p('a', em('b')), p('hello'), blockquote(h1('bye'))));
    });
    test('notices differing marks', () => start(doc(p('a<a>', em('b'))), doc(p('a', strong('b')))));
    test('stops at longer text', () => start(doc(p('foo<a>bar', em('b'))), doc(p('foo', em('b')))));
    test('stops at a different character', () => start(doc(p('foo<a>bar')), doc(p('foocar'))));
    test('stops at a different node type', () => start(doc(p('a'), '<a>', p('b')), doc(p('a'), h1('b'))));
    test('works when the difference is at the start', () => start(doc('<a>', p('b')), doc(h1('b'))));
    test('notices a different attribute', () => start(doc(p('a'), '<a>', h1('foo')), doc(p('a'), h2('foo'))));
    test('does not split surrogate pairs', () => expect(doc(p('a😀')).content.findDiffStart(doc(p('a😃')).content), 2));
  });

  group('findDiffEnd', () {
    void end(Node first, Node second) => expect(first.content.findDiffEnd(second.content)?.a, first.tag['a']);

    test('returns null when there is no difference', () {
      end(doc(p('a', em('b')), p('hello'), blockquote(h1('bye'))), doc(p('a', em('b')), p('hello'), blockquote(h1('bye'))));
    });
    test('notices when the second doc is longer', () {
      end(doc('<a>', p('a', em('b')), p('hello'), blockquote(h1('bye'))), doc(p('oops'), p('a', em('b')), p('hello'), blockquote(h1('bye'))));
    });
    test('notices when the second doc is shorter', () {
      end(doc(p('oops'), '<a>', p('a', em('b')), p('hello'), blockquote(h1('bye'))), doc(p('a', em('b')), p('hello'), blockquote(h1('bye'))));
    });
    test('notices different styles', () => end(doc(p('a', em('b'), '<a>c')), doc(p('a', strong('b'), 'c'))));
    test('spots longer text', () => end(doc(p('bar<a>foo', em('b'))), doc(p('foo', em('b')))));
    test('spots different text', () => end(doc(p('foob<a>ar')), doc(p('foocar'))));
    test('notices different nodes', () => end(doc(p('a'), '<a>', p('b')), doc(h1('a'), p('b'))));
    test('notices a difference at the end', () => end(doc(p('b'), '<a>'), doc(h1('b'))));
    test('handles a similar start', () => end(doc('<a>', p('hello')), doc(p('hey'), p('hello'))));
  });
}
