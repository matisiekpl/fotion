import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

class ManualClock {
  int now = 1000;

  int read() => now;
}

class BindingOrigin {}

void main() {
  YXmlText setupParagraph(Doc document) {
    final fragment = document.getXmlFragment('doc');
    document.transact((transaction) {
      fragment.insert(0, [
        YXmlElement('paragraph')..insert(0, [YXmlText()]),
      ]);
    }, 'setup');
    return (fragment.get(0) as YXmlElement).get(0) as YXmlText;
  }

  group('UndoManager', () {
    test('tracks only tracked origins and undoes local changes while keeping remote edits', () {
      final local = Doc(clientID: 1);
      final remote = Doc(clientID: 2);
      final fragment = local.getXmlFragment('doc');
      final undoManager = UndoManager(fragment, trackedOrigins: {'local'});
      final text = setupParagraph(local);
      expect(undoManager.canUndo(), isFalse);
      local.transact((transaction) => text.insert(0, 'abc'), 'local');
      YjsFixtures.sync(local, remote);
      undoManager.undo();
      final remoteText = (remote.getXmlFragment('doc').get(0) as YXmlElement).get(0) as YXmlText;
      remoteText.insert(1, 'X');
      YjsFixtures.sync(local, remote);
      YjsFixtures.sync(remote, local);
      expect(text.toString(), 'X');
      expect(remoteText.toString(), 'X');
      undoManager.redo();
      YjsFixtures.sync(local, remote);
      expect(text.toString(), 'aXbc');
      expect(remoteText.toString(), 'aXbc');
      undoManager.undo();
      expect(text.toString(), 'X');
    });

    test('an undone local edit stays undone after a later remote edit in the same text', () {
      final local = Doc(clientID: 1);
      final remote = Doc(clientID: 2);
      final undoManager = UndoManager(local.getXmlFragment('doc'), trackedOrigins: {'local'});
      final text = setupParagraph(local);
      YjsFixtures.sync(local, remote);
      local.transact((transaction) => text.insert(0, 'local '), 'local');
      undoManager.undo();
      YjsFixtures.sync(local, remote);
      final remoteText = (remote.getXmlFragment('doc').get(0) as YXmlElement).get(0) as YXmlText;
      remoteText.insert(0, 'remote');
      YjsFixtures.sync(remote, local);
      expect(text.toString(), 'remote');
      expect(undoManager.canUndo(), isFalse);
      expect(undoManager.canRedo(), isTrue);
      undoManager.undo();
      expect(text.toString(), 'remote');
    });

    test('remote changes never enter the undo stack', () {
      final local = Doc(clientID: 1);
      final remote = Doc(clientID: 2);
      final undoManager = UndoManager(local.getXmlFragment('doc'), trackedOrigins: {'local'});
      remote.getXmlFragment('doc').insert(0, [YXmlElement('paragraph')]);
      YjsFixtures.sync(remote, local);
      expect(undoManager.canUndo(), isFalse);
      expect(undoManager.undo(), isNull);
      expect(local.getXmlFragment('doc').length, 1);
    });

    test('groups changes within captureTimeout and splits after the timeout or stopCapturing', () {
      final clock = ManualClock();
      final document = Doc(clientID: 1);
      final undoManager = UndoManager(
        document.getXmlFragment('doc'),
        trackedOrigins: {'local'},
        clock: clock.read,
      );
      final text = setupParagraph(document);
      document.transact((transaction) => text.insert(0, 'a'), 'local');
      clock.now += 100;
      document.transact((transaction) => text.insert(1, 'b'), 'local');
      clock.now += 499;
      document.transact((transaction) => text.insert(2, 'c'), 'local');
      clock.now += 500;
      document.transact((transaction) => text.insert(3, 'd'), 'local');
      clock.now += 10;
      undoManager.stopCapturing();
      document.transact((transaction) => text.insert(4, 'e'), 'local');
      expect(undoManager.undoStack.length, 3);
      undoManager.undo();
      expect(text.toString(), 'abcd');
      undoManager.undo();
      expect(text.toString(), 'abc');
      undoManager.undo();
      expect(text.toString(), '');
      expect(undoManager.canUndo(), isFalse);
      undoManager.redo();
      expect(text.toString(), 'abc');
      undoManager.redo();
      undoManager.redo();
      expect(text.toString(), 'abcde');
      expect(undoManager.canRedo(), isFalse);
    });

    test('a new local change clears the redo stack', () {
      final document = Doc(clientID: 1);
      final undoManager = UndoManager(document.getXmlFragment('doc'), trackedOrigins: {'local'});
      final text = setupParagraph(document);
      document.transact((transaction) => text.insert(0, 'one'), 'local');
      undoManager.undo();
      expect(undoManager.canRedo(), isTrue);
      document.transact((transaction) => text.insert(0, 'two'), 'local');
      expect(undoManager.canRedo(), isFalse);
    });

    test('restores deleted elements with attributes and content, and formatting changes', () {
      final document = Doc(clientID: 3);
      final fragment = document.getXmlFragment('doc');
      final undoManager = UndoManager(fragment, trackedOrigins: {'local'});
      document.transact((transaction) {
        final paragraph = YXmlElement('paragraph')..setAttribute('id', 1);
        paragraph.insert(0, [YXmlText('keep me')]);
        fragment.insert(0, [paragraph]);
      }, 'local');
      undoManager.stopCapturing();
      document.transact((transaction) => fragment.delete(0, 1), 'local');
      expect(fragment.toString(), '');
      undoManager.undo();
      expect(fragment.toString(), '<paragraph id="1">keep me</paragraph>');
      undoManager.stopCapturing();
      final text = (fragment.get(0) as YXmlElement).get(0) as YXmlText;
      document.transact((transaction) => text.format(0, 4, {'bold': true}), 'local');
      expect(text.toDelta().first, {'insert': 'keep', 'attributes': {'bold': true}});
      undoManager.undo();
      expect(text.toDelta(), [
        {'insert': 'keep me'},
      ]);
      undoManager.undo();
      expect(fragment.toString(), '');
      expect(undoManager.canUndo(), isFalse);
    });

    test('emits stack item events with meta and tracks origins by type', () {
      final document = Doc(clientID: 1);
      final origin = BindingOrigin();
      final undoManager = UndoManager(document.getXmlFragment('doc'), trackedOrigins: {BindingOrigin});
      final text = setupParagraph(document);
      final added = <StackItemEvent>[];
      final popped = <StackItemEvent>[];
      undoManager.onStackItemAdded.add((event) {
        event.stackItem.meta['cursor'] = 42;
        added.add(event);
      });
      undoManager.onStackItemPopped.add(popped.add);
      document.transact((transaction) => text.insert(0, 'typed'), origin);
      expect(added.single.type, UndoStackType.undo);
      expect(added.single.origin, origin);
      expect(added.single.changedParentTypes.containsKey(text), isTrue);
      undoManager.undo();
      expect(popped.single.type, UndoStackType.undo);
      expect(popped.single.stackItem.meta['cursor'], 42);
      expect(popped.single.origin, undoManager);
      expect(added.last.type, UndoStackType.redo);
      undoManager.redo();
      expect(popped.last.type, UndoStackType.redo);
      expect(text.toString(), 'typed');
      undoManager.destroy();
      document.transact((transaction) => text.insert(0, 'x'), origin);
      expect(undoManager.undoStack.length, 1);
    });

    test('undo of map changes in scope', () {
      final document = Doc(clientID: 1);
      final map = document.getMap('map');
      final undoManager = UndoManager(map);
      map.set('key', 'first');
      undoManager.stopCapturing();
      map.set('key', 'second');
      undoManager.undo();
      expect(map.get('key'), 'first');
      undoManager.undo();
      expect(map.has('key'), isFalse);
      undoManager.redo();
      undoManager.redo();
      expect(map.get('key'), 'second');
    });
  });
}
