import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';

import '../support/schema.dart';

void main() {
  final customSchema = Schema(SchemaSpec(nodes: {
    'doc': const NodeSpec(content: 'paragraph+'),
    'paragraph': const NodeSpec(content: '(text|contact)*'),
    'text': NodeSpec(toDebugString: (node) => 'custom_text'),
    'contact': NodeSpec(
      inline: true,
      attrs: const {'name': AttributeSpec(), 'email': AttributeSpec()},
      leafText: (node) => '${node.attrs['name']} <${node.attrs['email']}>',
    ),
    'hard_break': NodeSpec(toDebugString: (node) => 'custom_hard_break'),
  }));

  group('toString', () {
    test('nests', () {
      expect(doc(ul(li(p('hey'), p()), li(p('foo')))).toString(),
          'doc(bullet_list(list_item(paragraph("hey"), paragraph), list_item(paragraph("foo"))))');
    });

    test('shows inline children', () {
      expect(doc(p('foo', img(), br(), 'bar')).toString(), 'doc(paragraph("foo", image, hard_break, "bar"))');
    });

    test('shows marks', () {
      expect(doc(p('foo', em('bar', strong('quux')), code('baz'))).toString(),
          'doc(paragraph("foo", em("bar"), em(strong("quux")), code("baz")))');
    });

    test('default text toString', () => expect(schema.text('hello').toString(), '"hello"'));
    test('default br toString', () => expect(br().toString(), 'hard_break'));
    test('toDebugString from spec', () => expect(customSchema.text('hello').toString(), 'custom_text'));
    test('respected by Fragment', () {
      expect(
        Fragment.fromArray([
          customSchema.text('hello'),
          customSchema.nodes['hard_break']!.createChecked(),
          customSchema.text('world'),
        ]).toString(),
        '<custom_text, custom_hard_break, custom_text>',
      );
    });
  });

  group('cut', () {
    void cut(Node document, Node expected) {
      expect(document.cut(document.tag['a'] ?? 0, document.tag['b']), equalsNode(expected));
    }

    test('extracts a full block', () => cut(doc(p('foo'), '<a>', p('bar'), '<b>', p('baz')), doc(p('bar'))));
    test('cuts text', () => cut(doc(p('0'), p('foo<a>bar<b>baz'), p('2')), doc(p('bar'))));
    test('cuts deeply', () {
      cut(doc(blockquote(ul(li(p('a'), p('b<a>c')), li(p('d')), '<b>', li(p('e'))), p('3'))),
          doc(blockquote(ul(li(p('c')), li(p('d'))))));
    });
    test('works from the left', () => cut(doc(blockquote(p('foo<b>bar'))), doc(blockquote(p('foo')))));
    test('works to the right', () => cut(doc(blockquote(p('foo<a>bar'))), doc(blockquote(p('bar')))));
    test('preserves marks', () {
      cut(doc(p('foo', em('ba<a>r', img(), strong('baz'), br()), 'qu<b>ux', code('xyz'))),
          doc(p(em('r', img(), strong('baz'), br()), 'qu')));
    });
  });

  group('between', () {
    void between(Node document, List<String> nodes) {
      var index = 0;
      document.nodesBetween(document.tag['a']!, document.tag['b']!, (node, position, parent, childIndex) {
        if (index == nodes.length) fail('More nodes iterated than listed (${node.type.name})');
        final compare = node.isText ? node.text! : node.type.name;
        expect(compare, nodes[index++]);
        if (!node.isText) expect(identical(document.nodeAt(position), node), isTrue);
        return null;
      });
    }

    test('iterates over text', () => between(doc(p('foo<a>bar<b>baz')), ['paragraph', 'foobarbaz']));
    test('descends multiple levels', () {
      between(doc(blockquote(ul(li(p('f<a>oo')), p('b'), '<b>'), p('c'))),
          ['blockquote', 'bullet_list', 'list_item', 'paragraph', 'foo', 'paragraph', 'b']);
    });
    test('iterates over inline nodes', () {
      between(doc(p(em('x'), 'f<a>oo', em('bar', img(), strong('baz'), br()), 'quux', code('xy<b>z'))),
          ['paragraph', 'foo', 'bar', 'image', 'baz', 'hard_break', 'quux', 'xyz']);
    });
  });

  group('textBetween', () {
    test('works when passing a custom function as leafText', () {
      final document = doc(p('foo', img(), br()));
      expect(
        document.textBetween(0, document.content.size, '', (Node node) {
          if (node.type.name == 'image') return '<image>';
          if (node.type.name == 'hard_break') return '<break>';
          return '';
        }),
        'foo<image><break>',
      );
    });

    Node contactDocument() {
      return customSchema.nodes['doc']!.createChecked({}, [
        customSchema.nodes['paragraph']!.createChecked({}, [
          customSchema.text('Hello '),
          customSchema.nodes['contact']!.createChecked({'name': 'Alice', 'email': 'alice@example.com'}),
        ]),
      ]);
    }

    test('works with leafText', () {
      final document = contactDocument();
      expect(document.textBetween(0, document.content.size), 'Hello Alice <alice@example.com>');
    });

    test('should ignore leafText when passing a custom leafText', () {
      final document = contactDocument();
      expect(document.textBetween(0, document.content.size, '', '<anonymous>'), 'Hello <anonymous>');
    });

    test('adds block separator around empty paragraphs', () {
      expect(doc(p('one'), p(), p('two')).textBetween(0, 12, '\n'), 'one\n\ntwo');
    });

    test('adds block separator around leaf nodes', () {
      expect(doc(p('one'), hr(), hr(), p('two')).textBetween(0, 12, '\n', '---'), 'one\n---\n---\ntwo');
    });

    test("doesn't add block separator around non-rendered leaf nodes", () {
      expect(doc(p('one'), hr(), hr(), p('two')).textBetween(0, 12, '\n'), 'one\ntwo');
    });
  });

  group('textContent', () {
    test('works on a whole doc', () => expect(doc(p('foo')).textContent, 'foo'));
    test('works on a text node', () => expect(schema.text('foo').textContent, 'foo'));
    test('works on a nested element', () => expect(doc(ul(li(p('hi')), li(p(em('a'), 'b')))).textContent, 'hiab'));
    test('leafText customizes textContent', () {
      final contact = customSchema.nodes['contact']!.createChecked({'name': 'Bob', 'email': 'bob@example.com'});
      final paragraphNode = customSchema.nodes['paragraph']!.createChecked({}, [customSchema.text('Hello '), contact]);
      expect(contact.textContent, 'Bob <bob@example.com>');
      expect(paragraphNode.textContent, 'Hello Bob <bob@example.com>');
    });
  });

  group('check', () {
    Matcher throwsMessage(String pattern) {
      return throwsA(predicate((Object? error) => RegExp(pattern).hasMatch(error.toString())));
    }

    test('notices invalid content', () {
      expect(() => doc(li('x')).check(), throwsMessage('Invalid content for node doc'));
    });

    test('notices marks in wrong places', () {
      expect(
        () => doc(schema.nodes['paragraph']!.create(null, <Node>[], [schema.marks['em']!.create()])).check(),
        throwsMessage('Invalid content for node doc'),
      );
    });

    test('notices incorrect sets of marks', () {
      expect(
        () => schema.text('a', [schema.marks['em']!.create(), schema.marks['em']!.create()]).check(),
        throwsMessage('Invalid collection of marks'),
      );
    });

    test('notices wrong attribute types', () {
      expect(
        () => schema.nodes['image']!.create({'src': true}).check(),
        throwsMessage('Expected value of type string for attribute src on type image, got boolean'),
      );
    });
  });

  group('from', () {
    void from(Object? argument, Node expected) {
      expect(expected.copy(Fragment.from(argument)), equalsNode(expected));
    }

    test('wraps a single node', () => from(schema.node('paragraph'), doc(p())));
    test('wraps an array', () => from([schema.node('hard_break'), schema.text('foo')], p(br, 'foo')));
    test('preserves a fragment', () => from(doc(p('foo')).content, doc(p('foo'))));
    test('accepts null', () => from(null, p()));
    test('joins adjacent text', () => from([schema.text('a'), schema.text('b')], p('ab')));
  });

  group('toJson', () {
    void roundTrip(Node document) {
      expect(schema.nodeFromJson(document.toJson()), equalsNode(document));
    }

    test('can serialize a simple node', () => roundTrip(doc(p('foo'))));
    test('can serialize marks', () => roundTrip(doc(p('foo', em('bar', strong('baz')), ' ', a('x')))));
    test('can serialize inline leaf nodes', () => roundTrip(doc(p('foo', em(img(), 'bar')))));
    test('can serialize block leaf nodes', () => roundTrip(doc(p('a'), hr(), p('b'), p())));
    test('can serialize nested nodes', () {
      roundTrip(doc(blockquote(ul(li(p('a'), p('b')), li(p(img()))), p('c')), p('d')));
    });

    test('writes ProseMirror JSON shape', () {
      final document = doc(h2('Hi ', a({'href': 'x'}, 'there')), p(), p(img()));
      expect(document.toJson(), {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 2},
            'content': [
              {'type': 'text', 'text': 'Hi '},
              {
                'type': 'text',
                'marks': [
                  {
                    'type': 'link',
                    'attrs': {'href': 'x', 'title': null},
                  },
                ],
                'text': 'there',
              },
            ],
          },
          {'type': 'paragraph'},
          {
            'type': 'paragraph',
            'content': [
              {
                'type': 'image',
                'attrs': {'src': 'img.png', 'alt': null, 'title': null},
              },
            ],
          },
        ],
      });
    });

    test('counts text length in UTF-16 code units', () {
      final document = doc(p('a😀b'));
      expect(document.content.size, 6);
      expect(document.resolve(3).textOffset, 2);
    });
  });
}
