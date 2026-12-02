import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';

import '../support/schema.dart';

void main() {
  void check(Node document, Node expected, int openStart, int openEnd) {
    final slice = document.slice(document.tag['a'] ?? 0, document.tag['b']);
    expect(slice.content.eq(expected.content), isTrue, reason: '${slice.content} vs ${expected.content}');
    expect(slice.openStart, openStart);
    expect(slice.openEnd, openEnd);
  }

  test('can cut half a paragraph', () => check(doc(p('hello<b> world')), doc(p('hello')), 0, 1));
  test('can cut to the end of a pragraph', () => check(doc(p('hello<b>')), doc(p('hello')), 0, 1));
  test('leaves off extra content', () => check(doc(p('hello<b> world'), p('rest')), doc(p('hello')), 0, 1));
  test('preserves styles', () => check(doc(p('hello ', em('WOR<b>LD'))), doc(p('hello ', em('WOR'))), 0, 1));
  test('can cut multiple blocks', () => check(doc(p('a'), p('b<b>')), doc(p('a'), p('b')), 0, 1));
  test('can cut to a top-level position', () => check(doc(p('a'), '<b>', p('b')), doc(p('a')), 0, 0));
  test('can cut to a deep position', () {
    check(doc(blockquote(ul(li(p('a')), li(p('b<b>'))))), doc(blockquote(ul(li(p('a')), li(p('b'))))), 0, 4);
  });
  test('can cut everything after a position', () => check(doc(p('hello<a> world')), doc(p(' world')), 1, 0));
  test('can cut from the start of a textblock', () => check(doc(p('<a>hello')), doc(p('hello')), 1, 0));
  test('leaves off extra content before', () => check(doc(p('foo'), p('bar<a>baz')), doc(p('baz')), 1, 0));
  test('preserves styles after cut', () {
    check(doc(p('a sentence with an ', em('emphasized ', a('li<a>nk')), ' in it')), doc(p(em(a('nk')), ' in it')), 1, 0);
  });
  test('preserves styles started after cut', () {
    check(doc(p('a ', em('sentence'), ' wi<a>th ', em('text'), ' in it')), doc(p('th ', em('text'), ' in it')), 1, 0);
  });
  test('can cut from a top-level position', () => check(doc(p('a'), '<a>', p('b')), doc(p('b')), 0, 0));
  test('can cut from a deep position', () {
    check(doc(blockquote(ul(li(p('a')), li(p('<a>b'))))), doc(blockquote(ul(li(p('b'))))), 4, 0);
  });
  test('can cut part of a text node', () => check(doc(p('hell<a>o wo<b>rld')), p('o wo'), 0, 0));
  test('can cut across paragraphs', () => check(doc(p('on<a>e'), p('t<b>wo')), doc(p('e'), p('t')), 1, 1));
  test('can cut part of marked text', () {
    check(doc(p("here's noth<a>ing and ", em("here's e<b>m"))), p('ing and ', em("here's e")), 0, 0);
  });
  test('can cut across different depths', () {
    check(doc(ul(li(p('hello')), li(p('wo<a>rld')), li(p('x'))), p(em('bo<b>o'))), doc(ul(li(p('rld')), li(p('x'))), p(em('bo'))), 3, 1);
  });
  test('can cut between deeply nested nodes', () {
    check(
      doc(blockquote(p('foo<a>bar'), ul(li(p('a')), li(p('b'), '<b>', p('c'))), p('d'))),
      blockquote(p('bar'), ul(li(p('a')), li(p('b')))),
      1,
      2,
    );
  });
  test('can include parents', () {
    final document = doc(blockquote(p('fo<a>o'), p('bar<b>')));
    final slice = document.slice(document.tag['a']!, document.tag['b'], true);
    expect(slice.toString(), '<blockquote(paragraph("o"), paragraph("bar"))>(2,2)');
  });

  group('json', () {
    test('round trips', () {
      final document = doc(p('fo<a>o'), p('bar<b>'));
      final slice = document.slice(document.tag['a']!, document.tag['b']);
      expect(slice.toJson(), {
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'o'},
            ],
          },
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'bar'},
            ],
          },
        ],
        'openStart': 1,
        'openEnd': 1,
      });
      expect(Slice.fromJson(schema, slice.toJson()), equalsSlice(slice));
      expect(Slice.empty.toJson(), isNull);
      expect(identical(Slice.fromJson(schema, null), Slice.empty), isTrue);
    });

    test('maxOpen opens as far as possible', () {
      final slice = Slice.maxOpen(doc(blockquote(p('a')), p('b')).content);
      expect(slice.openStart, 2);
      expect(slice.openEnd, 1);
    });
  });
}
