import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

void main() {
  Map<String, Object?>? attributesOf(Map<String, Object?> operation) =>
      (operation['attributes'] as Map?)?.cast<String, Object?>();

  void applyOperation(YXmlText text, Map<String, Object?> operation) {
    switch (operation['op']) {
      case 'insert':
        text.insert(operation['index'] as int, operation['text'] as String, attributesOf(operation));
      case 'format':
        text.format(operation['index'] as int, operation['length'] as int, attributesOf(operation)!);
      case 'delete':
        text.delete(operation['index'] as int, operation['length'] as int);
      case 'insertEmbed':
        text.insertEmbed(operation['index'] as int, operation['embed'] as Object, attributesOf(operation));
      case 'applyDelta':
        text.applyDelta([for (final entry in operation['delta'] as List) (entry as Map).cast<String, Object?>()]);
      case 'setAttribute':
        text.setAttribute(operation['key'] as String, operation['value']);
      case 'removeAttribute':
        text.removeAttribute(operation['key'] as String);
    }
  }

  YXmlText paragraphText(Doc document) {
    final fragment = document.getXmlFragment('doc');
    final paragraph = YXmlElement('paragraph');
    final text = YXmlText();
    paragraph.insert(0, [text]);
    fragment.insert(0, [paragraph]);
    return text;
  }

  group('text', () {
    test('replaying JS text operations yields identical deltas, events and bytes', () {
      final steps = (YjsFixtures.json('text_operations.json') as List).cast<Map<String, Object?>>();
      final document = Doc(clientID: 11);
      final text = paragraphText(document);
      var events = <Map<String, Object?>>[];
      document.getXmlFragment('doc').observeDeep((deepEvents, transaction) {
        events = [
          for (final event in deepEvents)
            {
              'path': event.path,
              'delta': YjsFixtures.plain(event.delta),
              'keys': [
                for (final entry in event.keys.entries)
                  {'key': entry.key, 'action': entry.value.action.name, 'oldValue': YjsFixtures.plain(entry.value.oldValue)},
              ],
            },
        ];
      });
      for (final step in steps) {
        final operation = (step['operation'] as Map).cast<String, Object?>();
        events = [];
        applyOperation(text, operation);
        final reason = YJson.stringify(operation);
        expect(YjsFixtures.sameJson(YjsFixtures.plain(text.toDelta()), step['delta']), isTrue,
            reason: '$reason\n${YJson.stringify(text.toDelta())}');
        expect(text.length, step['length'], reason: reason);
        expect(text.toString(), step['string'], reason: reason);
        expect(YjsFixtures.sameJson(events, step['events']), isTrue, reason: '$reason\n${YJson.stringify(events)}');
      }
      expect(YUpdate.encodeStateAsUpdate(document), YjsFixtures.bytes('text_operations.bin'));
    });

    test('length uses UTF-16 code units like JS', () {
      final document = Doc(clientID: 1);
      final text = document.getText('text');
      text.insert(0, 'a😀b');
      expect(text.length, 4);
      text.delete(1, 2);
      expect(text.toString(), 'ab');
    });

    test('insert without attributes inherits formatting at the position', () {
      final document = Doc(clientID: 1);
      final text = paragraphText(document);
      text.insert(0, 'bold', {'bold': true});
      text.insert(4, '!');
      text.insert(5, ' plain', {});
      expect(text.toDelta(), [
        {'insert': 'bold!', 'attributes': {'bold': true}},
        {'insert': ' plain'},
      ]);
    });

    test('applyDelta builds formatted content and embeds', () {
      final document = Doc(clientID: 1);
      final text = paragraphText(document);
      text.applyDelta([
        {'insert': 'Link', 'attributes': {'link': {'href': 'https://x.dev', 'title': 'X'}}},
        {'insert': ' and '},
        {'insert': {'image': 'a.png'}},
      ]);
      expect(text.toDelta(), [
        {'insert': 'Link', 'attributes': {'link': {'href': 'https://x.dev', 'title': 'X'}}},
        {'insert': ' and '},
        {'insert': {'image': 'a.png'}},
      ]);
      expect(text.length, 10);
    });

    test('prelim elements and text integrate with attributes and content', () {
      final document = Doc(clientID: 1);
      final fragment = document.getXmlFragment('doc');
      final element = YXmlElement('heading')..setAttribute('level', 2);
      final text = YXmlText()
        ..insert(0, 'Title')
        ..format(0, 5, {'bold': true});
      element.insert(0, [text]);
      expect(element.getAttribute('level'), 2);
      expect(element.length, 1);
      fragment.insert(0, [element]);
      expect(fragment.toString(), '<heading level="2"><bold>Title</bold></heading>');
      expect(element.prelimAttributes, isNull);
      expect(text.toDelta(), [
        {'insert': 'Title', 'attributes': {'bold': true}},
      ]);
    });

    test('observeDeep reports path, delta and attribute changes for nested types', () {
      final document = Doc(clientID: 1);
      final fragment = document.getXmlFragment('doc');
      final first = YXmlElement('paragraph')..insert(0, [YXmlText('one')]);
      final second = YXmlElement('paragraph')..insert(0, [YXmlText('two')]);
      fragment.insert(0, [first, second]);
      final captured = <Map<String, Object?>>[];
      Transaction? capturedTransaction;
      fragment.observeDeep((events, transaction) {
        capturedTransaction = transaction;
        for (final event in events) {
          captured.add({
            'target': event.target.runtimeType.toString(),
            'path': event.path,
            'delta': YjsFixtures.plain(event.delta),
            'attributes': event is YXmlEvent ? event.attributesChanged.toList() : null,
          });
        }
      });
      document.transact((transaction) {
        second.setAttribute('textAlign', 'center');
        (second.get(0) as YXmlText).insert(3, '!', {'bold': true});
        fragment.insert(2, [YXmlElement('horizontalRule')]);
      }, 'binding');
      expect(capturedTransaction!.origin, 'binding');
      expect(captured, [
        {
          'target': 'YXmlFragment',
          'path': <Object>[],
          'delta': [
            {'retain': 2},
            {
              'insert': [
                {'type': 'element', 'nodeName': 'horizontalRule', 'attributes': <String, Object?>{}, 'children': <Object?>[]},
              ],
            },
          ],
          'attributes': <String>[],
        },
        {
          'target': 'YXmlElement',
          'path': [1],
          'delta': <Object?>[],
          'attributes': ['textAlign'],
        },
        {
          'target': 'YXmlText',
          'path': [1, 0],
          'delta': [
            {'retain': 3},
            {'insert': '!', 'attributes': {'bold': true}},
          ],
          'attributes': null,
        },
      ]);
    });

    test('event changes cannot be computed after the handler returned', () {
      final document = Doc(clientID: 1);
      final map = document.getMap('map');
      YEvent? stored;
      map.observe((event, transaction) => stored = event);
      map.set('key', 'value');
      expect(() => stored!.keys, throwsStateError);
    });

    test('concurrent overlapping formatting resolves like JS Yjs', () {
      final first = Doc(clientID: 1);
      final second = Doc(clientID: 2);
      final text = first.getText('text');
      text.insert(0, 'abcdef');
      YjsFixtures.sync(first, second);
      text.format(0, 4, {'bold': true});
      second.getText('text').format(2, 4, {'bold': true});
      YjsFixtures.sync(first, second);
      YjsFixtures.sync(second, first);
      expect(text.toDelta(), second.getText('text').toDelta());
      expect(text.toDelta(), [
        {'insert': 'ab', 'attributes': {'bold': true}},
        {'insert': 'cd', 'attributes': {'bold': true}},
        {'insert': 'ef'},
      ]);
    });
  });
}
