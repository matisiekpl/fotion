import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/commands/list.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';

import '../support/schema.dart';
import '../support/state.dart';

void main() {
  void apply(Node document, Command command, Node? result) => StateTesting.apply(document, command, result);

  group('wrapInList', () {
    final wrap = ListCommands.wrapInList(schema.nodes['bullet_list']!);
    final wrapOrdered = ListCommands.wrapInList(schema.nodes['ordered_list']!);
    test('can wrap a paragraph', () => apply(doc(p('<a>foo')), wrap, doc(ul(li(p('foo'))))));
    test('can wrap a nested paragraph', () => apply(doc(blockquote(p('<a>foo'))), wrapOrdered, doc(blockquote(ol(li(p('foo')))))));
    test('can wrap multiple paragraphs', () {
      apply(doc(p('foo'), p('ba<a>r'), p('ba<b>z')), wrap, doc(p('foo'), ul(li(p('bar')), li(p('baz')))));
    });
    test("doesn't wrap the first paragraph in a list item", () => apply(doc(ul(li(p('<a>foo')))), wrap, null));
    test("doesn't wrap the first para in a different type of list item", () => apply(doc(ol(li(p('<a>foo')))), wrapOrdered, null));
    test('does wrap the second paragraph in a list item', () {
      apply(doc(ul(li(p('foo'), p('<a>bar')))), wrap, doc(ul(li(p('foo'), ul(li(p('bar')))))));
    });
    test('joins with the list item above when wrapping its first paragraph', () {
      apply(doc(ul(li(p('foo')), li(p('<a>bar')), li(p('baz')))), wrapOrdered, doc(ul(li(p('foo'), ol(li(p('bar')))), li(p('baz')))));
    });
    test('only splits items where valid', () {
      apply(doc(p('<a>one'), ol(li('two')), p('three<b>')), wrapOrdered, doc(ol(li(p('one'), ol(li('two'))), li(p('three')))));
    });
  });

  group('splitListItem', () {
    final split = ListCommands.splitListItem(schema.nodes['list_item']!);
    test('has no effect outside of a list', () => apply(doc(p('foo<a>bar')), split, null));
    test('has no effect on the top level', () => apply(doc('<a>', p('foobar')), split, null));
    test('can split a list item', () => apply(doc(ul(li(p('foo<a>bar')))), split, doc(ul(li(p('foo')), li(p('bar'))))));
    test('can split a list item at the end', () => apply(doc(ul(li(p('foobar<a>')))), split, doc(ul(li(p('foobar')), li(p())))));
    test('deletes selected content', () => apply(doc(ul(li(p('foo<a>ba<b>r')))), split, doc(ul(li(p('foo')), li(p('r'))))));
    test('splits when lifting from a nested list', () {
      apply(doc(ul(li(p('a'), ul(li(p('b')), li(p('<a>'))))), p('x')), split, doc(ul(li(p('a'), ul(li(p('b')))), li(p('<a>'))), p('x')));
    });
    test('can lift from a continued nested list item', () {
      apply(doc(ul(li(p('a'), ul(li(p('b')), li(p('ok'), p('<a>'))))), p('x')), split,
          doc(ul(li(p('a'), ul(li(p('b')), li(p('ok')))), li(p('<a>'))), p('x')));
    });
    test('correctly lifts an entirely empty sublist', () {
      apply(doc(ul(li(p('one'), ul(li(p('<a>'))), p('two')))), split, doc(ul(li(p('one')), li(p('<a>')), li(p('two')))));
    });
    test('accepts a list of item types', () {
      apply(doc(ul(li(p('foo<a>bar')))), ListCommands.splitListItem([schema.nodes['list_item']!]), doc(ul(li(p('foo')), li(p('bar')))));
    });
  });

  group('splitListItemKeepMarks', () {
    test('keeps marks', () {
      var state = StateTesting.stateFor(doc(ul(li(p(strong('foo<a>'), 'bar')))));
      ListCommands.splitListItemKeepMarks(schema.nodes['list_item']!)(state, (transaction) => state = state.apply(transaction), null);
      expect(state.doc, equalsNode(doc(ul(li(p(strong('foo'))), li(p('bar'))))));
      expect(state.storedMarks!.length, 1);
    });
  });

  group('liftListItem', () {
    final lift = ListCommands.liftListItem(schema.nodes['list_item']!);
    test('can lift from a nested list', () {
      apply(doc(ul(li(p('hello'), ul(li(p('o<a><b>ne')), li(p('two')))))), lift, doc(ul(li(p('hello')), li(p('one'), ul(li(p('two')))))));
    });
    test('can lift two items from a nested list', () {
      apply(doc(ul(li(p('hello'), ul(li(p('o<a>ne')), li(p('two<b>')))))), lift, doc(ul(li(p('hello')), li(p('one')), li(p('two')))));
    });
    test('can lift two items from a nested three-item list', () {
      apply(doc(ul(li(p('hello'), ul(li(p('o<a>ne')), li(p('two<b>')), li(p('three')))))), lift,
          doc(ul(li(p('hello')), li(p('one')), li(p('two'), ul(li(p('three')))))));
    });
    test('can lift an item out of a list', () => apply(doc(p('a'), ul(li(p('b<a>'))), p('c')), lift, doc(p('a'), p('b'), p('c'))));
    test('can lift two items out of a list', () {
      apply(doc(p('a'), ul(li(p('b<a>')), li(p('c<b>'))), p('d')), lift, doc(p('a'), p('b'), p('c'), p('d')));
    });
    test('can lift three items from the middle of a list', () {
      apply(doc(ul(li(p('a')), li(p('b<a>')), li(p('c')), li(p('d<b>')), li(p('e')))), lift,
          doc(ul(li(p('a'))), p('b'), p('c'), p('d'), ul(li(p('e')))));
    });
    test('can lift the first item from a list', () {
      apply(doc(ul(li(p('a<a>')), li(p('b')), li(p('c')))), lift, doc(p('a'), ul(li(p('b')), li(p('c')))));
    });
    test('can lift the last item from a list', () {
      apply(doc(ul(li(p('a')), li(p('b')), li(p('c<a>')))), lift, doc(ul(li(p('a')), li(p('b'))), p('c')));
    });
    test('joins adjacent lists when lifting an item with subitems', () {
      apply(doc(ol(li(p('a'), ol(li(p('<a>b<b>'), ol(li(p('c')))), li(p('d')))), li(p('e')))), lift,
          doc(ol(li(p('a')), li(p('b'), ol(li(p('c')), li(p('d')))), li(p('e')))));
    });
    test('only joins adjacent lists when lifting if their types match', () {
      apply(doc(ol(li(p('a'), ul(li(p('<a>b<b>'), ol(li(p('c')))), li(p('d')))))), lift,
          doc(ol(li(p('a')), li(p('b'), ol(li(p('c'))), ul(li(p('d')))))));
    });
  });

  group('sinkListItem', () {
    final sink = ListCommands.sinkListItem(schema.nodes['list_item']!);
    test('can wrap a simple item in a list', () {
      apply(doc(ul(li(p('one')), li(p('t<a><b>wo')), li(p('three')))), sink, doc(ul(li(p('one'), ul(li(p('two')))), li(p('three')))));
    });
    test("won't wrap the first item in a sublist", () => apply(doc(ul(li(p('o<a><b>ne')), li(p('two')), li(p('three')))), sink, null));
    test("will move an item's content into the item above", () {
      apply(doc(ul(li(p('one')), li(p('...'), ul(li(p('two')))), li(p('t<a><b>hree')))), sink,
          doc(ul(li(p('one')), li(p('...'), ul(li(p('two')), li(p('three')))))));
    });
  });

  group('addListNodes', () {
    test('appends list nodes to a schema spec', () {
      final nodes = ListCommands.addListNodes(TestSchema.basicNodes, 'paragraph block*', 'block');
      expect(nodes.keys.toList().sublist(nodes.length - 3), ['ordered_list', 'bullet_list', 'list_item']);
      final listSchema = Schema(SchemaSpec(nodes: nodes, marks: TestSchema.basicMarks));
      expect(listSchema.nodes['bullet_list']!.isInGroup('block'), isTrue);
      expect(listSchema.nodes['list_item']!.spec.defining, isTrue);
      expect(listSchema.nodes['ordered_list']!.create().attrs, {'order': 1});
    });
  });
}
