import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/commands/commands.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';
import 'package:fotion/src/transform/transform.dart';

import '../support/schema.dart';
import '../support/state.dart';

void main() {
  void apply(Node document, Command command, Node? result) => StateTesting.apply(document, command, result);

  Node tagged(Node node, Map<String, int> tags) {
    NodeTagRegistry.registry[node] = tags;
    return node;
  }

  group('joinBackward', () {
    test('can join paragraphs', () => apply(doc(p('hi'), p('<a>there')), Commands.joinBackward, doc(p('hithere'))));
    test('can join out of a nested node', () {
      apply(doc(p('hi'), blockquote(p('<a>there'))), Commands.joinBackward, doc(p('hi'), p('there')));
    });
    test('moves a block into an adjacent wrapper', () {
      apply(doc(blockquote(p('hi')), p('<a>there')), Commands.joinBackward, doc(blockquote(p('hi'), p('there'))));
    });
    test('moves a block into an adjacent wrapper from another wrapper', () {
      apply(doc(blockquote(p('hi')), blockquote(p('<a>there'))), Commands.joinBackward, doc(blockquote(p('hi'), p('there'))));
    });
    test('joins the wrapper to a subsequent one if applicable', () {
      apply(doc(blockquote(p('hi')), p('<a>there'), blockquote(p('x'))), Commands.joinBackward,
          doc(blockquote(p('hi'), p('there'), p('x'))));
    });
    test('moves a block into a list item', () {
      apply(doc(ul(li(p('hi'))), p('<a>there')), Commands.joinBackward, doc(ul(li(p('hi')), li(p('there')))));
    });
    test('joins lists', () {
      apply(doc(ul(li(p('hi'))), ul(li(p('<a>there')))), Commands.joinBackward, doc(ul(li(p('hi')), li(p('there')))));
    });
    test('joins list items', () {
      apply(doc(ul(li(p('hi')), li(p('<a>there')))), Commands.joinBackward, doc(ul(li(p('hi'), p('there')))));
    });
    test('lifts out of a list at the start', () => apply(doc(ul(li(p('<a>there')))), Commands.joinBackward, doc(p('<a>there'))));
    test('joins lists before and after', () {
      apply(doc(ul(li(p('hi'))), p('<a>there'), ul(li(p('x')))), Commands.joinBackward,
          doc(ul(li(p('hi')), li(p('there')), li(p('x')))));
    });
    test('deletes leaf nodes before', () => apply(doc(hr, p('<a>there')), Commands.joinBackward, doc(p('there'))));
    test('lifts before it deletes', () => apply(doc(hr, blockquote(p('<a>there'))), Commands.joinBackward, doc(hr, p('there'))));
    test('does nothing at start of doc', () => apply(doc(p('<a>foo')), Commands.joinBackward, null));
    test('can join single-textblock-child nodes', () {
      final customSchema = Schema(const SchemaSpec(nodes: {
        'text': NodeSpec(inline: true),
        'doc': NodeSpec(content: 'block+'),
        'block': NodeSpec(content: 'para'),
        'para': NodeSpec(content: 'text*'),
      }));
      final document = customSchema.node('doc', null, [
        customSchema.node('block', null, [customSchema.node('para', null, [customSchema.text('a')])]),
        customSchema.node('block', null, [customSchema.node('para', null, [customSchema.text('b')])]),
      ]);
      var state = EditorState.create(EditorStateConfig(doc: document, selection: Selection.near(document.resolve(7))));
      expect(Commands.joinBackward(state, (transaction) => state = state.apply(transaction), null), isTrue);
      expect(state.doc.toString(), 'doc(block(para("ab")))');
    });
    test("doesn't return true on empty blocks that can't be deleted", () {
      apply(doc(p('a'), ul(li(p('<a>'), ul(li('b'))))), Commands.joinBackward, null);
    });
    test("doesn't join surrounding nodes of different types", () {
      apply(doc(ul(li(p('a'))), p('<a>'), ol(li(p('b')))), Commands.joinBackward, doc(ul(li(p('a')), li(p('<a>'))), ol(li(p('b')))));
    });
  });

  group('joinTextblockBackward', () {
    test('can join paragraphs', () => apply(doc(p('hi'), p('<a>there')), Commands.joinTextblockBackward, doc(p('hi<a>there'))));
    test('can join if second block is wrapped', () {
      apply(doc(p('hi'), ul(li(p('<a>there')))), Commands.joinTextblockBackward, doc(p('hi<a>there')));
    });
    test('can join if first block is wrapped', () {
      apply(doc(blockquote(p('hi')), p('<a>there')), Commands.joinTextblockBackward, doc(blockquote(p('hi<a>there'))));
    });
    test('does nothing at start of doc', () => apply(doc(p('<a>foo')), Commands.joinTextblockBackward, null));
    test('can join if inside a nested block', () {
      apply(doc(blockquote(blockquote(p('hi')), p('<a>there'))), Commands.joinTextblockBackward,
          doc(blockquote(blockquote(p('hi<a>there')))));
    });
  });

  group('selectNodeBackward', () {
    test('selects the node before the cut', () {
      apply(doc(blockquote(p('a')), blockquote(p('<a>b'))), Commands.selectNodeBackward,
          doc('<a>', blockquote(p('a')), blockquote(p('b'))));
    });
    test('does nothing when not at the start of the textblock', () => apply(doc(p('a<a>b')), Commands.selectNodeBackward, null));
  });

  group('deleteSelection', () {
    test('deletes part of a text node', () => apply(doc(p('f<a>o<b>o')), Commands.deleteSelection, doc(p('fo'))));
    test('can delete across blocks', () => apply(doc(p('f<a>oo'), p('ba<b>r')), Commands.deleteSelection, doc(p('fr'))));
    test('deletes node selections', () => apply(doc(p('foo'), '<a>', hr()), Commands.deleteSelection, doc(p('foo'))));
    test('moves selection after deleted node', () {
      apply(doc(p('a'), '<a>', p('b'), blockquote(p('c'))), Commands.deleteSelection, doc(p('a'), blockquote(p('<a>c'))));
    });
    test('moves selection before deleted node at end', () {
      apply(doc(p('a'), '<a>', p('b')), Commands.deleteSelection, doc(p('a<a>')));
    });
  });

  group('joinForward', () {
    test('joins two textblocks', () => apply(doc(p('foo<a>'), p('bar')), Commands.joinForward, doc(p('foobar'))));
    test('keeps type of second node when first is empty', () {
      apply(doc(p('x'), p('<a>'), h1('hi')), Commands.joinForward, doc(p('x'), h1('<a>hi')));
    });
    test("clears nodes from joined node that wouldn't be allowed in target node", () {
      apply(doc(pre('foo<a>'), p('bar', img())), Commands.joinForward, doc(pre('foo<a>bar')));
    });
    test('does nothing at the end of the document', () => apply(doc(p('foo<a>')), Commands.joinForward, null));
    test('deletes a leaf node after the current block', () {
      apply(doc(p('foo<a>'), hr(), p('bar')), Commands.joinForward, doc(p('foo'), p('bar')));
    });
    test('pulls the next block into the current list item', () {
      apply(doc(ul(li(p('a<a>')), li(p('b')))), Commands.joinForward, doc(ul(li(p('a'), p('b')))));
    });
    test('joins two blocks inside of a list item', () {
      apply(doc(ul(li(p('a<a>'), p('b')))), Commands.joinForward, doc(ul(li(p('ab')))));
    });
    test('pulls the next block into a blockquote', () {
      apply(doc(blockquote(p('foo<a>')), p('bar')), Commands.joinForward, doc(blockquote(p('foo<a>'), p('bar'))));
    });
    test('joins two blockquotes', () {
      apply(doc(blockquote(p('hi<a>')), blockquote(p('there'))), Commands.joinForward, doc(blockquote(p('hi'), p('there'))));
    });
    test('pulls the next block outside of a wrapping blockquote', () {
      apply(doc(p('foo<a>'), blockquote(p('bar'))), Commands.joinForward, doc(p('foo'), p('bar')));
    });
    test('joins two lists', () {
      apply(doc(ul(li(p('hi<a>'))), ul(li(p('there')))), Commands.joinForward, doc(ul(li(p('hi')), li(p('there')))));
    });
    test('does nothing in a nested node at the end of the document', () {
      apply(doc(ul(li(p('there<a>')))), Commands.joinForward, null);
    });
    test('deletes a leaf node at the end of the document', () {
      apply(doc(p('there<a>'), hr()), Commands.joinForward, doc(p('there')));
    });
    test('moves before it deletes a leaf node', () {
      apply(doc(blockquote(p('there<a>')), hr()), Commands.joinForward, doc(blockquote(p('there'), hr())));
    });
    test("does nothing when it can't join", () {
      apply(doc(p('foo<a>'), ul(li(p('bar'), ul(li(p('baz')))))), Commands.joinForward, null);
    });
  });

  group('joinTextblockForward', () {
    test('can join paragraphs', () => apply(doc(p('hi<a>'), p('there')), Commands.joinTextblockForward, doc(p('hi<a>there'))));
    test('can join if second block is wrapped', () {
      apply(doc(p('hi<a>'), ul(li(p('there')))), Commands.joinTextblockForward, doc(p('hi<a>there')));
    });
    test('can join if first block is wrapped', () {
      apply(doc(blockquote(p('hi<a>')), p('there')), Commands.joinTextblockForward, doc(blockquote(p('hi<a>there'))));
    });
    test('does nothing at end of doc', () => apply(doc(p('foo<a>')), Commands.joinTextblockForward, null));
  });

  group('selectNodeForward', () {
    test('selects the next node', () {
      apply(doc(p('foo<a>'), ul(li(p('bar'), ul(li(p('baz')))))), Commands.selectNodeForward,
          doc(p('foo<a>'), '<a>', ul(li(p('bar'), ul(li(p('baz')))))));
    });
    test('does nothing at end of document', () => apply(doc(p('foo<a>')), Commands.selectNodeForward, null));
  });

  group('joinUp', () {
    test('joins identical parent blocks', () {
      apply(doc(blockquote(p('foo')), blockquote(p('<a>bar'))), Commands.joinUp, doc(blockquote(p('foo'), p('<a>bar'))));
    });
    test('does nothing in the first block', () => apply(doc(blockquote(p('<a>foo')), blockquote(p('bar'))), Commands.joinUp, null));
    test('joins lists', () => apply(doc(ul(li(p('foo'))), ul(li(p('<a>bar')))), Commands.joinUp, doc(ul(li(p('foo')), li(p('bar'))))));
    test('joins list items', () => apply(doc(ul(li(p('foo')), li(p('<a>bar')))), Commands.joinUp, doc(ul(li(p('foo'), p('bar'))))));
    test("doesn't look at ancestors when a block is selected", () {
      apply(doc(ul(li(p('foo')), li('<a>', p('bar')))), Commands.joinUp, null);
    });
    test('can join selected block nodes', () {
      apply(doc(ul(li(p('foo')), '<a>', li(p('bar')))), Commands.joinUp, doc(ul('<a>', li(p('foo'), p('bar')))));
    });
  });

  group('joinDown', () {
    test('joins parent blocks', () {
      apply(doc(blockquote(p('foo<a>')), blockquote(p('bar'))), Commands.joinDown, doc(blockquote(p('foo<a>'), p('bar'))));
    });
    test("doesn't join with the block before", () => apply(doc(blockquote(p('foo')), blockquote(p('<a>bar'))), Commands.joinDown, null));
    test('joins lists', () => apply(doc(ul(li(p('foo<a>'))), ul(li(p('bar')))), Commands.joinDown, doc(ul(li(p('foo')), li(p('bar'))))));
    test('joins list items', () => apply(doc(ul(li(p('<a>foo')), li(p('bar')))), Commands.joinDown, doc(ul(li(p('foo'), p('bar'))))));
    test("doesn't look at parent nodes of a selected node", () {
      apply(doc(ul(li('<a>', p('foo')), li(p('bar')))), Commands.joinDown, null);
    });
    test('can join selected nodes', () {
      apply(doc(ul('<a>', li(p('foo')), li(p('bar')))), Commands.joinDown, doc(ul('<a>', li(p('foo'), p('bar')))));
    });
  });

  group('lift', () {
    test('lifts out of a parent block', () => apply(doc(blockquote(p('<a>foo'))), Commands.lift, doc(p('<a>foo'))));
    test('splits the parent block when necessary', () {
      apply(doc(blockquote(p('foo'), p('<a>bar'), p('baz'))), Commands.lift, doc(blockquote(p('foo')), p('bar'), blockquote(p('baz'))));
    });
    test('can lift out of a list', () => apply(doc(ul(li(p('<a>foo')))), Commands.lift, doc(p('foo'))));
    test('does nothing for a top-level block', () => apply(doc(p('<a>foo')), Commands.lift, null));
    test('lifts out of the innermost parent', () {
      apply(doc(blockquote(ul(li(p('foo<a>'))))), Commands.lift, doc(blockquote(p('foo<a>'))));
    });
    test('can lift a node selection', () => apply(doc(blockquote('<a>', ul(li(p('foo'))))), Commands.lift, doc('<a>', ul(li(p('foo'))))));
    test('lifts out of a nested list', () {
      apply(doc(ul(li(p('one'), ul(li(p('<a>sub1')), li(p('sub2')))), li(p('two')))), Commands.lift,
          doc(ul(li(p('one'), p('<a>sub1'), ul(li(p('sub2')))), li(p('two')))));
    });
  });

  group('wrapIn', () {
    final wrap = Commands.wrapIn(schema.nodes['blockquote']!);
    test('can wrap a paragraph', () => apply(doc(p('fo<a>o')), wrap, doc(blockquote(p('foo')))));
    test('wraps multiple pragraphs', () {
      apply(doc(p('fo<a>o'), p('bar'), p('ba<b>z'), p('quux')), wrap, doc(blockquote(p('foo'), p('bar'), p('baz')), p('quux')));
    });
    test('wraps an already wrapped node', () => apply(doc(blockquote(p('fo<a>o'))), wrap, doc(blockquote(blockquote(p('foo'))))));
    test('can wrap a node selection', () => apply(doc('<a>', ul(li(p('foo')))), wrap, doc(blockquote(ul(li(p('foo')))))));
  });

  group('splitBlock', () {
    test('splits a paragraph at the end', () => apply(doc(p('foo<a>')), Commands.splitBlock, doc(p('foo'), p())));
    test('split a pragraph in the middle', () => apply(doc(p('foo<a>bar')), Commands.splitBlock, doc(p('foo'), p('bar'))));
    test('splits a paragraph from a heading', () => apply(doc(h1('foo<a>')), Commands.splitBlock, doc(h1('foo'), p())));
    test('splits a heading in two when in the middle', () => apply(doc(h1('foo<a>bar')), Commands.splitBlock, doc(h1('foo'), h1('bar'))));
    test('deletes selected content', () => apply(doc(p('fo<a>ob<b>ar')), Commands.splitBlock, doc(p('fo'), p('ar'))));
    test('splits a parent block when a node is selected', () {
      apply(doc(ol(li(p('a')), '<a>', li(p('b')), li(p('c')))), Commands.splitBlock, doc(ol(li(p('a'))), ol(li(p('b')), li(p('c')))));
    });
    test("doesn't split the parent block when at the start", () {
      apply(doc(ol('<a>', li(p('a')), li(p('b')), li(p('c')))), Commands.splitBlock, null);
    });
    test('splits off a normal paragraph when splitting at the start of a textblock', () {
      apply(doc(h1('<a>foo')), Commands.splitBlock, doc(p(), h1('foo')));
    });

    final headingSchema = Schema(SchemaSpec(nodes: {
      ...schema.spec.nodes,
      'heading': const NodeSpec(content: 'inline*'),
      'doc': const NodeSpec(content: 'heading block*'),
      'span': const NodeSpec(inline: true, group: 'inline', content: 'inline*'),
    }));
    Node headingDocument(int anchor) {
      return tagged(
        headingSchema.node('doc', null, [headingSchema.node('heading', {'level': 1}, headingSchema.text('foobar'))]),
        {'a': anchor},
      );
    }

    test("splits a paragraph from a heading when a double heading isn't allowed", () {
      apply(headingDocument(4), Commands.splitBlock, headingSchema.node('doc', null, [
        headingSchema.node('heading', {'level': 1}, headingSchema.text('foo')),
        headingSchema.node('paragraph', null, headingSchema.text('bar')),
      ]));
    });
    test("won't try to reset the type of an empty leftover when the schema forbids it", () {
      apply(headingDocument(1), Commands.splitBlock, headingSchema.node('doc', null, [
        headingSchema.node('heading', {'level': 1}),
        headingSchema.node('paragraph', null, headingSchema.text('foobar')),
      ]));
    });
    test('can split an inline node', () {
      final document = tagged(
        headingSchema.node('doc', null, [
          headingSchema.node('heading', {'level': 1}, [headingSchema.node('span', null, headingSchema.text('abcd'))]),
        ]),
        {'a': 4},
      );
      apply(document, Commands.splitBlock, headingSchema.node('doc', null, [
        headingSchema.node('heading', {'level': 1}, headingSchema.node('span', null, headingSchema.text('ab'))),
        headingSchema.node('paragraph', null, headingSchema.node('span', null, headingSchema.text('cd'))),
      ]));
    });
    test('prefers textblocks', () {
      final customSchema = Schema(const SchemaSpec(nodes: {
        'text': NodeSpec(),
        'para': NodeSpec(content: 'text*'),
        'section': NodeSpec(content: 'para+'),
        'doc': NodeSpec(content: 'para* section*'),
      }));
      final document = tagged(customSchema.node('doc', null, [customSchema.node('para', null, [customSchema.text('hello')])]), {'a': 3});
      apply(document, Commands.splitBlock, customSchema.node('doc', null, [
        customSchema.node('para', null, [customSchema.text('he')]),
        customSchema.node('para', null, [customSchema.text('llo')]),
      ]));
    });
  });

  group('splitBlockAs', () {
    test('splits to the appropriate type', () {
      apply(
        doc(p('on<a>e')),
        Commands.splitBlockAs((node, atEnd, resolvedFrom) => NodeTypeWithAttrs(node.type.schema.nodes['heading']!, {'level': 1})),
        doc(p('on'), h1('<a>e')),
      );
    });
    test('passes an end-of-block flag', () {
      apply(
        doc(p('one<a>')),
        Commands.splitBlockAs((node, atEnd, resolvedFrom) => atEnd ? NodeTypeWithAttrs(node.type.schema.nodes['code_block']!) : null),
        doc(p('one'), pre('<a>')),
      );
    });
  });

  group('splitBlockKeepMarks', () {
    test('keeps marks when used after marked text', () {
      var state = StateTesting.stateFor(doc(p(strong('foo<a>'), 'bar')));
      Commands.splitBlockKeepMarks(state, (transaction) => state = state.apply(transaction), null);
      expect(state.storedMarks!.length, 1);
    });
    test('preserves the stored marks', () {
      var state = StateTesting.stateFor(doc(p(em('foo<a>'))));
      Commands.toggleMark(schema.marks['strong']!)(state, (transaction) => state = state.apply(transaction), null);
      Commands.splitBlockKeepMarks(state, (transaction) => state = state.apply(transaction), null);
      expect(state.storedMarks!.length, 2);
    });
  });

  group('liftEmptyBlock', () {
    test('splits the parent block when there are sibling before', () {
      apply(doc(blockquote(p('foo'), p('<a>'), p('bar'))), Commands.liftEmptyBlock, doc(blockquote(p('foo')), blockquote(p(), p('bar'))));
    });
    test('lifts the last child out of its parent', () {
      apply(doc(blockquote(p('foo'), p('<a>'))), Commands.liftEmptyBlock, doc(blockquote(p('foo')), p()));
    });
    test('lifts an only child', () {
      apply(doc(blockquote(p('foo')), blockquote(p('<a>'))), Commands.liftEmptyBlock, doc(blockquote(p('foo')), p('<a>')));
    });
    test('does not violate schema constraints', () {
      apply(doc(ul(li(p('<a>foo'), blockquote(p('bar'))))), Commands.liftEmptyBlock, null);
    });
    test('lifts out of a list', () => apply(doc(ul(li(p('hi')), li(p('<a>')))), Commands.liftEmptyBlock, doc(ul(li(p('hi'))), p())));
  });

  group('createParagraphNear', () {
    test('creates a paragraph before a selected node at the start of the doc', () {
      apply(doc('<a>', hr(), hr()), Commands.createParagraphNear, doc(p(), hr(), hr()));
    });
    test('creates a paragraph after a lone selected node', () => apply(doc('<a>', hr()), Commands.createParagraphNear, doc(hr(), p())));
    test('creates a paragraph after selected nodes not at the start of the doc', () {
      apply(doc(p(), '<a>', hr()), Commands.createParagraphNear, doc(p(), hr(), p()));
    });
  });

  group('setBlockType', () {
    final setHeading = Commands.setBlockType(schema.nodes['heading']!, {'level': 1});
    final setParagraph = Commands.setBlockType(schema.nodes['paragraph']!);
    final setCode = Commands.setBlockType(schema.nodes['code_block']!);
    test('can change the type of a paragraph', () => apply(doc(p('fo<a>o')), setHeading, doc(h1('foo'))));
    test('can change the type of a code block', () => apply(doc(pre('fo<a>o')), setHeading, doc(h1('foo'))));
    test('can make a heading into a paragraph', () => apply(doc(h1('fo<a>o')), setParagraph, doc(p('foo'))));
    test('preserves marks', () => apply(doc(h1('fo<a>o', em('bar'))), setParagraph, doc(p('foo', em('bar')))));
    test('acts on node selections', () => apply(doc('<a>', h1('foo')), setParagraph, doc(p('foo'))));
    test('can make a block a code block', () => apply(doc(h1('fo<a>o')), setCode, doc(pre('foo'))));
    test('clears marks when necessary', () => apply(doc(p('fo<a>o', em('bar'))), setCode, doc(pre('foobar'))));
    test('acts on multiple blocks when possible', () {
      apply(doc(p('a<a>bc'), p('def'), ul(li(p('ghi'), p('jk<b>l')))), setCode,
          doc(pre('a<a>bc'), pre('def'), ul(li(p('ghi'), pre('jk<b>l')))));
    });
    test('returns false when all textblocks in the selection are already this type', () {
      apply(doc(pre('a<a>bc'), pre('de<b>f')), setCode, null);
    });
    test("returns false when the selected blocks can't be changed", () {
      apply(doc(ul(p('a<a>b<b>c'), p('def'))), setCode, null);
    });
  });

  group('selectParentNode', () {
    test('selects the whole textblock', () {
      apply(doc(ul(li(p('foo'), p('b<a>ar')), li(p('baz')))), Commands.selectParentNode,
          doc(ul(li(p('foo'), '<a>', p('bar')), li(p('baz')))));
    });
    test('goes one level up when on a block', () {
      apply(doc(ul(li(p('foo'), '<a>', p('bar')), li(p('baz')))), Commands.selectParentNode,
          doc(ul('<a>', li(p('foo'), p('bar')), li(p('baz')))));
    });
    test('goes further up', () {
      apply(doc(ul('<a>', li(p('foo'), p('bar')), li(p('baz')))), Commands.selectParentNode,
          doc('<a>', ul(li(p('foo'), p('bar')), li(p('baz')))));
    });
    test('stops at the top level', () {
      apply(doc('<a>', ul(li(p('foo'), p('bar')), li(p('baz')))), Commands.selectParentNode,
          doc('<a>', ul(li(p('foo'), p('bar')), li(p('baz')))));
    });
  });

  group('autoJoin', () {
    test('joins lists when deleting a paragraph between them', () {
      apply(doc(ul(li(p('a'))), '<a>', p('b'), ul(li(p('c')))), Commands.autoJoin(Commands.deleteSelection, ['bullet_list']),
          doc(ul(li(p('a')), li(p('c')))));
    });
    test("doesn't join lists when deleting an item inside of them", () {
      apply(doc(ul(li(p('a')), '<a>', li(p('b'))), ul(li(p('c')))), Commands.autoJoin(Commands.deleteSelection, ['bullet_list']),
          doc(ul(li(p('a'))), ul(li(p('c')))));
    });
    test('joins lists when wrapping a paragraph after them in a list', () {
      apply(doc(ul(li(p('a'))), p('b<a>')), Commands.autoJoin(Commands.wrapIn(schema.nodes['bullet_list']!), ['bullet_list']),
          doc(ul(li(p('a')), li(p('b')))));
    });
    test('joins lists when wrapping a paragraph between them in a list', () {
      apply(doc(ul(li(p('a'))), p('b<a>'), ul(li(p('c')))),
          Commands.autoJoin(Commands.wrapIn(schema.nodes['bullet_list']!), ['bullet_list']), doc(ul(li(p('a')), li(p('b')), li(p('c')))));
    });
    test('joins lists when lifting a list between them', () {
      apply(doc(ul(li(p('a'))), blockquote('<a>', ul(li(p('b')))), ul(li(p('c')))), Commands.autoJoin(Commands.lift, ['bullet_list']),
          doc(ul(li(p('a')), li(p('b')), li(p('c')))));
    });
    test('accepts a predicate', () {
      apply(doc(ul(li(p('a'))), '<a>', p('b'), ul(li(p('c')))),
          Commands.autoJoin(Commands.deleteSelection, (Node before, Node after) => before.type.name == 'bullet_list'),
          doc(ul(li(p('a')), li(p('c')))));
    });
  });

  group('toggleMark', () {
    final toggleEm = Commands.toggleMark(schema.marks['em']!);
    final toggleStrong = Commands.toggleMark(schema.marks['strong']!);
    final toggleEmKeep = Commands.toggleMark(schema.marks['em']!, removeWhenPresent: false);

    test('can add a mark', () => apply(doc(p('one <a>two<b>')), toggleEm, doc(p('one ', em('two')))));
    test('can stack marks', () => apply(doc(p('one <a>tw', strong('o<b>'))), toggleEm, doc(p('one ', em('tw', strong('o'))))));
    test('can remove marks', () => apply(doc(p(em('one <a>two<b>'))), toggleEm, doc(p(em('one '), 'two'))));
    test('can toggle pending marks', () {
      var state = StateTesting.stateFor(doc(p('hell<a>o')));
      void run(Command command) => command(state, (transaction) => state = state.apply(transaction), null);
      run(toggleEm);
      expect(state.storedMarks!.length, 1);
      run(toggleStrong);
      expect(state.storedMarks!.length, 2);
      run(toggleEm);
      expect(state.storedMarks!.length, 1);
    });
    test('skips whitespace at selection ends when adding marks', () {
      apply(doc(p('one<a> two  <b>three')), toggleEm, doc(p('one ', em('two'), '  three')));
    });
    test("doesn't skip whitespace-only selections", () => apply(doc(p('one<a> <b>two')), toggleEm, doc(p('one', em(' '), 'two'))));
    test('includes whitespace when asked', () {
      apply(doc(p('one<a> two  <b>three')), Commands.toggleMark(schema.marks['em']!, includeWhitespace: true),
          doc(p('one', em(' two  '), 'three')));
    });
    test('can add marks with remove-when-present off', () {
      apply(doc(p('<a>', em('one'), ' two<b>')), toggleEmKeep, doc(p(em('one two'))));
      apply(doc(p('<a>three<b>')), toggleEmKeep, doc(p(em('three'))));
    });
    test('can remove marks with remove-when-present off', () {
      apply(doc(p(em('o<a>ne two<b>'))), toggleEmKeep, doc(p(em('o'), 'ne two')));
    });
    test('can remove marks with trailing space when remove-when-present is off', () {
      apply(doc(p(em('o<a>ne two'), '  <b>three')), toggleEmKeep, doc(p(em('o'), 'ne two  three')));
    });

    final footnoteSchema = Schema(const SchemaSpec(
      nodes: {
        'text': NodeSpec(inline: true),
        'doc': NodeSpec(content: 'para+'),
        'footnote': NodeSpec(content: 'text*', atom: true, inline: true),
        'para': NodeSpec(content: '(text | footnote)*'),
      },
      marks: {'em': MarkSpec()},
    ));
    final footnoteDoc = NodeBuilder(footnoteSchema.nodes['doc']!);
    final para = NodeBuilder(footnoteSchema.nodes['para']!);
    final footnote = NodeBuilder(footnoteSchema.nodes['footnote']!);
    final footnoteEm = MarkBuilder(footnoteSchema.marks['em']!);
    final emType = footnoteSchema.marks['em']!;

    test('enters inline atoms by default', () {
      apply(footnoteDoc(para('h<a>ello', footnote('okay'), '<b>')), Commands.toggleMark(emType),
          footnoteDoc(para('h', footnoteEm('ello', footnote(footnoteEm('okay'))))));
    });
    test("doesn't enter inline atoms to add a mark when told not to", () {
      apply(footnoteDoc(para('h<a>ello', footnote('okay'), '<b>')), Commands.toggleMark(emType, enterInlineAtoms: false),
          footnoteDoc(para('h', footnoteEm('ello', footnote('okay')))));
    });
    test('can apply styles inside inline atoms', () {
      apply(footnoteDoc(para('hello', footnote('o<a>kay<b>'))), Commands.toggleMark(emType, enterInlineAtoms: false),
          footnoteDoc(para('hello', footnote('o', footnoteEm('kay')))));
    });
    test('can add a mark even if already active inside an inline atom', () {
      apply(footnoteDoc(para('h<a>ello', footnote(footnoteEm('okay')), '<b>')), Commands.toggleMark(emType, enterInlineAtoms: false),
          footnoteDoc(para('h', footnoteEm('ello', footnote(footnoteEm('okay'))))));
    });
    test("doesn't enter inline atoms to remove a mark when told not to", () {
      apply(footnoteDoc(para(footnoteEm('h<a>ello', footnote(footnoteEm('okay')), '<b>'))),
          Commands.toggleMark(emType, enterInlineAtoms: false), footnoteDoc(para(footnoteEm('h'), 'ello', footnote(footnoteEm('okay')))));
    });
  });

  group('selectTextblockStart and selectTextblockEnd', () {
    test('can move the cursor when the selection is empty', () {
      apply(doc(p('one <a>two')), Commands.selectTextblockStart, doc(p('<a>one two')));
      apply(doc(p('one <a>two')), Commands.selectTextblockEnd, doc(p('one two<a>')));
    });
    test('can move the cursor when the selection is not empty', () {
      apply(doc(p('one <a>two<b>')), Commands.selectTextblockStart, doc(p('<a>one two')));
      apply(doc(p('one <a>two<b>')), Commands.selectTextblockEnd, doc(p('one two<a>')));
    });
    test('can move the cursor when the selection crosses multiple text blocks', () {
      apply(doc(p('one <a>two'), p('three<b> four')), Commands.selectTextblockStart, doc(p('<a>one two'), p('three four')));
      apply(doc(p('one <a>two'), p('three<b> four')), Commands.selectTextblockEnd, doc(p('one two'), p('three four<a>')));
    });
  });

  group('misc', () {
    test('newlineInCode inserts a newline in code blocks', () => apply(doc(pre('fo<a>o')), Commands.newlineInCode, doc(pre('fo\no'))));
    test('newlineInCode does nothing outside code', () => apply(doc(p('fo<a>o')), Commands.newlineInCode, null));
    test('exitCode creates a paragraph after code', () => apply(doc(pre('fo<a>o')), Commands.exitCode, doc(pre('foo'), p('<a>'))));
    test('selectAll selects the document', () {
      var state = StateTesting.stateFor(doc(p('a<a>b')));
      Commands.selectAll(state, (transaction) => state = state.apply(transaction), null);
      expect(state.selection, isA<AllSelection>());
    });
    test('chainCommands stops at the first applicable command', () {
      apply(doc(p('foo<a>')), Commands.chainCommands([Commands.joinForward, Commands.splitBlock]), doc(p('foo'), p()));
    });
    test('joinBackward consults the view', () {
      final state = StateTesting.stateFor(doc(p('hi'), p('t<a>here')));
      final refusing = TestView(state, endOfTextblockHandler: (direction, state) => false);
      expect(Commands.joinBackward(refusing.state, refusing.dispatch, refusing), isFalse);
      final accepting = TestView(state, endOfTextblockHandler: (direction, state) => direction == 'backward');
      expect(Commands.joinBackward(accepting.state, accepting.dispatch, accepting), isTrue);
      expect(accepting.state.doc, equalsNode(doc(p('hithere'))));
    });
    test('base keymaps contain the expected bindings', () {
      expect(Commands.pcBaseKeymap.keys, containsAll(['Enter', 'Mod-Enter', 'Backspace', 'Delete', 'Mod-a']));
      expect(Commands.macBaseKeymap.keys, containsAll(['Ctrl-h', 'Ctrl-a', 'Ctrl-e', 'Enter']));
      apply(doc(p('foo<a>bar')), Commands.pcBaseKeymap['Enter']!, doc(p('foo'), p('bar')));
    });
  });
}
