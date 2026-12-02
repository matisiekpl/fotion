import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';
import 'package:fotion/src/transform/transform.dart';

import '../support/schema.dart';
import '../support/state.dart';

void main() {
  group('Selection', () {
    test('should follow changes', () {
      final state = TestState(document: doc(p('hi')), schema: schema);
      state.apply(state.transaction.insertText('xy', 1));
      expect(state.selection.head, 3);
      expect(state.selection.anchor, 3);
      state.apply(state.transaction.insertText('zq', 1));
      expect(state.selection.head, 5);
      expect(state.selection.anchor, 5);
      state.apply(state.transaction.insertText('uv', 7));
      expect(state.selection.head, 5);
      expect(state.selection.anchor, 5);
    });

    test('should move after inserted content', () {
      final state = TestState(document: doc(p('hi')), schema: schema);
      state.textSelection(2, 3);
      state.apply(state.transaction.insertText('o'));
      expect(state.selection.head, 3);
      expect(state.selection.anchor, 3);
    });

    test('moves after an inserted leaf node', () {
      final state = TestState(document: doc(p('foobar')), schema: schema);
      state.textSelection(4);
      state.apply(state.transaction.replaceSelectionWith(schema.node('horizontal_rule')));
      expect(state.doc, equalsNode(doc(p('foo'), hr(), p('bar'))));
      expect(state.selection.head, 7);
      state.textSelection(10);
      state.apply(state.transaction.replaceSelectionWith(schema.node('horizontal_rule')));
      expect(state.doc, equalsNode(doc(p('foo'), hr(), p('bar'), hr())));
      expect(state.selection.from, 11);
    });

    test('allows typing over a leaf node', () {
      final state = TestState(document: doc(p('a'), '<a>', hr(), p('b')), schema: schema);
      state.nodeSelection(3);
      state.apply(state.transaction.replaceSelectionWith(schema.text('x')));
      expect(state.doc, equalsNode(doc(p('a'), p('x'), p('b'))));
      expect(state.selection.head, 5);
      expect(state.selection.anchor, 5);
    });

    test('allows deleting a selected block', () {
      final state = TestState(document: doc(p('foo'), ul(li(p('bar')), li(p('baz')), li(p('quux')))), schema: schema);
      state.nodeSelection(0);
      state.deleteSelection();
      expect(state.doc, equalsNode(doc(ul(li(p('bar')), li(p('baz')), li(p('quux'))))));
      expect(state.selection.head, 3);
      state.nodeSelection(2);
      state.deleteSelection();
      expect(state.doc, equalsNode(doc(ul(li(p('baz')), li(p('quux'))))));
      expect(state.selection.head, 3);
      state.nodeSelection(9);
      state.deleteSelection();
      expect(state.doc, equalsNode(doc(ul(li(p('baz'))))));
      expect(state.selection.head, 6);
      state.nodeSelection(0);
      state.deleteSelection();
      expect(state.doc, equalsNode(doc(p())));
    });

    test('preserves the marks of a deleted selection', () {
      final state = TestState(document: doc(p('foo', em('<a>bar<b>'), 'baz')));
      state.deleteSelection();
      expect(state.state.storedMarks!.length, 1);
    });

    test("doesn't preserve non-inclusive marks of a deleted selection", () {
      final state = TestState(document: doc(p('foo', a(em('<a>bar<b>')), 'baz')));
      state.deleteSelection();
      expect(state.state.storedMarks!.length, 1);
    });

    test("doesn't preserve marks when deleting a selection at the end of a block", () {
      final state = TestState(document: doc(p('foo', em('bar<a>')), p('b<b>az')));
      state.deleteSelection();
      expect(state.state.storedMarks, isNull);
    });

    test('drops non-inclusive marks at the end of a deleted span when appropriate', () {
      final state = TestState(document: doc(p('foo', a('ba', em('<a>r<b>')), 'baz')));
      state.deleteSelection();
      expect(state.state.storedMarks!.map((mark) => mark.type.name).join(','), 'em');
    });

    test('keeps non-inclusive marks when still inside them', () {
      final state = TestState(document: doc(p('foo', a('b', em('<a>a<b>'), 'r'), 'baz')));
      state.deleteSelection();
      expect(state.state.storedMarks!.length, 2);
    });

    test('preserves marks when typing over marked text', () {
      final state = TestState(document: doc(p('foo ', em('<a>bar<b>'), ' baz')));
      state.apply(state.transaction.insertText('quux'));
      expect(state.doc, equalsNode(doc(p('foo ', em('quux'), ' baz'))));
      state.apply(state.transaction.insertText('bar', 5, 9));
      expect(state.doc, equalsNode(doc(p('foo ', em('bar'), ' baz'))));
    });

    test('allows deleting a leaf', () {
      final state = TestState(document: doc(p('a'), hr(), hr(), p('b')), schema: schema);
      state.nodeSelection(3);
      state.deleteSelection();
      expect(state.doc, equalsNode(doc(p('a'), hr(), p('b'))));
      expect(state.selection.from, 3);
      state.deleteSelection();
      expect(state.doc, equalsNode(doc(p('a'), p('b'))));
      expect(state.selection.head, 4);
    });

    test('properly handles deleting the selection', () {
      final state = TestState(document: doc(p('foo', img(), 'bar'), blockquote(p('hi')), p('ay')), schema: schema);
      state.nodeSelection(4);
      state.apply(state.transaction.deleteSelection());
      expect(state.doc, equalsNode(doc(p('foobar'), blockquote(p('hi')), p('ay'))));
      expect(state.selection.head, 4);
      state.nodeSelection(9);
      state.apply(state.transaction.deleteSelection());
      expect(state.doc, equalsNode(doc(p('foobar'), p('ay'))));
      expect(state.selection.from, 9);
      state.nodeSelection(8);
      state.apply(state.transaction.deleteSelection());
      expect(state.doc, equalsNode(doc(p('foobar'))));
      expect(state.selection.from, 7);
    });

    test('can replace inline selections', () {
      final state = TestState(document: doc(p('foo', img(), 'bar', img(), 'baz')), schema: schema);
      state.nodeSelection(4);
      state.apply(state.transaction.replaceSelectionWith(schema.node('hard_break')));
      expect(state.doc, equalsNode(doc(p('foo', br(), 'bar', img(), 'baz'))));
      expect(state.selection.head, 5);
      expect(state.selection.empty, isTrue);
      state.nodeSelection(8);
      state.apply(state.transaction.insertText('abc'));
      expect(state.doc, equalsNode(doc(p('foo', br(), 'barabcbaz'))));
      expect(state.selection.head, 11);
      expect(state.selection.empty, isTrue);
      state.nodeSelection(0);
      state.apply(state.transaction.insertText('xyz'));
      expect(state.doc, equalsNode(doc(p('xyz'))));
    });

    test('can replace a block selection', () {
      final state = TestState(document: doc(p('abc'), hr(), hr(), blockquote(p('ow'))), schema: schema);
      state.nodeSelection(5);
      state.apply(state.transaction.replaceSelectionWith(schema.node('code_block')));
      expect(state.doc, equalsNode(doc(p('abc'), pre(), hr(), blockquote(p('ow')))));
      expect(state.selection.from, 7);
      state.nodeSelection(8);
      state.apply(state.transaction.replaceSelectionWith(schema.node('paragraph')));
      expect(state.doc, equalsNode(doc(p('abc'), pre(), hr(), p())));
      expect(state.selection.from, 9);
    });

    test('puts the cursor after the inserted text when inserting a list item', () {
      final state = TestState(document: doc(p('<a>abc')));
      final source = doc(ul(li(p('<a>def<b>'))));
      state.apply(state.transaction.replaceSelection(source.slice(source.tag['a']!, source.tag['b'], true)));
      expect(state.selection.from, 6);
    });
  });

  group('TextSelection.between', () {
    test('uses arguments when possible', () {
      final document = doc(p('f<a>o<b>o'));
      final selection = TextSelection.between(document.resolve(document.tag['b']!), document.resolve(document.tag['a']!));
      expect(selection.anchor, document.tag['b']);
      expect(selection.head, document.tag['a']);
    });

    test('will adjust when necessary', () {
      final document = doc('<a>', p('foo'));
      final selection = TextSelection.between(document.resolve(document.tag['a']!), document.resolve(document.tag['a']!));
      expect(selection.anchor, 1);
    });

    test('uses bias when adjusting', () {
      final document = doc(p('foo'), '<a>', p('bar'));
      final position = document.resolve(document.tag['a']!);
      expect(TextSelection.between(position, position, -1).anchor, 4);
      expect(TextSelection.between(position, position, 1).anchor, 6);
    });

    test('will fall back to a node selection', () {
      final document = doc(hr, '<a>');
      final selection = TextSelection.between(document.resolve(document.tag['a']!), document.resolve(document.tag['a']!));
      expect(selection, isA<NodeSelection>());
      expect(identical((selection as NodeSelection).node, document.firstChild), isTrue);
    });

    test('will collapse towards the other argument', () {
      final document = doc('<a>', p('foo'), '<b>');
      var selection = TextSelection.between(document.resolve(document.tag['a']!), document.resolve(document.tag['b']!));
      expect(selection.anchor, 1);
      expect(selection.head, 4);
      selection = TextSelection.between(document.resolve(document.tag['b']!), document.resolve(document.tag['a']!));
      expect(selection.anchor, 4);
      expect(selection.head, 1);
    });
  });

  group('static finders', () {
    test('atStart and atEnd find text positions', () {
      final document = doc(p('foo'), blockquote(p('bar')));
      expect(Selection.atStart(document).head, 1);
      expect(Selection.atEnd(document).head, 10);
    });

    test('atStart falls back to node selections and all selections', () {
      expect(Selection.atStart(doc(hr(), p('a'))), isA<NodeSelection>());
      final leafOnly = Schema(const SchemaSpec(nodes: {
        'doc': NodeSpec(content: 'block*'),
        'rule': NodeSpec(group: 'block', selectable: false),
        'text': NodeSpec(),
      }));
      final document = leafOnly.node('doc', null, [leafOnly.node('rule')]);
      expect(Selection.atStart(document), isA<AllSelection>());
    });

    test('findFrom respects text only', () {
      final document = doc(hr(), p('a'));
      expect(Selection.findFrom(document.resolve(0), 1, true)!.head, 2);
      expect(Selection.findFrom(document.resolve(0), 1), isA<NodeSelection>());
      expect(Selection.findFrom(document.resolve(4), -1)!.head, 3);
    });

    test('near prefers the bias direction', () {
      final document = doc(p('foo'), '<a>', p('bar'));
      expect(Selection.near(document.resolve(document.tag['a']!)).head, 6);
      expect(Selection.near(document.resolve(document.tag['a']!), -1).head, 4);
    });
  });

  group('JSON', () {
    test('round trips text, node and all selections', () {
      final document = doc(p('foo'), hr(), p('bar'));
      for (final selection in [
        TextSelection.create(document, 2, 4),
        NodeSelection.create(document, 5),
        AllSelection(document),
      ]) {
        final json = selection.toJson();
        expect(Selection.fromJson(document, json).eq(selection), isTrue);
      }
      expect(TextSelection.create(document, 2, 4).toJson(), {'type': 'text', 'anchor': 2, 'head': 4});
      expect(NodeSelection.create(document, 5).toJson(), {'type': 'node', 'anchor': 5});
      expect(AllSelection(document).toJson(), {'type': 'all'});
    });

    test('rejects unknown and duplicate ids', () {
      expect(() => Selection.fromJson(doc(p()), {'type': 'nope'}), throwsRangeError);
      expect(() => Selection.jsonID('text', TextSelection.fromJson), throwsRangeError);
    });
  });

  group('bookmarks', () {
    test('text bookmarks map through changes', () {
      final document = doc(p('foo'));
      final bookmark = TextSelection.create(document, 2, 3).getBookmark();
      final transform = Transform(document).insert(1, schema.text('xx'));
      final resolved = bookmark.map(transform.mapping).resolve(transform.doc);
      expect(resolved.anchor, 4);
      expect(resolved.head, 5);
    });

    test('node bookmarks fall back when the node is deleted', () {
      final document = doc(p('a'), hr(), p('b'));
      final bookmark = NodeSelection.create(document, 3).getBookmark();
      final transform = Transform(document).delete(3, 4);
      final resolved = bookmark.map(transform.mapping).resolve(transform.doc);
      expect(resolved, isA<TextSelection>());
    });

    test('node bookmarks survive unrelated changes', () {
      final document = doc(p('a'), hr(), p('b'));
      final bookmark = NodeSelection.create(document, 3).getBookmark();
      final transform = Transform(document).insert(1, schema.text('zz'));
      final resolved = bookmark.map(transform.mapping).resolve(transform.doc);
      expect(resolved, isA<NodeSelection>());
      expect(resolved.from, 5);
    });

    test('all bookmarks resolve to all selections', () {
      final document = doc(p('a'));
      expect(AllSelection(document).getBookmark().resolve(document), isA<AllSelection>());
    });
  });

  group('mapping', () {
    test('node selections become near selections when deleted', () {
      final state = TestState(document: doc(p('a'), hr(), p('b')));
      state.nodeSelection(3);
      state.apply(state.transaction.delete(3, 4));
      expect(state.selection, isA<TextSelection>());
    });

    test('all selection replace clears the document', () {
      final state = TestState(document: doc(p('a'), p('b')));
      state.apply(state.transaction.setSelection(AllSelection(state.doc)));
      state.deleteSelection();
      expect(state.doc, equalsNode(doc(p())));
      expect(state.selection.head, 1);
    });

    test('visible flags', () {
      final document = doc(p('a'), hr());
      expect(TextSelection.create(document, 1).visible, isTrue);
      expect(NodeSelection.create(document, 3).visible, isFalse);
    });

    test('content slices', () {
      final document = doc(p('ab<a>cd'), p('ef<b>gh'));
      final selection = TextSelection.create(document, document.tag['a']!, document.tag['b']);
      expect(selection.content().toString(), '<paragraph("cd"), paragraph("ef")>(1,1)');
      expect(NodeSelection.create(doc(hr()), 0).content().toString(), '<horizontal_rule>(0,0)');
    });
  });
}
