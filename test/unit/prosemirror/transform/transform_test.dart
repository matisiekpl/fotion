import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/transform/transform.dart';

import '../support/schema.dart';
import '../support/transform.dart';

int tag(Node node, String name) {
  final value = node.tag[name];
  if (value == null) throw StateError('Missing tag $name on $node');
  return value;
}

int endTag(Node node) {
  final value = node.tag['b'];
  return value == null || value == 0 ? tag(node, 'a') : value;
}

void main() {
  final allNodes = {...TestSchema.basicNodes, ...TestSchema.listNodes};

  group('addMark', () {
    void add(Node document, Mark mark, Node expected) {
      TransformTesting.check(Transform(document).addMark(tag(document, 'a'), tag(document, 'b'), mark), expected);
    }

    test('should add a mark', () {
      add(doc(p('hello <a>there<b>!')), schema.mark('strong'), doc(p('hello ', strong('there'), '!')));
    });
    test('should only add a mark once', () {
      add(doc(p('hello ', strong('<a>there'), '!<b>')), schema.mark('strong'), doc(p('hello ', strong('there!'))));
    });
    test('should join overlapping marks', () {
      add(doc(p('one <a>two ', em('three<b> four'))), schema.mark('strong'), doc(p('one ', strong('two ', em('three')), em(' four'))));
    });
    test('should overwrite marks with different attributes', () {
      add(doc(p('this is a ', a('<a>link<b>'))), schema.mark('link', {'href': 'bar'}), doc(p('this is a ', a({'href': 'bar'}, 'link'))));
    });
    test('can add a mark in a nested node', () {
      add(
        doc(p('before'), blockquote(p('the variable is called <a>i<b>')), p('after')),
        schema.mark('code'),
        doc(p('before'), blockquote(p('the variable is called ', code('i'))), p('after')),
      );
    });
    test('can add a mark across blocks', () {
      add(
        doc(p('hi <a>this'), blockquote(p('is')), p('a docu<b>ment'), p('!')),
        schema.mark('em'),
        doc(p('hi ', em('this')), blockquote(p(em('is'))), p(em('a docu'), 'ment'), p('!')),
      );
    });
    test('does not remove non-excluded marks of the same type', () {
      final custom = Schema(const SchemaSpec(
        nodes: {'doc': NodeSpec(content: 'text*'), 'text': NodeSpec()},
        marks: {
          'comment': MarkSpec(excludes: '', attrs: {'id': AttributeSpec()}),
        },
      ));
      final transform = Transform(custom.node('doc', null, custom.text('hi', [custom.mark('comment', {'id': 10})])));
      transform.addMark(0, 2, custom.mark('comment', {'id': 20}));
      expect(transform.doc.firstChild!.marks.length, 2);
    });
    test('can remove multiple excluded marks', () {
      final custom = Schema(const SchemaSpec(
        nodes: {'doc': NodeSpec(content: 'text*'), 'text': NodeSpec()},
        marks: {'big': MarkSpec(excludes: 'small1 small2'), 'small1': MarkSpec(), 'small2': MarkSpec()},
      ));
      final transform = Transform(custom.node('doc', null, custom.text('hi', [custom.mark('small1'), custom.mark('small2')])));
      expect(transform.doc.firstChild!.marks.length, 2);
      transform.addMark(0, 2, custom.mark('big'));
      expect(transform.doc.firstChild!.marks.length, 1);
      expect(transform.doc.firstChild!.marks[0].type.name, 'big');
    });
  });

  group('removeMark', () {
    void remove(Node document, Mark? mark, Node expected) {
      TransformTesting.check(Transform(document).removeMark(tag(document, 'a'), tag(document, 'b'), mark), expected);
    }

    test('can cut a gap', () {
      remove(doc(p(em('hello <a>world<b>!'))), schema.mark('em'), doc(p(em('hello '), 'world', em('!'))));
    });
    test("doesn't do anything when there's no mark", () {
      remove(doc(p(em('hello'), ' <a>world<b>!')), schema.mark('em'), doc(p(em('hello'), ' <a>world<b>!')));
    });
    test('can remove marks from nested nodes', () {
      remove(doc(p(em('one ', strong('<a>two<b>'), ' three'))), schema.mark('strong'), doc(p(em('one two three'))));
    });
    test('can remove a link', () {
      remove(doc(p('<a>hello ', a('link<b>'))), schema.mark('link', {'href': 'foo'}), doc(p('hello link')));
    });
    test("doesn't remove a non-matching link", () {
      remove(doc(p('<a>hello ', a('link<b>'))), schema.mark('link', {'href': 'bar'}), doc(p('hello ', a('link'))));
    });
    test('can remove across blocks', () {
      remove(
        doc(blockquote(p(em('much <a>em')), p(em('here too'))), p('between', em('...')), p(em('end<b>'))),
        schema.mark('em'),
        doc(blockquote(p(em('much '), 'em'), p('here too')), p('between...'), p('end')),
      );
    });
    test('can remove everything', () {
      remove(doc(p('<a>hello, ', em('this is ', strong('much'), ' ', a('markup<b>')))), null, doc(p('<a>hello, this is much markup')));
    });
    test('can remove more than one mark of the same type from a block', () {
      final custom = Schema(const SchemaSpec(
        nodes: {'doc': NodeSpec(content: 'text*'), 'text': NodeSpec()},
        marks: {
          'comment': MarkSpec(excludes: '', attrs: {'id': AttributeSpec()}),
        },
      ));
      final transform = Transform(custom.node('doc', null, custom.text('hi', [custom.mark('comment', {'id': 1}), custom.mark('comment', {'id': 2})])));
      expect(transform.doc.firstChild!.marks.length, 2);
      transform.removeMark(0, 2, custom.marks['comment']);
      expect(transform.doc.firstChild!.marks.length, 0);
    });
  });

  group('insert', () {
    void insert(Node document, Object nodes, Node expected) {
      TransformTesting.check(Transform(document).insert(tag(document, 'a'), nodes), expected);
    }

    test('can insert a break', () => insert(doc(p('hello<a>there')), schema.node('hard_break'), doc(p('hello', br(), '<a>there'))));
    test('can insert an empty paragraph at the top', () {
      insert(doc(p('one'), '<a>', p('two<2>')), schema.node('paragraph'), doc(p('one'), p(), '<a>', p('two<2>')));
    });
    test('can insert two block nodes', () {
      insert(
        doc(p('one'), '<a>', p('two<2>')),
        [schema.node('paragraph', null, [schema.text('hi')]), schema.node('horizontal_rule')],
        doc(p('one'), p('hi'), hr(), '<a>', p('two<2>')),
      );
    });
    test('can insert at the end of a blockquote', () {
      insert(doc(blockquote(p('he<before>y'), '<a>'), p('after<after>')), schema.node('paragraph'),
          doc(blockquote(p('he<before>y'), p()), p('after<after>')));
    });
    test('can insert at the start of a blockquote', () {
      insert(doc(blockquote('<a>', p('he<1>y')), p('after<2>')), schema.node('paragraph'),
          doc(blockquote(p(), '<a>', p('he<1>y')), p('after<2>')));
    });
    test('will wrap a node with the suitable parent', () {
      insert(doc(p('foo<a>bar')), schema.nodes['list_item']!.createAndFill()!, doc(p('foo'), ol(li(p())), p('bar')));
    });
  });

  group('delete', () {
    void delete(Node document, Node expected) {
      TransformTesting.check(Transform(document).delete(tag(document, 'a'), tag(document, 'b')), expected);
    }

    test('can delete a word', () {
      delete(doc(p('<1>one'), '<a>', p('tw<2>o'), '<b>', p('<3>three')), doc(p('<1>one'), '<a><2>', p('<3>three')));
    });
    test('preserves content constraints', () => delete(doc(blockquote('<a>', p('hi'), '<b>'), p('x')), doc(blockquote(p()), p('x'))));
    test('preserves positions after the range', () {
      delete(doc(blockquote(p('a'), '<a>', p('b'), '<b>'), p('c<1>')), doc(blockquote(p('a')), p('c<1>')));
    });
    test("doesn't join incompatible nodes", () => delete(doc(pre('fo<a>o'), p('b<b>ar', img())), doc(pre('fo'), p('ar', img()))));
    test("doesn't join when marks are incompatible", () => delete(doc(pre('fo<a>o'), p(em('b<b>ar'))), doc(pre('fo'), p(em('ar')))));
  });

  final linebreakSchema = Schema(SchemaSpec(
    nodes: TransformTesting.update(allNodes, 'hard_break', allNodes['hard_break']!.copyWith(linebreakReplacement: true)),
  ));
  final lineDoc = NodeBuilder(linebreakSchema.nodes['doc']!);
  final lineParagraph = NodeBuilder(linebreakSchema.nodes['paragraph']!);
  final linePre = NodeBuilder(linebreakSchema.nodes['code_block']!);
  final lineBreak = NodeBuilder(linebreakSchema.nodes['hard_break']!);
  final lineHeading = NodeBuilder(linebreakSchema.nodes['heading']!, {'level': 1});

  group('join', () {
    void join(Node document, Node expected) {
      TransformTesting.check(Transform(document).join(tag(document, 'a')), expected);
    }

    test('can join blocks', () {
      join(doc(blockquote(p('<before>a')), '<a>', blockquote(p('b')), p('after<after>')),
          doc(blockquote(p('<before>a'), '<a>', p('b')), p('after<after>')));
    });
    test('can join compatible blocks', () => join(doc(h1('foo'), '<a>', p('bar')), doc(h1('foobar'))));
    test('can join nested blocks', () {
      join(doc(blockquote(blockquote(p('a'), p('b<before>')), '<a>', blockquote(p('c'), p('d<after>')))),
          doc(blockquote(blockquote(p('a'), p('b<before>'), '<a>', p('c'), p('d<after>')))));
    });
    test('can join lists', () {
      join(doc(ol(li(p('one')), li(p('two'))), '<a>', ol(li(p('three')))), doc(ol(li(p('one')), li(p('two')), '<a>', li(p('three')))));
    });
    test('can join list items', () {
      join(doc(ol(li(p('one')), li(p('two')), '<a>', li(p('three')))), doc(ol(li(p('one')), li(p('two'), '<a>', p('three')))));
    });
    test('can join textblocks', () => join(doc(p('foo'), '<a>', p('bar')), doc(p('foo<a>bar'))));
    test('converts newlines to line breaks', () {
      join(lineDoc(lineParagraph('one'), '<a>', linePre('two\nthree')), lineDoc(lineParagraph('one<a>two', lineBreak(), 'three')));
    });
    test('converts line breaks to newlines', () {
      join(lineDoc(linePre('one'), '<a>', lineParagraph('two', lineBreak(), 'three')), lineDoc(linePre('one<a>two\nthree')));
    });
  });

  group('split', () {
    void split(Node document, Node? expected, [int depth = 1, List<NodeTypeWithAttrs?>? typesAfter]) {
      if (expected == null) {
        expect(() => Transform(document).split(tag(document, 'a'), depth, typesAfter), throwsA(anything));
      } else {
        TransformTesting.check(Transform(document).split(tag(document, 'a'), depth, typesAfter), expected);
      }
    }

    test('can split a textblock', () => split(doc(p('foo<a>bar')), doc(p('foo'), p('<a>bar'))));
    test('correctly maps positions', () {
      split(doc(p('<1>a'), p('<2>foo<a>bar<3>'), p('<4>b')), doc(p('<1>a'), p('<2>foo'), p('<a>bar<3>'), p('<4>b')));
    });
    test('can split two deep', () {
      split(doc(blockquote(blockquote(p('foo<a>bar'))), p('after<1>')),
          doc(blockquote(blockquote(p('foo')), blockquote(p('<a>bar'))), p('after<1>')), 2);
    });
    test('can split three deep', () {
      split(doc(blockquote(blockquote(p('foo<a>bar'))), p('after<1>')),
          doc(blockquote(blockquote(p('foo'))), blockquote(blockquote(p('<a>bar'))), p('after<1>')), 3);
    });
    test('can split at end', () => split(doc(blockquote(p('hi<a>'))), doc(blockquote(p('hi'), p('<a>')))));
    test('can split at start', () => split(doc(blockquote(p('<a>hi'))), doc(blockquote(p(), p('<a>hi')))));
    test('can split inside a list item', () {
      split(doc(ol(li(p('one<1>')), li(p('two<a>three')), li(p('four<2>')))),
          doc(ol(li(p('one<1>')), li(p('two'), p('<a>three')), li(p('four<2>')))));
    });
    test('can split a list item', () {
      split(doc(ol(li(p('one<1>')), li(p('two<a>three')), li(p('four<2>')))),
          doc(ol(li(p('one<1>')), li(p('two')), li(p('<a>three')), li(p('four<2>')))), 2);
    });
    test('respects the type param', () {
      split(doc(h1('hell<a>o!')), doc(h1('hell'), p('<a>o!')), 1, [NodeTypeWithAttrs(schema.nodes['paragraph']!)]);
    });
    test('preserves content constraints before', () => split(doc(blockquote('<a>', p('x'))), null));
    test('preserves content constraints after', () => split(doc(blockquote(p('x'), '<a>')), null));
  });

  group('lift', () {
    void lift(Node document, Node expected) {
      final range = document.resolve(tag(document, 'a')).blockRange(document.resolve(endTag(document)))!;
      TransformTesting.check(Transform(document).lift(range, Structure.liftTarget(range)!), expected);
    }

    test('can lift a block out of the middle of its parent', () {
      lift(doc(blockquote(p('<before>one'), p('<a>two'), p('<after>three'))),
          doc(blockquote(p('<before>one')), p('<a>two'), blockquote(p('<after>three'))));
    });
    test('can lift a block from the start of its parent', () {
      lift(doc(blockquote(p('<a>two'), p('<after>three'))), doc(p('<a>two'), blockquote(p('<after>three'))));
    });
    test('can lift a block from the end of its parent', () {
      lift(doc(blockquote(p('<before>one'), p('<a>two'))), doc(blockquote(p('<before>one')), p('<a>two')));
    });
    test('can lift a single child', () => lift(doc(blockquote(p('<a>t<in>wo'))), doc(p('<a>t<in>wo'))));
    test('can lift multiple blocks', () {
      lift(doc(blockquote(blockquote(p('on<a>e'), p('tw<b>o')), p('three'))), doc(blockquote(p('on<a>e'), p('tw<b>o'), p('three'))));
    });
    test('finds a valid range from a lopsided selection', () {
      lift(doc(p('start'), blockquote(blockquote(p('a'), p('<a>b')), p('<b>c'))), doc(p('start'), blockquote(p('a'), p('<a>b')), p('<b>c')));
    });
    test('can lift from a nested node', () {
      lift(doc(blockquote(blockquote(p('<1>one'), p('<a>two'), p('<3>three'), p('<b>four'), p('<5>five')))),
          doc(blockquote(blockquote(p('<1>one')), p('<a>two'), p('<3>three'), p('<b>four'), blockquote(p('<5>five')))));
    });
    test('can lift from a list', () {
      lift(doc(ul(li(p('one')), li(p('two<a>')), li(p('three')))), doc(ul(li(p('one'))), p('two<a>'), ul(li(p('three')))));
    });
    test('can lift from the end of a list', () {
      lift(doc(ul(li(p('a')), li(p('b<a>')), '<1>')), doc(ul(li(p('a'))), p('b<a>'), '<1>'));
    });
  });

  group('wrap', () {
    void wrap(Node document, Node expected, String type, [Attrs? attrs]) {
      final range = document.resolve(tag(document, 'a')).blockRange(document.resolve(endTag(document)))!;
      TransformTesting.check(Transform(document).wrap(range, Structure.findWrapping(range, schema.nodes[type]!, attrs)!), expected);
    }

    test('can wrap in a blockquote', () {
      wrap(doc(p('one'), p('<a>two'), p('three')), doc(p('one'), blockquote(p('<a>two')), p('three')), 'blockquote');
    });
    test('can wrap two paragraphs', () {
      wrap(doc(p('one<1>'), p('<a>two'), p('<b>three'), p('four<4>')),
          doc(p('one<1>'), blockquote(p('<a>two'), p('three')), p('four<4>')), 'blockquote');
    });
    test('can wrap in a list', () {
      wrap(doc(p('<a>one'), p('<b>two')), doc(ol(li(p('<a>one'), p('<b>two')))), 'ordered_list');
    });
    test('can wrap in a nested list', () {
      wrap(doc(ol(li(p('<1>one')), li(p('...'), p('<a>two'), p('<b>three')), li(p('<4>four')))),
          doc(ol(li(p('<1>one')), li(p('...'), ol(li(p('<a>two'), p('<b>three')))), li(p('<4>four')))), 'ordered_list');
    });
    test('includes half-covered parent nodes', () {
      wrap(doc(blockquote(p('<1>one'), p('two<a>')), p('three<b>')),
          doc(blockquote(blockquote(p('<1>one'), p('two<a>')), p('three<b>'))), 'blockquote');
    });
  });

  group('setBlockType', () {
    void type(Node document, Node expected, String nodeType, [Object? attrs]) {
      TransformTesting.check(
        Transform(document).setBlockType(tag(document, 'a'), endTag(document), document.type.schema.nodes[nodeType]!, attrs),
        expected,
      );
    }

    test('can change a single textblock', () => type(doc(p('am<a> i')), doc(h2('am i')), 'heading', {'level': 2}));
    test('can change multiple blocks', () {
      type(doc(h1('<a>hello'), p('there'), p('<b>you'), p('end')), doc(pre('hello'), pre('there'), pre('you'), p('end')), 'code_block');
    });
    test('can change a wrapped block', () {
      type(doc(blockquote(p('one<a>'), p('two<b>'))), doc(blockquote(h1('one<a>'), h1('two<b>'))), 'heading', {'level': 1});
    });
    test('clears markup when necessary', () => type(doc(p('hello<a> ', em('world'))), doc(pre('hello world')), 'code_block'));
    test('removes non-allowed nodes', () {
      type(doc(p('<a>one', img(), 'two', img(), 'three')), doc(pre('onetwothree')), 'code_block');
    });
    test('removes newlines in non-code', () => type(doc(pre('<a>one\ntwo\nthree')), doc(p('one two three')), 'paragraph'));
    test('only clears markup when needed', () {
      type(doc(p('hello<a> ', em('world'))), doc(h1('hello<a> ', em('world'))), 'heading', {'level': 1});
    });
    test('works after another step', () {
      final document = doc(p('f<x>oob<y>ar'), p('baz<a>'));
      final transform = Transform(document).delete(tag(document, 'x'), tag(document, 'y'));
      final position = transform.mapping.map(tag(document, 'a'));
      transform.setBlockType(position, position, schema.nodes['heading']!, {'level': 1});
      TransformTesting.check(transform, doc(p('f<x><y>ar'), h1('baz<a>')));
    });
    test("skips nodes that can't be changed due to constraints", () {
      type(doc(p('<a>hello', img()), p('okay'), ul(li(p('foo<b>')))), doc(pre('<a>hello'), pre('okay'), ul(li(p('foo<b>')))), 'code_block');
    });
    test('converts newlines to linebreak replacements when appropriate', () {
      type(lineDoc(linePre('<a>one\ntwo\nthree')), lineDoc(lineParagraph('<a>one', lineBreak(), 'two', lineBreak(), 'three')), 'paragraph');
      type(lineDoc(lineParagraph('<a>one\ntwo')), lineDoc(linePre('<a>one\ntwo')), 'code_block');
    });
    test('converts linebreak replacements to newlines when appropriate', () {
      type(lineDoc(lineParagraph('<a>one', lineBreak(), 'two', lineBreak(), 'three')), lineDoc(linePre('<a>one\ntwo\nthree')), 'code_block');
      type(
        lineDoc(lineParagraph('<a>one', lineBreak(), 'two', lineBreak(), 'three')),
        lineDoc(lineHeading('<a>one', lineBreak(), 'two', lineBreak(), 'three')),
        'heading',
        {'level': 1},
      );
    });
    test('can base attributes on previous attributes', () {
      type(doc('<a>', h1('a'), p('b'), '<b>'), doc(h2('a'), h1('b')), 'heading',
          (Node node) => <String, Object?>{'level': ((node.attrs['level'] as int?) ?? 0) + 1});
    });
  });

  group('setNodeMarkup', () {
    void markup(Node document, Node expected, String type, [Attrs? attrs]) {
      TransformTesting.check(Transform(document).setNodeMarkup(tag(document, 'a'), schema.nodes[type], attrs), expected);
    }

    test('can change a textblock', () => markup(doc('<a>', p('foo')), doc(h1('foo')), 'heading', {'level': 1}));
    test('can change an inline node', () {
      markup(doc(p('foo<a>', img(), 'bar')), doc(p('foo', img({'src': 'bar', 'alt': 'y'}), 'bar')), 'image', {'src': 'bar', 'alt': 'y'});
    });
  });

  group('replace', () {
    void replace(Node document, Object? source, Node expected) {
      final slice = source == null
          ? Slice.empty
          : source is Slice
              ? source
              : (source as Node).slice(tag(source, 'a'), tag(source, 'b'));
      TransformTesting.check(Transform(document).replace(tag(document, 'a'), endTag(document), slice), expected);
    }

    test('can delete text', () => replace(doc(p('hell<a>o y<b>ou')), null, doc(p('hell<a><b>ou'))));
    test('can join blocks', () => replace(doc(p('hell<a>o'), p('y<b>ou')), null, doc(p('hell<a><b>ou'))));
    test('can delete right-leaning lopsided regions', () {
      replace(doc(blockquote(p('ab<a>c')), '<b>', p('def')), null, doc(blockquote(p('ab<a>')), '<b>', p('def')));
    });
    test('can delete left-leaning lopsided regions', () {
      replace(doc(p('abc'), '<a>', blockquote(p('d<b>ef'))), null, doc(p('abc'), '<a>', blockquote(p('<b>ef'))));
    });
    test('can overwrite text', () => replace(doc(p('hell<a>o y<b>ou')), doc(p('<a>i k<b>')), doc(p('hell<a>i k<b>ou'))));
    test('can insert text', () => replace(doc(p('hell<a><b>o')), doc(p('<a>i k<b>')), doc(p('helli k<a><b>o'))));
    test('can add a textblock', () {
      replace(doc(p('hello<a>you')), doc('<a>', p('there'), '<b>'), doc(p('hello'), p('there'), p('<a>you')));
    });
    test('can insert while joining textblocks', () {
      replace(doc(h1('he<a>llo'), p('arg<b>!')), doc(p('1<a>2<b>3')), doc(h1('he2!')));
    });
    test('will match open list items', () {
      replace(doc(ol(li(p('one<a>')), li(p('three')))), doc(ol(li(p('<a>half')), li(p('two')), '<b>')),
          doc(ol(li(p('onehalf')), li(p('two')), li(p('three')))));
    });
    test('merges blocks across deleted content', () => replace(doc(p('a<a>'), p('b'), p('<b>c')), null, doc(p('a<a><b>c'))));
    test('can merge text down from nested nodes', () {
      replace(doc(h1('wo<a>ah'), blockquote(p('ah<b>ha'))), null, doc(h1('wo<a><b>ha')));
    });
    test('can merge text up into nested nodes', () {
      replace(doc(blockquote(p('foo<a>bar')), p('middle'), h1('quux<b>baz')), null, doc(blockquote(p('foo<a><b>baz'))));
    });
    test('will join multiple levels when possible', () {
      replace(doc(blockquote(ul(li(p('a')), li(p('b<a>')), li(p('c')), li(p('<b>d')), li(p('e'))))), null,
          doc(blockquote(ul(li(p('a')), li(p('b<a><b>d')), li(p('e'))))));
    });
    test('can replace a piece of text', () {
      replace(doc(p('he<before>llo<a> w<after>orld')), doc(p('<a> big<b>')), doc(p('he<before>llo big w<after>orld')));
    });
    test('respects open empty nodes at the edges', () {
      replace(doc(p('one<a>two')), doc(p('a<a>'), p('hello'), p('<b>b')), doc(p('one'), p('hello'), p('<a>two')));
    });
    test('can completely overwrite a paragraph', () {
      replace(doc(p('one<a>'), p('t<inside>wo'), p('<b>three<end>')), doc(p('a<a>'), p('TWO'), p('<b>b')),
          doc(p('one<a>'), p('TWO'), p('<inside>three<end>')));
    });
    test('joins marks', () {
      replace(doc(p('foo ', em('bar<a>baz'), '<b> quux')), doc(p('foo ', em('xy<a>zzy'), ' foo<b>')), doc(p('foo ', em('barzzy'), ' foo quux')));
    });
    test('can replace text with a break', () {
      replace(doc(p('foo<a>b<inside>b<b>bar')), doc(p('<a>', br(), '<b>')), doc(p('foo', br(), '<inside>bar')));
    });
    test('can join different blocks', () => replace(doc(h1('hell<a>o'), p('by<b>e')), null, doc(h1('helle'))));
    test('can restore a list parent', () {
      replace(doc(h1('hell<a>o'), '<b>'), doc(ol(li(p('on<a>e')), li(p('tw<b>o')))), doc(h1('helle'), ol(li(p('tw')))));
    });
    test('can restore a list parent and join text after it', () {
      replace(doc(h1('hell<a>o'), p('yo<b>u')), doc(ol(li(p('on<a>e')), li(p('tw<b>o')))), doc(h1('helle'), ol(li(p('twu')))));
    });
    test('can insert into an empty block', () => replace(doc(p('a'), p('<a>'), p('b')), doc(p('x<a>y<b>z')), doc(p('a'), p('y<a>'), p('b'))));
    test("doesn't change the nesting of blocks after the selection", () {
      replace(doc(p('one<a>'), p('two'), p('three')), doc(p('outside<a>'), blockquote(p('inside<b>'))),
          doc(p('one'), blockquote(p('inside')), p('two'), p('three')));
    });
    test('can close a parent node', () {
      replace(doc(blockquote(p('b<a>c'), p('d<b>e'), p('f'))), doc(blockquote(p('x<a>y')), p('after'), '<b>'),
          doc(blockquote(p('b<a>y')), p('after'), blockquote(p('<b>e'), p('f'))));
    });
    test('accepts lopsided regions', () {
      replace(doc(blockquote(p('b<a>c'), p('d<b>e'), p('f'))), doc(blockquote(p('x<a>y')), p('z<b>')),
          doc(blockquote(p('b<a>y')), p('z<b>e'), blockquote(p('f'))));
    });
    test('can close nested parent nodes', () {
      replace(
        doc(blockquote(blockquote(p('one'), p('tw<a>o'), p('t<b>hree<3>'), p('four<4>')))),
        doc(ol(li(p('hello<a>world')), li(p('bye'))), p('ne<b>xt')),
        doc(blockquote(blockquote(p('one'), p('tw<a>world'), ol(li(p('bye'))), p('ne<b>hree<3>'), p('four<4>')))),
      );
    });
    test('will close open nodes to the right', () {
      replace(doc(p('x'), '<a>'), doc('<a>', ul(li(p('a')), li('<b>', p('b')))), doc(p('x'), ul(li(p('a')), li(p())), '<a>'));
    });
    test('can delete the whole document', () => replace(doc('<a>', h1('hi'), p('you'), '<b>'), null, doc(p())));
    test('preserves an empty parent to the left', () {
      replace(doc(blockquote('<a>', p('hi')), p('b<b>x')), doc(p('<a>hi<b>')), doc(blockquote(p('hix'))));
    });
    test('drops an empty parent to the right', () {
      replace(doc(p('x<a>hi'), blockquote(p('yy'), '<b>'), p('c')), doc(p('<a>hi<b>')), doc(p('xhi'), p('c')));
    });
    test('drops an empty node at the start of the slice', () {
      replace(doc(p('<a>x')), doc(blockquote(p('hi'), '<a>'), p('b<b>')), doc(p(), p('bx')));
    });
    test('drops an empty node at the end of the slice', () {
      replace(doc(p('<a>x')), doc(p('b<a>'), blockquote('<b>', p('hi'))), doc(p(), blockquote(p()), p('x')));
    });
    test('does nothing when given an unfittable slice', () {
      replace(p('<a>x'), Slice(Fragment.from([blockquote(), hr()]), 0, 0), p('x'));
    });
    test("doesn't drop content when things only fit at the top level", () {
      replace(doc(p('foo'), '<a>', p('bar<b>')), ol(li(p('<a>a')), li(p('b<b>'))), doc(p('foo'), p('a'), ol(li(p('b')))));
    });
    test("preserves openEnd when top isn't placed", () {
      replace(doc(ul(li(p('ab<a>cd')), li(p('ef<b>gh')))), doc(ul(li(p('ABCD')), li(p('EFGH')))).slice(5, 13, true),
          doc(ul(li(p('abCD')), li(p('EFgh')))));
    });
    test('will auto-close a list item when it fits in a list', () {
      replace(doc(ul(li(p('foo')), '<a>', li(p('bar')))), ul(li(p('a<a>bc')), li(p('de<b>f'))),
          doc(ul(li(p('foo')), li(p('bc')), li(p('de')), li(p('bar')))));
    });
    test('finds the proper openEnd value when unwrapping a deep slice', () {
      replace(doc('<a>', p(), '<b>'), doc(blockquote(blockquote(blockquote(p('hi'))))).slice(3, 6, true), doc(p('hi')));
    });

    final markedSchema = Schema(SchemaSpec(
      nodes: TransformTesting.update(allNodes, 'doc', allNodes['doc']!.copyWith(marks: '_')),
      marks: TestSchema.basicMarks,
    ));

    test('preserves marks on block nodes', () {
      final transform = Transform(markedSchema.node('doc', null, [
        markedSchema.node('paragraph', null, [markedSchema.text('hey')], [markedSchema.mark('em')]),
        markedSchema.node('paragraph', null, [markedSchema.text('ok')], [markedSchema.mark('strong')]),
      ]));
      transform.replace(2, 7, transform.doc.slice(2, 7));
      expect(transform.doc, equalsNode(transform.before));
    });

    test('preserves marks on open slice block nodes', () {
      final transform = Transform(markedSchema.node('doc', null, [
        markedSchema.node('paragraph', null, [markedSchema.text('a')]),
      ]));
      transform.replace(
        3,
        3,
        markedSchema.node('doc', null, [
          markedSchema.node('paragraph', null, [markedSchema.text('b')], [markedSchema.mark('em')]),
        ]).slice(1, 3),
      );
      expect(transform.doc.childCount, 2);
      expect(transform.doc.lastChild!.marks.length, 1);
    });

    final headingBodySchema = Schema(SchemaSpec(
      nodes: TransformTesting.append(allNodes, {
        'doc': allNodes['doc']!.copyWith(content: 'heading body'),
        'body': const NodeSpec(content: 'block+'),
      }),
    ));
    final headingBodyDoc = NodeBuilder(headingBodySchema.nodes['doc']!);
    final headingBodyParagraph = NodeBuilder(headingBodySchema.nodes['paragraph']!);
    final body = NodeBuilder(headingBodySchema.nodes['body']!);
    final heading = NodeBuilder(headingBodySchema.nodes['heading']!, {'level': 1});

    test('can unwrap a paragraph when replacing into a strict schema', () {
      final transform = Transform(headingBodyDoc(heading('Head'), body(headingBodyParagraph('Content'))));
      transform.replace(0, transform.doc.content.size, transform.doc.slice(7, 16));
      expect(transform.doc, equalsNode(headingBodyDoc(heading('Content'), body(headingBodyParagraph()))));
    });

    test('can unwrap a body after a placed node', () {
      final transform = Transform(headingBodyDoc(heading('Head'), body(headingBodyParagraph('Content'))));
      transform.replace(7, 7, transform.doc.slice(0, transform.doc.content.size));
      expect(
        transform.doc,
        equalsNode(headingBodyDoc(heading('Head'), body(heading('Head'), headingBodyParagraph('Content'), headingBodyParagraph('Content')))),
      );
    });

    test("can wrap a paragraph in a body, even when it's not the first node", () {
      final transform = Transform(headingBodyDoc(heading('Head'), body(headingBodyParagraph('One'), headingBodyParagraph('Two'))));
      transform.replace(0, transform.doc.content.size, transform.doc.slice(8, 16));
      expect(transform.doc, equalsNode(headingBodyDoc(heading('One'), body(headingBodyParagraph('Two')))));
    });

    test('can split a fragment and place its children in different parents', () {
      final transform = Transform(headingBodyDoc(heading('Head'), body(heading('One'), headingBodyParagraph('Two'))));
      transform.replace(0, transform.doc.content.size, transform.doc.slice(7, 17));
      expect(transform.doc, equalsNode(headingBodyDoc(heading('One'), body(headingBodyParagraph('Two')))));
    });

    test('will insert filler nodes before a node when necessary', () {
      final transform = Transform(headingBodyDoc(heading('Head'), body(headingBodyParagraph('One'))));
      transform.replace(0, transform.doc.content.size, transform.doc.slice(6, transform.doc.content.size));
      expect(transform.doc, equalsNode(headingBodyDoc(heading(), body(headingBodyParagraph('One')))));
    });

    Schema titleSchema() {
      return Schema(SchemaSpec(
        nodes: TransformTesting.append(allNodes, {
          'title': const NodeSpec(content: 'text*'),
          'doc': const NodeSpec(content: 'title? block*'),
        }),
      ));
    }

    test("doesn't fail when moving text would solve an unsatisfied content constraint", () {
      final custom = titleSchema();
      final transform = Transform(custom.node('doc', null, custom.node('title', null, custom.text('hi'))));
      transform.replace(
        1,
        1,
        custom.node('bullet_list', null, [
          custom.node('list_item', null, custom.node('paragraph', null, custom.text('one'))),
          custom.node('list_item', null, custom.node('paragraph', null, custom.text('two'))),
        ]).slice(2, 12),
      );
      expect(transform.steps.length, greaterThan(0));
    });

    test("doesn't fail when pasting a half-open slice with a title and a code block into an empty title", () {
      final custom = titleSchema();
      final transform = Transform(custom.node('doc', null, [custom.node('title', null, <Node>[])]));
      transform.replace(
        1,
        1,
        custom.node('doc', null, [
          custom.node('title', null, custom.text('title')),
          custom.node('code_block', null, custom.text('two')),
        ]).slice(1),
      );
      expect(transform.steps.length, greaterThan(0));
    });

    test("doesn't fail when pasting a half-open slice with a heading and a code block into an empty title", () {
      final custom = titleSchema();
      final transform = Transform(custom.node('doc', null, [custom.node('title')]));
      transform.replace(
        1,
        1,
        custom.node('doc', null, [
          custom.node('heading', {'level': 1}, [custom.text('heading')]),
          custom.node('code_block', null, [custom.text('code')]),
        ]).slice(1),
      );
      expect(transform.steps.length, greaterThan(0));
    });

    test('can handle replacing in nodes with fixed content', () {
      final custom = Schema(const SchemaSpec(nodes: {
        'doc': NodeSpec(content: 'block+'),
        'a': NodeSpec(content: 'inline*'),
        'b': NodeSpec(content: 'inline*'),
        'block': NodeSpec(content: 'a b'),
        'text': NodeSpec(group: 'inline'),
      }));
      final document = custom.node('doc', null, [
        custom.node('block', null, [
          custom.node('a', null, [custom.text('aa')]),
          custom.node('b', null, [custom.text('bb')]),
        ]),
      ]);
      const from = 3;
      final to = document.content.size;
      expect(Transform(document).replace(from, to, document.slice(from, to)).doc, equalsNode(document));
    });

    test('keeps isolating nodes together', () {
      final custom = Schema(SchemaSpec(
        nodes: TransformTesting.append(allNodes, {
          'iso': const NodeSpec(group: 'block', content: 'block+', isolating: true),
        }),
      ));
      final document = custom.node('doc', null, [
        custom.node('paragraph', null, [custom.text('one')]),
      ]);
      final isolated = Fragment.from(custom.node('iso', null, [custom.node('paragraph', null, custom.text('two'))]));
      expect(
        Transform(document).replace(2, 3, Slice(isolated, 2, 0)).doc,
        equalsNode(custom.node('doc', null, [
          custom.node('paragraph', null, [custom.text('o')]),
          custom.node('iso', null, [custom.node('paragraph', null, custom.text('two'))]),
          custom.node('paragraph', null, [custom.text('e')]),
        ])),
      );
      expect(
        Transform(document).replace(2, 3, Slice(isolated, 2, 2)).doc,
        equalsNode(custom.node('doc', null, [
          custom.node('paragraph', null, [custom.text('otwoe')]),
        ])),
      );
    });
  });

  group('replaceRange', () {
    void replace(Node document, Object source, Node expected) {
      final slice = source is Slice ? source : (source as Node).slice(tag(source, 'a'), tag(source, 'b'), true);
      TransformTesting.check(Transform(document).replaceRange(tag(document, 'a'), endTag(document), slice), expected);
    }

    test('replaces inline content', () => replace(doc(p('foo<a>b<b>ar')), p('<a>xx<b>'), doc(p('foo<a>xx<b>ar'))));
    test('replaces an empty paragraph with a heading', () => replace(doc(p('<a>')), doc(h1('<a>text<b>')), doc(h1('text'))));
    test('replaces a fully selected paragraph with a heading', () => replace(doc(p('<a>abc<b>')), doc(h1('<a>text<b>')), doc(h1('text'))));
    test('recreates a list when overwriting a paragraph', () {
      replace(doc(p('<a>')), doc(ul(li(p('<a>foobar<b>')))), doc(ul(li(p('foobar')))));
    });
    test("drops context when it doesn't fit", () {
      replace(doc(ul(li(p('<a>')), li(p('b')))), doc(h1('<a>h<b>')), doc(ul(li(p('h<a>')), li(p('b')))));
    });
    test('can replace a node when endpoints are in different children', () {
      replace(doc(p('a'), ul(li(p('<a>b')), li(p('c'), blockquote(p('d<b>')))), p('e')), doc(h1('<a>x<b>')), doc(p('a'), h1('x'), p('e')));
    });
    test('keeps defining context when inserting at the start of a textblock', () {
      replace(doc(p('<a>foo')), doc(ul(li(p('<a>one')), li(p('two<b>')))), doc(ul(li(p('one')), li(p('twofoo')))));
    });
    test("keeps defining context when it doesn't matches the parent markup", () {
      const spec = NodeSpec(
        content: 'block+',
        group: 'block',
        definingForContent: true,
        definingAsContext: false,
        attrs: {'color': AttributeSpec(defaultValue: 'black')},
      );
      final custom = Schema(SchemaSpec(nodes: TransformTesting.update(allNodes, 'blockquote', spec), marks: TestSchema.basicMarks));
      NodeBuilder quote(String color) => NodeBuilder(custom.nodes['blockquote']!, {'color': color});
      final b1 = quote('#100');
      final b2 = quote('#200');
      final b3 = quote('#300');
      final b4 = quote('#400');
      final b5 = quote('#500');
      final b6 = quote('#600');
      final customParagraph = NodeBuilder(custom.nodes['paragraph']!);
      final customDoc = NodeBuilder(custom.nodes['doc']!);
      Node source() => customDoc(b1(customParagraph('<a>b1')), b2(customParagraph('b2<b>')));

      replace(
        customDoc(b3(customParagraph('b3')), b4(customParagraph('<a>'))),
        source(),
        customDoc(b3(customParagraph('b3')), b1(customParagraph('b1')), b2(customParagraph('b2'))),
      );
      replace(
        customDoc(b5(customParagraph('b5'), b3(customParagraph('b3')), b4(customParagraph('<a>')))),
        source(),
        customDoc(b5(customParagraph('b5'), b3(customParagraph('b3')), b1(customParagraph('b1')), b2(customParagraph('b2')))),
      );
      replace(
        customDoc(b6(customParagraph('b6'), b5(customParagraph('b5'), b3(customParagraph('b3')), b4(customParagraph('<a>'))))),
        source(),
        customDoc(
          b6(customParagraph('b6'), b5(customParagraph('b5'), b3(customParagraph('b3')), b1(customParagraph('b1')), b2(customParagraph('b2')))),
        ),
      );
    });
    test('drops defining context when it matches the parent structure', () {
      replace(doc(blockquote(p('<a>'))), doc(blockquote(p('<a>one<b>'))), doc(blockquote(p('one'))));
    });
    test('drops defining context when it matches the parent structure in a nested context', () {
      replace(doc(ul(li(p('list1'), blockquote(p('<a>'))))), doc(blockquote(p('<a>one<b>'))), doc(ul(li(p('list1'), blockquote(p('one'))))));
    });
    test('drops defining context when it matches the parent structure in a deep nested context', () {
      replace(doc(ul(li(p('list1'), ul(li(p('list2'), blockquote(p('<a>'))))))), doc(blockquote(p('<a>one<b>'))),
          doc(ul(li(p('list1'), ul(li(p('list2'), blockquote(p('one'))))))));
    });
    test('closes open nodes at the start', () {
      replace(doc('<a>', p('abc'), '<b>'), doc(ul(li('<a>')), p('def'), '<b>'), doc(ul(li(p())), p('def')));
    });
  });

  group('replaceRangeWith', () {
    void replace(Node document, Node node, Node expected) {
      TransformTesting.check(Transform(document).replaceRangeWith(tag(document, 'a'), endTag(document), node), expected);
    }

    test('can insert an inline node', () => replace(doc(p('fo<a>o')), img(), doc(p('fo', img(), '<a>o'))));
    test('can replace content with an inline node', () => replace(doc(p('<a>fo<b>o')), img(), doc(p('<a>', img(), 'o'))));
    test('can replace a block node with an inline node', () => replace(doc('<a>', blockquote(p('a')), '<b>'), img(), doc(p(img))));
    test('can replace a block node with a block node', () => replace(doc('<a>', blockquote(p('a')), '<b>'), hr(), doc(hr())));
    test('can insert a block quote in the middle of text', () => replace(doc(p('foo<a>bar')), hr(), doc(p('foo'), hr(), p('bar'))));
    test('can replace empty parents with a block node', () => replace(doc(blockquote(p('<a>'))), hr(), doc(blockquote(hr()))));
    test('can move an inserted block forward out of parent nodes', () => replace(doc(h1('foo<a>')), hr(), doc(h1('foo'), hr())));
    test('can move an inserted block backward out of parent nodes', () {
      replace(doc(p('a'), blockquote(p('<a>b'))), hr(), doc(p('a'), blockquote(hr, p('b'))));
    });
  });

  group('deleteRange', () {
    void delete(Node document, Node expected) {
      TransformTesting.check(Transform(document).deleteRange(tag(document, 'a'), endTag(document)), expected);
    }

    test('deletes the given range', () => delete(doc(p('fo<a>o'), p('b<b>ar')), doc(p('fo<a><b>ar'))));
    test('deletes empty parent nodes', () => delete(doc(blockquote(ul(li('<a>', p('foo'), '<b>')), p('x'))), doc(blockquote('<a><b>', p('x')))));
    test("doesn't delete parent nodes that can be empty", () => delete(doc(p('<a>foo<b>')), doc(p('<a><b>'))));
    test('is okay with deleting empty ranges', () => delete(doc(p('<a><b>')), doc(p('<a><b>'))));
    test('will delete a whole covered node even if selection ends are in different nodes', () {
      delete(doc(ul(li(p('<a>foo')), li(p('bar<b>'))), p('hi')), doc(p('hi')));
    });
    test('leaves wrapping textblock when deleting all text in it', () => delete(doc(p('a'), p('<a>b<b>')), doc(p('a'), p())));
    test('expands to cover the whole parent node', () {
      delete(doc(p('a'), blockquote(blockquote(p('<a>foo')), p('bar<b>')), p('b')), doc(p('a'), p('b')));
    });
    test('expands to cover the whole document', () => delete(doc(h1('<a>foo'), p('bar'), blockquote(p('baz<b>'))), doc(p())));
    test("doesn't expand beyond same-depth textblocks", () => delete(doc(h1('<a>foo'), p('bar'), p('baz<b>')), doc(h1())));
    test('deletes the open token when deleting from start to past end of block', () {
      delete(doc(h1('<a>foo'), p('b<b>ar')), doc(p('ar')));
    });
    test("doesn't delete the open token when the range end is at end of its own block", () {
      delete(doc(p('one'), h1('<a>two'), blockquote(p('three<b>')), p('four')), doc(p('one'), h1(), p('four')));
    });
    test("doesn't break text-joining by inappropriate expansion", () {
      delete(doc(ol(li(p('<a>One'), ol(li(p('Tw<b>o')))))), doc(ol(li(p('o')))));
    });
    test('will delete entire blocks when deleting from the start of one textblock to another', () {
      delete(doc(blockquote(ol(li(p('a')), li(p('<a>b')), li(p('c')))), p('x'), p('<b>y')), doc(blockquote(ol(li(p('a')))), p('y')));
    });
  });

  group('addNodeMark', () {
    void add(Node document, Mark mark, Node expected) {
      TransformTesting.check(Transform(document).addNodeMark(tag(document, 'a'), mark), expected);
    }

    test('adds a mark', () => add(doc(p('<a>', img())), schema.mark('em'), doc(p('<a>', em(img())))));
    test("doesn't duplicate a mark", () => add(doc(p('<a>', em(img()))), schema.mark('em'), doc(p('<a>', em(img())))));
    test('replaces a mark', () {
      add(doc(p('<a>', a(img()))), schema.mark('link', {'href': 'x'}), doc(p('<a>', a({'href': 'x'}, img()))));
    });
  });

  group('removeNodeMark', () {
    void remove(Node document, Object mark, Node expected) {
      TransformTesting.check(Transform(document).removeNodeMark(tag(document, 'a'), mark), expected);
    }

    test('removes a mark', () => remove(doc(p('<a>', em(img()))), schema.mark('em'), doc(p('<a>', img()))));
    test("doesn't do anything when there is no mark", () => remove(doc(p('<a>', img())), schema.mark('em'), doc(p('<a>', img()))));
    test('can remove a mark from multiple marks', () {
      remove(doc(p('<a>', em(a(img())))), schema.mark('em'), doc(p('<a>', a(img()))));
    });
    test('can remove multiple instances of a mark type', () {
      final custom = Schema(const SchemaSpec(
        nodes: {
          'doc': NodeSpec(content: 'p+', marks: 'comment'),
          'p': NodeSpec(content: 'text*'),
          'text': NodeSpec(),
        },
        marks: {
          'comment': MarkSpec(excludes: '', attrs: {'id': AttributeSpec()}),
        },
      ));
      final document = custom.node('doc', null, [
        custom.node('p', null, [custom.text('abc')], [custom.mark('comment', {'id': 1}), custom.mark('comment', {'id': 2})]),
      ]);
      TransformTesting.check(
        Transform(document).removeNodeMark(0, custom.marks['comment']!),
        custom.node('doc', null, [
          custom.node('p', null, [custom.text('abc')]),
        ]),
      );
    });
  });

  group('setNodeAttribute', () {
    test('sets an attribute', () {
      final document = doc('<a>', h1('a'));
      TransformTesting.check(Transform(document).setNodeAttribute(tag(document, 'a'), 'level', 2), doc('<a>', h2('a')));
    });
  });

  group('setDocAttribute', () {
    final custom = Schema(const SchemaSpec(nodes: {
      'doc': NodeSpec(content: 'text*', attrs: {'meta': AttributeSpec(defaultValue: null)}),
      'text': NodeSpec(),
    }));
    final customDoc = NodeBuilder(custom.nodes['doc']!);

    test('sets an attribute', () {
      TransformTesting.check(Transform(customDoc()).setDocAttribute('meta', 'hello'), customDoc({'meta': 'hello'}));
    });
  });

  group('changedRange', () {
    String? range(Transform transform) {
      final changed = transform.changedRange();
      return changed == null ? null : '${changed.from}-${changed.to}';
    }

    test('returns null when there are no changes', () {
      final transform = Transform(doc(p('hello')));
      expect(range(transform), isNull);
      transform.addMark(1, 3, schema.mark('strong'));
      expect(range(transform), isNull);
    });
    test('returns a range when something changed', () {
      expect(range(Transform(doc(p('ab'))).insert(3, schema.text('c'))), '3-4');
    });
    test("can handle multiple steps that affect each other's position", () {
      final transform = Transform(doc(p('ab'))).insert(3, schema.text('c')).insert(2, schema.text('d')).insert(1, schema.text('e'));
      expect(range(transform), '1-6');
    });
    test('properly adjusts for deletions before an earlier step', () {
      expect(range(Transform(doc(p('abcde'))).insert(6, schema.text('f')).delete(1, 4)), '1-4');
    });
  });
}
