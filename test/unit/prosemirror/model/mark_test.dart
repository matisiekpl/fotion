import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';

import '../support/schema.dart';

void main() {
  final emphasis = schema.mark('em');
  final strongMark = schema.mark('strong');
  Mark link(String href, [String? title]) => schema.mark('link', {'href': href, 'title': title});
  final codeMark = schema.mark('code');

  final customSchema = Schema(const SchemaSpec(
    nodes: {
      'doc': NodeSpec(content: 'paragraph+'),
      'paragraph': NodeSpec(content: 'text*'),
      'text': NodeSpec(),
    },
    marks: {
      'remark': MarkSpec(attrs: {'id': AttributeSpec()}, excludes: '', inclusive: false),
      'user': MarkSpec(attrs: {'id': AttributeSpec()}, excludes: '_'),
      'strong': MarkSpec(excludes: 'em-group'),
      'em': MarkSpec(group: 'em-group'),
    },
  ));
  final custom = customSchema.marks;
  final remark1 = custom['remark']!.create({'id': 1});
  final remark2 = custom['remark']!.create({'id': 2});
  final user1 = custom['user']!.create({'id': 1});
  final user2 = custom['user']!.create({'id': 2});
  final customEm = custom['em']!.create();
  final customStrong = custom['strong']!.create();

  void same(List<Mark> actual, List<Mark> expected) => expect(Mark.sameSet(actual, expected), isTrue, reason: '$actual vs $expected');

  group('sameSet', () {
    test('returns true for two empty sets', () => expect(Mark.sameSet([], []), isTrue));
    test('returns true for simple identical sets', () => expect(Mark.sameSet([emphasis, strongMark], [emphasis, strongMark]), isTrue));
    test('returns false for different sets', () => expect(Mark.sameSet([emphasis, strongMark], [emphasis, codeMark]), isFalse));
    test('returns false when set size differs', () {
      expect(Mark.sameSet([emphasis, strongMark], [emphasis, strongMark, codeMark]), isFalse);
    });
    test('recognizes identical links in set', () {
      expect(Mark.sameSet([link('http://foo'), codeMark], [link('http://foo'), codeMark]), isTrue);
    });
    test('recognizes different links in set', () {
      expect(Mark.sameSet([link('http://foo'), codeMark], [link('http://bar'), codeMark]), isFalse);
    });
  });

  group('eq', () {
    test('considers identical links to be the same', () => expect(link('http://foo').eq(link('http://foo')), isTrue));
    test('considers different links to differ', () => expect(link('http://foo').eq(link('http://bar')), isFalse));
    test('considers links with different titles to differ', () => expect(link('http://foo', 'A').eq(link('http://foo', 'B')), isFalse));
  });

  group('addToSet', () {
    test('can add to the empty set', () => same(emphasis.addToSet([]), [emphasis]));
    test('is a no-op when the added thing is in set', () => same(emphasis.addToSet([emphasis]), [emphasis]));
    test('adds marks with lower rank before others', () => same(emphasis.addToSet([strongMark]), [emphasis, strongMark]));
    test('adds marks with higher rank after others', () => same(strongMark.addToSet([emphasis]), [emphasis, strongMark]));
    test('replaces different marks with new attributes', () {
      same(link('http://bar').addToSet([link('http://foo'), emphasis]), [link('http://bar'), emphasis]);
    });
    test('does nothing when adding an existing link', () {
      same(link('http://foo').addToSet([emphasis, link('http://foo')]), [emphasis, link('http://foo')]);
    });
    test('puts code marks at the end', () {
      same(codeMark.addToSet([emphasis, strongMark, link('http://foo')]), [emphasis, strongMark, link('http://foo'), codeMark]);
    });
    test('puts marks with middle rank in the middle', () => same(strongMark.addToSet([emphasis, codeMark]), [emphasis, strongMark, codeMark]));
    test('allows nonexclusive instances of marks with the same type', () => same(remark2.addToSet([remark1]), [remark1, remark2]));
    test("doesn't duplicate identical instances of nonexclusive marks", () => same(remark1.addToSet([remark1]), [remark1]));
    test('clears all others when adding a globally-excluding mark', () => same(user1.addToSet([remark1, customEm]), [user1]));
    test('does not allow adding another mark to a globally-excluding mark', () => same(customEm.addToSet([user1]), [user1]));
    test('does overwrite a globally-excluding mark when adding another instance', () => same(user2.addToSet([user1]), [user2]));
    test("doesn't add anything when another mark excludes the added mark", () {
      same(customEm.addToSet([remark1, customStrong]), [remark1, customStrong]);
    });
    test('remove excluded marks when adding a mark', () => same(customStrong.addToSet([remark1, customEm]), [remark1, customStrong]));
  });

  group('removeFromSet', () {
    test('is a no-op for the empty set', () => same(emphasis.removeFromSet([]), []));
    test('can remove the last mark from a set', () => same(emphasis.removeFromSet([emphasis]), []));
    test("is a no-op when the mark isn't in the set", () => same(strongMark.removeFromSet([emphasis]), [emphasis]));
    test('can remove a mark with attributes', () => same(link('http://foo').removeFromSet([link('http://foo')]), []));
    test("doesn't remove a mark when its attrs differ", () {
      same(link('http://foo', 'title').removeFromSet([link('http://foo')]), [link('http://foo')]);
    });
  });

  group('ResolvedPos.marks', () {
    void isAt(Node document, Mark mark, bool result) {
      expect(mark.isInSet(document.resolve(document.tag['a']!).marks()), result);
    }

    test('recognizes a mark exists inside marked text', () => isAt(doc(p(em('fo<a>o'))), emphasis, true));
    test("recognizes a mark doesn't exist in non-marked text", () => isAt(doc(p(em('fo<a>o'))), strongMark, false));
    test('considers a mark active after the mark', () => isAt(doc(p(em('hi'), '<a> there')), emphasis, true));
    test('considers a mark inactive before the mark', () => isAt(doc(p('one <a>', em('two'))), emphasis, false));
    test('considers a mark active at the start of the textblock', () => isAt(doc(p(em('<a>one'))), emphasis, true));
    test('notices that attributes differ', () => isAt(doc(p(a('li<a>nk'))), link('http://baz'), false));

    final customDocument = customSchema.node('doc', null, [
      customSchema.node('paragraph', null, [customSchema.text('one', [remark1, customStrong]), customSchema.text('two')]),
      customSchema.node('paragraph', null, [
        customSchema.text('one'),
        customSchema.text('two', [remark1]),
        customSchema.text('three', [remark1]),
      ]),
      customSchema.node('paragraph', null, [customSchema.text('one', [remark2]), customSchema.text('two', [remark1])]),
    ]);

    test('omits non-inclusive marks at end of mark', () => same(customDocument.resolve(4).marks(), [customStrong]));
    test('includes non-inclusive marks inside a text node', () => same(customDocument.resolve(3).marks(), [remark1, customStrong]));
    test('omits non-inclusive marks at the end of a line', () => same(customDocument.resolve(20).marks(), []));
    test('includes non-inclusive marks between two marked nodes', () => same(customDocument.resolve(15).marks(), [remark1]));
    test('excludes non-inclusive marks at a point where mark attrs change', () => same(customDocument.resolve(25).marks(), []));
  });

  group('json', () {
    test('writes attrs only when present', () {
      expect(emphasis.toJson(), {'type': 'em'});
      expect(link('x').toJson(), {
        'type': 'link',
        'attrs': {'href': 'x', 'title': null},
      });
      expect(Mark.fromJson(schema, link('x').toJson()).eq(link('x')), isTrue);
    });
  });
}
