import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/transform/transform.dart';

import '../support/builder.dart';
import '../support/transform.dart';

void main() {
  const nodes = <String, NodeSpec>{
    'doc': NodeSpec(content: 'head? block* sect* closing?'),
    'para': NodeSpec(content: 'text*', group: 'block'),
    'head': NodeSpec(content: 'text*', marks: ''),
    'figure': NodeSpec(content: 'caption figureimage', group: 'block'),
    'quote': NodeSpec(content: 'block+', group: 'block'),
    'figureimage': NodeSpec(),
    'caption': NodeSpec(content: 'text*', marks: ''),
    'sect': NodeSpec(content: 'head block* sect*'),
    'closing': NodeSpec(content: 'text*'),
    'text': NodeSpec(group: 'inline'),
    'fixed': NodeSpec(content: 'head para closing', group: 'block'),
  };
  final schema = Schema(const SchemaSpec(nodes: nodes, marks: {'em': MarkSpec()}));

  Node n(String name, [List<Node> content = const []]) => schema.nodes[name]!.create(null, content);
  Node t(String text) => schema.text(text);

  final document = n('doc', [
    n('head', [t('Head')]),
    n('para', [t('Intro')]),
    n('sect', [
      n('head', [t('Section head')]),
      n('sect', [
        n('head', [t('Subsection head')]),
        n('para', [t('Subtext')]),
        n('figure', [
          n('caption', [t('Figure caption')]),
          n('figureimage'),
        ]),
        n('quote', [
          n('para', [t('!')]),
        ]),
      ]),
    ]),
    n('sect', [
      n('head', [t('S2')]),
      n('para', [t('Yes')]),
    ]),
    n('closing', [t('fin')]),
  ]);

  NodeRange? range(int position, [int? end]) {
    return document.resolve(position).blockRange(end == null ? null : document.resolve(end));
  }

  group('canSplit', () {
    bool split(int position, [int depth = 1, String? after]) {
      return Structure.canSplit(document, position, depth, after == null ? null : [NodeTypeWithAttrs(schema.nodes[after]!)]);
    }

    test("can't at start", () => expect(split(0), isFalse));
    test("can't in head", () => expect(split(3), isFalse));
    test('can by making head a para', () => expect(split(3, 1, 'para'), isTrue));
    test("can't on top level", () => expect(split(6), isFalse));
    test('can in regular para', () => expect(split(8), isTrue));
    test("can't at start of section", () => expect(split(14), isFalse));
    test("can't in section head", () => expect(split(17), isFalse));
    test('can if also splitting the section', () => expect(split(17, 2), isTrue));
    test('can if making the remaining head a para', () => expect(split(18, 1, 'para'), isTrue));
    test("can't after the section head", () => expect(split(46), isFalse));
    test('can in the first section para', () => expect(split(48), isTrue));
    test("can't in the figure caption", () => expect(split(60), isFalse));
    test("can't if it also splits the figure", () => expect(split(62, 2), isFalse));
    test("can't after the figure caption", () => expect(split(72), isFalse));
    test('can in the first para in a quote', () => expect(split(76), isTrue));
    test('can if it also splits the quote', () => expect(split(77, 2), isTrue));
    test("can't at the end of the document", () => expect(split(97), isFalse));

    test("doesn't return true when the split-off content doesn't fit in the given node type", () {
      final extended = TransformTesting.update(
        TransformTesting.append(nodes, {
          'title': const NodeSpec(content: 'text*'),
          'chapter': const NodeSpec(content: 'title scene+'),
          'scene': const NodeSpec(content: 'para+'),
        }),
        'doc',
        const NodeSpec(content: 'chapter+'),
      );
      final custom = Schema(SchemaSpec(nodes: extended));
      final customDocument = custom.node('doc', null, [
        custom.node('chapter', null, [
          custom.node('title', null, custom.text('title')),
          custom.node('scene', null, custom.node('para', null, custom.text('scene'))),
        ]),
      ]);
      expect(Structure.canSplit(customDocument, 4, 1, [NodeTypeWithAttrs(custom.nodes['scene']!)]), isFalse);
    });
  });

  group('liftTarget', () {
    bool lift(int position) {
      final found = range(position);
      if (found == null) return false;
      final target = Structure.liftTarget(found);
      return target != null && target != 0;
    }

    test("can't at the start of the doc", () => expect(lift(0), isFalse));
    test("can't in the heading", () => expect(lift(3), isFalse));
    test("can't in a subsection para", () => expect(lift(52), isFalse));
    test("can't in a figure caption", () => expect(lift(70), isFalse));
    test('can from a quote', () => expect(lift(76), isTrue));
    test("can't in a section head", () => expect(lift(86), isFalse));

    test('notices unliftable content after or before', () {
      final custom = Schema(const SchemaSpec(nodes: {
        'doc': NodeSpec(content: 'section+'),
        'section': NodeSpec(content: 'heading? p+'),
        'heading': NodeSpec(content: 'p+'),
        'p': NodeSpec(content: 'text*'),
        'text': NodeSpec(inline: true),
      }));
      final paragraphNode = custom.node('p', null, [custom.text('A')]);
      final customDocument = custom.node('doc', null, [
        custom.node('section', null, [
          custom.node('heading', null, [paragraphNode, paragraphNode, paragraphNode]),
          paragraphNode,
        ]),
      ]);
      expect(Structure.liftTarget(customDocument.resolve(3).blockRange()!), isNull);
      expect(Structure.liftTarget(customDocument.resolve(6).blockRange()!), isNull);
      expect(Structure.liftTarget(customDocument.resolve(3).blockRange(customDocument.resolve(6))!), isNull);
      expect(Structure.liftTarget(customDocument.resolve(9).blockRange()!), 1);
    });
  });

  group('findWrapping', () {
    bool wrap(int position, int end, String type) {
      final found = range(position, end);
      return found != null && Structure.findWrapping(found, schema.nodes[type]!) != null;
    }

    test('can wrap the whole doc in a section', () => expect(wrap(0, 92, 'sect'), isTrue));
    test("can't wrap a head before a para in a section", () => expect(wrap(4, 4, 'sect'), isFalse));
    test('can wrap a top paragraph in a quote', () => expect(wrap(8, 8, 'quote'), isTrue));
    test("can't wrap a section head in a quote", () => expect(wrap(18, 18, 'quote'), isFalse));
    test('can wrap a figure in a quote', () => expect(wrap(55, 74, 'quote'), isTrue));
    test("can't wrap a head in a figure", () => expect(wrap(90, 90, 'figure'), isFalse));
  });

  group('Transform.replace', () {
    void replace(Node source, int from, int to, Node? content, int openStart, int openEnd, Node result) {
      final slice = content != null ? Slice(content.content, openStart, openEnd) : Slice.empty;
      final transform = Transform(source).replace(from, to, slice);
      expect(transform.doc, equalsNode(result));
    }

    test('automatically adds a heading to a section', () {
      replace(
        n('doc', [
          n('sect', [
            n('head', [t('foo')]),
            n('para', [t('bar')]),
          ]),
        ]),
        6,
        6,
        n('doc', [n('sect'), n('sect')]),
        1,
        1,
        n('doc', [
          n('sect', [
            n('head', [t('foo')]),
          ]),
          n('sect', [
            n('head'),
            n('para', [t('bar')]),
          ]),
        ]),
      );
    });

    test('suppresses impossible inputs', () {
      replace(
        n('doc', [
          n('para', [t('a')]),
          n('para', [t('b')]),
        ]),
        3,
        3,
        n('doc', [
          n('closing', [t('.')]),
        ]),
        0,
        0,
        n('doc', [
          n('para', [t('a')]),
          n('para', [t('b')]),
        ]),
      );
    });

    test('adds necessary nodes to the left', () {
      replace(
        n('doc', [
          n('sect', [
            n('head', [t('foo')]),
            n('para', [t('bar')]),
          ]),
        ]),
        1,
        3,
        n('doc', [
          n('sect'),
          n('sect', [
            n('head', [t('hi')]),
          ]),
        ]),
        1,
        2,
        n('doc', [
          n('sect', [n('head')]),
          n('sect', [
            n('head', [t('hioo')]),
            n('para', [t('bar')]),
          ]),
        ]),
      );
    });

    test('adds a caption to a figure', () {
      replace(
        n('doc'),
        0,
        0,
        n('doc', [
          n('figure', [n('figureimage')]),
        ]),
        1,
        0,
        n('doc', [
          n('figure', [n('caption'), n('figureimage')]),
        ]),
      );
    });

    test('adds an image to a figure', () {
      replace(
        n('doc'),
        0,
        0,
        n('doc', [
          n('figure', [n('caption')]),
        ]),
        0,
        1,
        n('doc', [
          n('figure', [n('caption'), n('figureimage')]),
        ]),
      );
    });

    test('can join figures', () {
      replace(
        n('doc', [
          n('figure', [n('caption'), n('figureimage')]),
          n('figure', [n('caption'), n('figureimage')]),
        ]),
        3,
        8,
        null,
        0,
        0,
        n('doc', [
          n('figure', [n('caption'), n('figureimage')]),
        ]),
      );
    });

    test('adds necessary nodes to a parent node', () {
      replace(
        n('doc', [
          n('sect', [
            n('head'),
            n('figure', [n('caption'), n('figureimage')]),
          ]),
        ]),
        7,
        9,
        n('doc', [
          n('para', [t('hi')]),
        ]),
        0,
        0,
        n('doc', [
          n('sect', [
            n('head'),
            n('figure', [n('caption'), n('figureimage')]),
            n('para', [t('hi')]),
          ]),
        ]),
      );
    });
  });
}
