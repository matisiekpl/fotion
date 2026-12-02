import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';
import 'package:fotion/src/blocks/definition.dart';

import 'helpers.dart';

void main() {
  final chip = FotionBlock(
    name: 'chip',
    kind: BlockKind.inline,
    attrs: const {
      'entryId': BlockAttribute(null, type: BlockAttributeType.string),
      'status': BlockAttribute('pending'),
      'count': BlockAttribute(0),
      'slots': BlockAttribute([]),
      'verified': BlockAttribute(false),
    },
    renderText: (attributes) => '[${attributes['entryId']}]',
  );
  final card = FotionBlock(
    name: 'card',
    attrs: const {'title': BlockAttribute(''), 'meta': BlockAttribute(null, type: BlockAttributeType.json)},
    renderText: (attributes) => attributes['title'] as String,
    markdownSerialize: (node, helpers) => '> card: ${node.attrs['title']}',
  );
  final section = FotionBlock(name: 'section', content: BlockContent.blocks, attrs: const {'label': BlockAttribute('A')});
  final line = FotionBlock(name: 'line', content: BlockContent.inline, attrs: const {'role': BlockAttribute('doctor')}, htmlTag: 'p');
  final blocks = [chip, card, section, line];

  final richDocument = <String, Object?>{
    'type': 'doc',
    'content': [
      {
        'type': 'paragraph',
        'content': [
          {'type': 'text', 'text': 'Take '},
          {
            'type': 'chip',
            'attrs': {
              'entryId': '42',
              'status': 'confirmed',
              'count': 3,
              'slots': [
                {'time': '08:00', 'amount': '1'},
              ],
              'verified': true,
            },
          },
        ],
      },
      {
        'type': 'card',
        'attrs': {
          'title': 'Card',
          'meta': {'width': 10, 'kind': 'NOTE'},
        },
      },
      {
        'type': 'section',
        'attrs': {'label': 'B'},
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'inside'},
            ],
          },
        ],
      },
      {
        'type': 'line',
        'attrs': {'role': 'guest'},
        'content': [
          {'type': 'text', 'text': 'said'},
        ],
      },
      {'type': 'paragraph'},
    ],
  };

  group('FotionBlock', () {
    test('rejects invalid names and inline blocks with block content', () {
      expect(() => FotionBlock(name: 'Bad-name'), throwsArgumentError);
      expect(() => FotionBlock(name: 'broken', kind: BlockKind.inline, content: BlockContent.blocks), throwsArgumentError);
    });

    test('resolves defaults for behaviour flags', () {
      expect(card.kind, BlockKind.block);
      expect(card.content, BlockContent.none);
      expect(card.placement, BlockPlacement.flow);
      expect(card.sticky, BlockSticky.none);
      expect(card.locked, isFalse);
      expect(card.draggable, isTrue);
      expect(card.selectable, isTrue);
      expect(chip.draggable, isFalse);
      expect(FotionBlock(name: 'locked', locked: true, draggable: true).draggable, isFalse);
      final inlinePinned = FotionBlock(name: 'inlinePinned', kind: BlockKind.inline, placement: BlockPlacement.pinnedEnd, sticky: BlockSticky.bottom);
      expect(inlinePinned.placement, BlockPlacement.flow);
      expect(inlinePinned.sticky, BlockSticky.none);
    });

    test('round-trips attributes through JSON', () {
      final editor = TestEditor.create(blocks: blocks, content: richDocument);
      expect(TestEditor.stripIds(editor.getJson()), equals(richDocument));
    });

    test('round-trips typed attributes through HTML', () {
      final editor = TestEditor.create(blocks: blocks, content: richDocument);
      final html = editor.getHtml();
      expect(html, contains('data-entry-id="42"'));
      expect(html, contains('data-slots="[{&quot;time&quot;:&quot;08:00&quot;,&quot;amount&quot;:&quot;1&quot;}]"'));
      final copy = TestEditor.create(blocks: blocks, content: html);
      expect(TestEditor.stripIds(copy.getJson()), equals(richDocument));
    });

    test('encodes and decodes attribute types', () {
      expect(BlockAttribute.encode('x', BlockAttributeType.string), 'x');
      expect(BlockAttribute.encode(3, BlockAttributeType.number), '3');
      expect(BlockAttribute.encode({'a': 1}, BlockAttributeType.json), '{"a":1}');
      expect(BlockAttribute.encode(null, BlockAttributeType.json), isNull);
      expect(const BlockAttribute(false).decode('true'), true);
      expect(const BlockAttribute(0).decode('12'), 12);
      expect(const BlockAttribute(0).decode('abc'), 0);
      expect(const BlockAttribute('').decode('123'), '123');
      expect(const BlockAttribute('fallback').decode(null), 'fallback');
      expect(const BlockAttribute(null).decode('{broken'), '{broken');
    });

    test('uses renderText for plain text and markdown hooks', () {
      final editor = TestEditor.create(blocks: blocks, content: richDocument);
      expect(editor.getText(), contains('Take [42]'));
      expect(editor.getText(), contains('Card'));
      expect(editor.getRawMarkdown(), contains('> card: Card'));
    });

    test('round-trips attributes through Yjs between two editors', () {
      final pair = TestEditor.collaborativePair(blocks: blocks);
      pair.left.setContent(richDocument);
      expect(TestEditor.stripIds(pair.right.getJson()), TestEditor.stripIds(pair.left.getJson()));
      expect(((pair.right.getJson()['content'] as List)[1] as Map)['attrs']['meta'], {'width': 10, 'kind': 'NOTE'});
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });

    test('keeps block ids stable across Yjs encoding', () {
      final pair = TestEditor.collaborativePair(blocks: blocks);
      pair.left.setContent(TestEditor.paragraphs(['a', 'b']));
      final ids = [for (final node in pair.left.getJson()['content'] as List) (node as Map)['attrs']?['id']];
      expect(ids.every((id) => id is String), isTrue);
      expect([for (final node in pair.right.getJson()['content'] as List) (node as Map)['attrs']?['id']], ids);
      final restored = Doc();
      YUpdate.applyUpdate(restored, YUpdate.encodeStateAsUpdate(pair.first.document));
      expect(restored.getXmlFragment('test').length, 2);
      pair.disconnect();
      pair.left.destroy();
      pair.right.destroy();
    });

    test('localizes slash titles', () {
      expect(const LocalizedText('Poll').resolve('pl'), 'Poll');
      expect(const LocalizedText.translated({'en': 'Poll', 'pl': 'Ankieta'}).resolve('pl'), 'Ankieta');
      expect(const LocalizedText.translated({'en': 'Poll'}).resolve('de'), 'Poll');
      expect(const LocalizedText.translated({'pl': 'Ankieta'}).resolve('de'), 'Ankieta');
    });

    test('stops every event on an atom by default and follows the definition when given', () {
      final plain = FotionBlock(name: 'plainBadge', kind: BlockKind.inline);
      final clickable = FotionBlock(name: 'clickBadge', kind: BlockKind.inline, stopEvent: (event) => event.type == 'click');
      expect([plain.stopsEvent(const BlockEvent('mousedown')), plain.stopsEvent(const BlockEvent('click'))], [true, true]);
      expect([clickable.stopsEvent(const BlockEvent('mousedown')), clickable.stopsEvent(const BlockEvent('click'))], [false, true]);
    });
  });
}
