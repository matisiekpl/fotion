import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

class DartFixtureWriter {
  final Directory directory = Directory('${YjsFixtures.directory}/from_dart');

  void reset() {
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
    directory.createSync(recursive: true);
  }

  void writeBinary(String name, Uint8List bytes) {
    File('${directory.path}/$name').writeAsBytesSync(bytes);
  }

  void writeJson(String name, Object? value) {
    File('${directory.path}/$name.json').writeAsStringSync(YJson.stringify(value));
  }

  Map<String, Object?> snapshot(Doc document, Map<String, String> keys) {
    final result = <String, Object?>{};
    keys.forEach((key, kind) {
      result[key] = switch (kind) {
        'fragment' => YjsFixtures.treeOf(document.getXmlFragment(key)),
        'map' => YjsFixtures.treeOf(document.getMap(key)),
        'array' => YjsFixtures.treeOf(document.getArray(key)),
        _ => YjsFixtures.treeOf(document.getText(key)),
      };
    });
    return result;
  }

  void writeDocument(String name, Doc document, Map<String, String> keys) {
    writeBinary('$name.bin', YUpdate.encodeStateAsUpdate(document));
    writeJson(name, {
      'kind': 'doc',
      'keys': keys,
      'expected': snapshot(document, keys),
      'stateVector': YjsFixtures.stateVectorJson(document),
    });
  }
}

void main() {
  final writer = DartFixtureWriter();

  Doc buildRichDocument() {
    final first = Doc(clientID: 501);
    final second = Doc(clientID: 502);
    final fragment = first.getXmlFragment('doc');
    first.transact((transaction) {
      final heading = YXmlElement('heading')
        ..setAttribute('level', 1)
        ..setAttribute('textAlign', null);
      heading.insert(0, [YXmlText('Dart heading')]);
      final paragraph = YXmlElement('paragraph')
        ..setAttribute('data', {
          'list': [1, 2.5, 'three', null],
          'nested': {'flag': false},
        })
        ..setAttribute('count', 3000000000)
        ..setAttribute('ratio', 0.1);
      final text = YXmlText();
      paragraph.insert(0, [text]);
      fragment.insert(0, [heading, paragraph]);
      text.insert(0, 'Bold and link 😀 text');
      text.format(0, 4, {'bold': true});
      text.format(9, 4, {
        'link': {'href': 'https://example.dev', 'title': 'Example'},
      });
      final list = YXmlElement('bulletList');
      final listItem = YXmlElement('listItem');
      final itemParagraph = YXmlElement('paragraph');
      itemParagraph.insert(0, [YXmlText('nested item')]);
      listItem.insert(0, [itemParagraph]);
      list.insert(0, [listItem]);
      fragment.push([list]);
    });
    YjsFixtures.sync(first, second);
    ((second.getXmlFragment('doc').get(1) as YXmlElement).get(0) as YXmlText).insert(0, 'Remote: ', {'italic': true});
    ((fragment.get(1) as YXmlElement).get(0) as YXmlText).delete(5, 4);
    fragment.insert(1, [YXmlElement('horizontalRule')]);
    second.getXmlFragment('doc').delete(0, 1);
    YjsFixtures.sync(second, first);
    YjsFixtures.sync(first, second);
    final map = first.getMap('map');
    map.set('string', 'value');
    map.set('number', 7);
    map.set('float', 1.25);
    map.set('object', {
      'a': [1, 2],
    });
    map.set('bytes', Uint8List.fromList([1, 2, 3]));
    map.set('nested', YMap({'inner': true}));
    map.set('removed', 'x');
    map.delete('removed');
    final array = first.getArray('array');
    array.insert(0, [1, 'two', null, false]);
    array.push([YArray.from(['n'])]);
    array.delete(1, 1);
    final text = first.getText('text');
    text.insert(0, 'Plain ');
    text.insert(6, 'bold', {'bold': true});
    text.insertEmbed(10, {'image': 'picture.png'});
    return first;
  }

  group('Dart to JS interoperability', () {
    setUpAll(writer.reset);

    test('writes a rich Dart document', () {
      final document = buildRichDocument();
      writer.writeDocument('rich', document, {'doc': 'fragment', 'map': 'map', 'array': 'array', 'text': 'text'});
      final reloaded = YjsFixtures.documentFrom(YUpdate.encodeStateAsUpdate(document));
      expect(YjsFixtures.sameJson(writer.snapshot(reloaded, {'doc': 'fragment'}), writer.snapshot(document, {'doc': 'fragment'})), isTrue);
    });

    test('writes incremental Dart updates', () {
      final document = Doc(clientID: 601);
      final files = <String>[];
      document.onUpdate.add((event) {
        final name = 'incremental_${files.length.toString().padLeft(3, '0')}.update';
        writer.writeBinary(name, event.update);
        files.add(name);
      });
      final fragment = document.getXmlFragment('doc');
      final paragraph = YXmlElement('paragraph');
      final text = YXmlText();
      paragraph.insert(0, [text]);
      fragment.insert(0, [paragraph]);
      for (final character in 'typing character by character'.split('')) {
        text.insert(text.length, character);
      }
      text.delete(0, 7);
      text.format(0, 9, {'bold': true});
      text.format(3, 3, {'bold': null});
      paragraph.setAttribute('id', 'p1');
      fragment.insert(1, [YXmlElement('paragraph')..insert(0, [YXmlText('more')])]);
      fragment.delete(1, 1);
      writer.writeJson('incremental', {
        'kind': 'updates',
        'files': files,
        'keys': {'doc': 'fragment'},
        'expected': writer.snapshot(document, {'doc': 'fragment'}),
        'stateVector': YjsFixtures.stateVectorJson(document),
      });
      expect(files.length, greaterThan(30));
    });

    test('writes a randomly edited and merged Dart document', () {
      final random = Random(1234);
      final editor = RandomEditor(random);
      final peers = [Doc(clientID: 701), Doc(clientID: 702)];
      final paragraph = YXmlElement('paragraph')..insert(0, [YXmlText('seed')]);
      peers.first.getXmlFragment('doc').insert(0, [paragraph]);
      YjsFixtures.sync(peers.first, peers.last);
      for (var round = 0; round < 80; round++) {
        editor.edit(peers[random.nextInt(2)]);
        if (random.nextInt(5) == 0) {
          YjsFixtures.sync(peers.first, peers.last);
          YjsFixtures.sync(peers.last, peers.first);
        }
      }
      YjsFixtures.sync(peers.first, peers.last);
      YjsFixtures.sync(peers.last, peers.first);
      writer.writeDocument('fuzz', peers.first, {'doc': 'fragment'});
    });

    test('writes a Dart awareness update', () {
      final awareness = Awareness(Doc(clientID: 801), startTimer: false);
      awareness.setLocalState({
        'user': {'name': 'Dart', 'color': '#00ff00'},
        'cursor': null,
      });
      awareness.setLocalStateField('typing', false);
      writer.writeBinary('awareness.bin', awareness.encodeAwarenessUpdate([801]));
      writer.writeJson('awareness', {
        'kind': 'awareness',
        'clientID': 801,
        'clock': awareness.meta[801]!.clock,
        'state': awareness.getLocalState(),
      });
      awareness.destroy();
    });

    test('writes Dart relative positions', () {
      final document = Doc(clientID: 901);
      final fragment = document.getXmlFragment('doc');
      final text = YXmlText('0123456789');
      fragment.insert(0, [YXmlElement('paragraph')..insert(0, [text])]);
      final requests = [(text, 3, 0), (text, 10, -1), (text, 0, 0), (fragment, 1, 0)];
      final positions = [
        for (final (type, index, assoc) in requests)
          RelativePosition.createRelativePositionFromTypeIndex(type, index, assoc),
      ];
      text.insert(0, 'abc');
      text.delete(8, 1);
      writer.writeBinary('relative.update', YUpdate.encodeStateAsUpdate(document));
      writer.writeJson('relative', {
        'kind': 'relative',
        'update': 'relative.update',
        'positions': [
          for (final position in positions)
            {
              'json': position.toJson(),
              'hex': YjsFixtures.toHex(position.encode()),
              'index': RelativePosition.createAbsolutePositionFromRelativePosition(position, document)!.index,
            },
        ],
      });
    });

    test('JS verifies every Dart fixture', () async {
      final result = await Process.run('node', ['tool/yjs_fixtures.mjs', 'verify']);
      final output = '${result.stdout}${result.stderr}';
      expect(output, isNot(contains('FAIL')), reason: output);
      expect(output, contains('OK   rich'));
      expect(output, contains('OK   incremental'));
      expect(output, contains('OK   fuzz'));
      expect(output, contains('OK   awareness'));
      expect(output, contains('OK   relative'));
      expect(result.exitCode, 0, reason: output);
    }, skip: Process.runSync('which', ['node']).exitCode != 0 || !Directory('${Platform.environment['VOTION_PATH'] ?? '${Platform.environment['HOME']}/repos/votion'}/node_modules/yjs').existsSync() ? 'node or votion node_modules are not installed' : false);
  });
}
