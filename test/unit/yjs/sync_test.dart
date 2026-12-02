import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

void main() {
  Map<String, Object?> treeOf(Doc document) => YjsFixtures.treeOf(document.getXmlFragment('doc'));

  YXmlText seed(Doc document, String content) {
    final fragment = document.getXmlFragment('doc');
    final paragraph = YXmlElement('paragraph');
    final text = YXmlText(content);
    paragraph.insert(0, [text]);
    fragment.insert(0, [paragraph]);
    return text;
  }

  YXmlText firstText(Doc document) =>
      (document.getXmlFragment('doc').get(0) as YXmlElement).get(0) as YXmlText;

  group('sync', () {
    test('live update exchange converges concurrent inserts at the same position', () {
      final first = Doc(clientID: 10);
      final second = Doc(clientID: 20);
      seed(first, 'hello');
      YjsFixtures.sync(first, second);
      final queueToSecond = <Uint8List>[];
      final queueToFirst = <Uint8List>[];
      first.onUpdate.add((event) {
        if (event.origin != 'remote') {
          queueToSecond.add(event.update);
        }
      });
      second.onUpdate.add((event) {
        if (event.origin != 'remote') {
          queueToFirst.add(event.update);
        }
      });
      firstText(first).insert(5, ' first');
      firstText(second).insert(5, ' second');
      firstText(first).delete(0, 1);
      firstText(second).insert(0, 'H');
      for (final update in queueToSecond) {
        YUpdate.applyUpdate(second, update, 'remote');
      }
      for (final update in queueToFirst) {
        YUpdate.applyUpdate(first, update, 'remote');
      }
      expect(firstText(first).toString(), firstText(second).toString());
      expect(firstText(first).toString(), 'Hello first second');
      expect(YjsFixtures.stateVectorJson(first), YjsFixtures.stateVectorJson(second));
    });

    test('offline edits on both peers merge later', () {
      final first = Doc(clientID: 1);
      final second = Doc(clientID: 2);
      seed(first, 'shared text');
      YjsFixtures.sync(first, second);
      final fragmentFirst = first.getXmlFragment('doc');
      final fragmentSecond = second.getXmlFragment('doc');
      first.transact((transaction) {
        firstText(first).insert(0, 'offline ');
        final heading = YXmlElement('heading')..setAttribute('level', 1);
        heading.insert(0, [YXmlText('Title')]);
        fragmentFirst.insert(0, [heading]);
      });
      second.transact((transaction) {
        firstText(second).delete(0, 7);
        firstText(second).format(0, 4, {'bold': true});
        final rule = YXmlElement('horizontalRule');
        fragmentSecond.push([rule]);
      });
      YjsFixtures.sync(first, second);
      YjsFixtures.sync(second, first);
      expect(YjsFixtures.sameJson(treeOf(first), treeOf(second)), isTrue);
      expect(fragmentFirst.length, 3);
      final text = (fragmentFirst.get(1) as YXmlElement).get(0) as YXmlText;
      expect(text.toDelta(), [
        {'insert': 'offline '},
        {'insert': 'text', 'attributes': {'bold': true}},
      ]);
    });

    test('out-of-order delivery is buffered as pending and converges', () {
      final source = Doc(clientID: 3);
      final updates = <Uint8List>[];
      source.onUpdate.add((event) => updates.add(event.update));
      final text = seed(source, 'abc');
      text.insert(3, 'def');
      text.delete(1, 2);
      text.format(0, 2, {'italic': true});
      final element = YXmlElement('paragraph');
      element.insert(0, [YXmlText('second')]);
      source.getXmlFragment('doc').push([element]);
      element.setAttribute('id', 'x');
      source.getXmlFragment('doc').delete(0, 1);
      final random = Random(7);
      for (var round = 0; round < 10; round++) {
        final shuffled = List.of(updates)..shuffle(random);
        final target = Doc(clientID: 100 + round);
        for (final update in shuffled) {
          YUpdate.applyUpdate(target, update);
        }
        expect(target.store.pendingStructs, isNull);
        expect(target.store.pendingDeleteSet, isNull);
        expect(YjsFixtures.sameJson(treeOf(target), treeOf(source)), isTrue);
      }
    });

    test('deleting an element removes its subtree on the remote peer', () {
      final first = Doc(clientID: 1);
      final second = Doc(clientID: 2);
      seed(first, 'inner');
      YjsFixtures.sync(first, second);
      firstText(second).insert(0, 'remote ');
      first.getXmlFragment('doc').delete(0, 1);
      YjsFixtures.sync(first, second);
      YjsFixtures.sync(second, first);
      expect(first.getXmlFragment('doc').length, 0);
      expect(second.getXmlFragment('doc').length, 0);
      expect(YUpdate.encodeStateVector(first), YUpdate.encodeStateVector(second));
    });

    test('random concurrent editing of three peers converges', () {
      final random = Random(42);
      final editor = RandomEditor(random);
      final peers = [Doc(clientID: 1), Doc(clientID: 2), Doc(clientID: 3)];
      seed(peers.first, 'start');
      for (final peer in peers.skip(1)) {
        YjsFixtures.sync(peers.first, peer);
      }
      for (var round = 0; round < 60; round++) {
        for (final peer in peers) {
          for (var operation = 0; operation < 1 + random.nextInt(3); operation++) {
            editor.edit(peer);
          }
        }
        if (random.nextInt(3) == 0) {
          final from = peers[random.nextInt(peers.length)];
          final to = peers[random.nextInt(peers.length)];
          if (from != to) {
            YjsFixtures.sync(from, to);
          }
        }
      }
      for (final from in peers) {
        for (final to in peers) {
          if (from != to) {
            YjsFixtures.sync(from, to);
          }
        }
      }
      for (final peer in peers.skip(1)) {
        expect(YjsFixtures.sameJson(treeOf(peer), treeOf(peers.first)), isTrue);
        expect(YjsFixtures.stateVectorJson(peer), YjsFixtures.stateVectorJson(peers.first));
        peer.store.integrityCheck();
      }
    });

    test('remote transactions are not local and keep the origin', () {
      final first = Doc(clientID: 1);
      final second = Doc(clientID: 2);
      final transactions = <Transaction>[];
      second.onAfterTransaction.add(transactions.add);
      seed(first, 'x');
      YUpdate.applyUpdate(second, YUpdate.encodeStateAsUpdate(first), 'provider');
      expect(transactions.single.local, isFalse);
      expect(transactions.single.origin, 'provider');
    });
  });

  group('map and array', () {
    test('concurrent map writes resolve identically', () {
      final first = Doc(clientID: 1);
      final second = Doc(clientID: 2);
      first.getMap('map').set('key', 'first');
      second.getMap('map').set('key', 'second');
      second.getArray('array').insert(0, [1, 2, 3]);
      first.getArray('array').insert(0, ['a']);
      YjsFixtures.sync(first, second);
      YjsFixtures.sync(second, first);
      expect(first.getMap('map').get('key'), second.getMap('map').get('key'));
      expect(first.getMap('map').get('key'), 'second');
      expect(first.getArray('array').toArray(), second.getArray('array').toArray());
      expect(first.getArray('array').toArray(), ['a', 1, 2, 3]);
    });

    test('map event reports keys and array event reports delta', () {
      final document = Doc(clientID: 1);
      final map = document.getMap('map');
      final array = document.getArray('array');
      map.set('kept', 1);
      array.insert(0, [1, 2, 3]);
      final mapEvents = <YEvent>[];
      final arrayEvents = <YEvent>[];
      map.observe((event, transaction) => mapEvents.add(event..keys));
      array.observe((event, transaction) => arrayEvents.add(event..delta));
      document.transact((transaction) {
        map.set('kept', 2);
        map.set('added', true);
        array.delete(1, 1);
        array.insert(2, ['x']);
      });
      final keys = mapEvents.single.keys;
      expect(keys['kept']!.action, YKeyChangeAction.update);
      expect(keys['kept']!.oldValue, 1);
      expect(keys['added']!.action, YKeyChangeAction.add);
      expect(arrayEvents.single.delta, [
        {'retain': 1},
        {'delete': 1},
        {'retain': 1},
        {'insert': ['x']},
      ]);
    });
  });
}
