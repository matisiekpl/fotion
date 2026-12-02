import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

void main() {
  group('RelativePosition', () {
    test('survives local and remote edits before and after the position', () {
      final local = Doc(clientID: 1);
      final remote = Doc(clientID: 2);
      final fragment = local.getXmlFragment('doc');
      final text = YXmlText('hello world');
      fragment.insert(0, [YXmlElement('paragraph')..insert(0, [text])]);
      YjsFixtures.sync(local, remote);
      final anchor = RelativePosition.createRelativePositionFromTypeIndex(text, 6);
      final end = RelativePosition.createRelativePositionFromTypeIndex(text, 11, -1);
      final remoteText = (remote.getXmlFragment('doc').get(0) as YXmlElement).get(0) as YXmlText;
      remoteText.insert(0, '>> ');
      text.insert(11, '!');
      text.delete(0, 2);
      YjsFixtures.sync(remote, local);
      YjsFixtures.sync(local, remote);
      expect(text.toString(), '>> llo world!');
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(anchor, local)!.index, 7);
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(end, local)!.index, 12);
      final transported = RelativePosition.fromJson(
        (YJson.parse(YJson.stringify(anchor.toJson())) as Map).cast<String, Object?>(),
      );
      final resolved = RelativePosition.createAbsolutePositionFromRelativePosition(transported, remote)!;
      expect(resolved.index, 7);
      expect(identical(resolved.type, remoteText), isTrue);
    });

    test('position inside deleted content collapses to the deletion point', () {
      final document = Doc(clientID: 1);
      final text = document.getText('text');
      text.insert(0, 'abcdef');
      final position = RelativePosition.createRelativePositionFromTypeIndex(text, 3);
      text.delete(2, 3);
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(position, document)!.index, 2);
    });

    test('positions at the end follow the association', () {
      final document = Doc(clientID: 1);
      final fragment = document.getXmlFragment('doc');
      fragment.insert(0, [YXmlElement('paragraph')]);
      final after = RelativePosition.createRelativePositionFromTypeIndex(fragment, 1);
      final before = RelativePosition.createRelativePositionFromTypeIndex(fragment, 1, -1);
      expect(after.toJson(), {'tname': 'doc', 'assoc': 0});
      fragment.push([YXmlElement('heading')]);
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(after, document)!.index, 2);
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(before, document)!.index, 1);
    });

    test('binary encoding round trips', () {
      final document = Doc(clientID: 77);
      final text = document.getText('text');
      text.insert(0, 'xyz');
      final position = RelativePosition.createRelativePositionFromTypeIndex(text, 1, -1);
      final decoded = RelativePosition.decode(position.encode());
      expect(ID.compare(decoded.item, position.item), isTrue);
      expect(decoded.assoc, -1);
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(decoded, document)!.index, 1);
    });

    test('unknown items resolve to null until the update arrives', () {
      final source = Doc(clientID: 1);
      source.getText('text').insert(0, 'abc');
      final position = RelativePosition.createRelativePositionFromTypeIndex(source.getText('text'), 1);
      final target = Doc(clientID: 2);
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(position, target), isNull);
      YjsFixtures.sync(source, target);
      expect(RelativePosition.createAbsolutePositionFromRelativePosition(position, target)!.index, 1);
    });
  });
}
