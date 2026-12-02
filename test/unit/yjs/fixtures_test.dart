import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

void main() {
  final collab = YjsFixtures.json('collab.json') as Map<String, Object?>;

  List<Uint8List> collabUpdates() {
    final files = Directory('${YjsFixtures.directory}/collab_updates').listSync().whereType<File>().toList()
      ..sort((first, second) => first.path.compareTo(second.path));
    return [for (final file in files) file.readAsBytesSync()];
  }

  group('JS fixtures', () {
    test('collaborative XmlFragment decodes to the same structure', () {
      final document = YjsFixtures.documentFrom(YjsFixtures.bytes('collab.bin'));
      final fragment = document.getXmlFragment('doc');
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(fragment), collab['tree']), isTrue);
      expect(fragment.toString(), collab['string']);
      expect(YjsFixtures.stateVectorJson(document), collab['stateVector']);
      expect(document.store.pendingStructs, isNull);
      expect(document.store.pendingDeleteSet, isNull);
      document.store.integrityCheck();
    });

    test('re-encoding a JS document is byte-identical', () {
      final update = YjsFixtures.bytes('collab.bin');
      final document = YjsFixtures.documentFrom(update);
      expect(YUpdate.encodeStateAsUpdate(document), update);
      expect(YUpdate.encodeStateVector(document), YjsFixtures.bytes('collab_state_vector.bin'));
    });

    test('second JS peer state converges to the same structure', () {
      final document = YjsFixtures.documentFrom(YjsFixtures.bytes('collab_second.bin'));
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(document.getXmlFragment('doc')), collab['tree']), isTrue);
    });

    test('checkpoint plus diff update produces the final structure', () {
      final document = YjsFixtures.documentFrom(YjsFixtures.bytes('collab_checkpoint.bin'));
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(document.getXmlFragment('doc')), collab['checkpointTree']), isTrue);
      YUpdate.applyUpdate(document, YjsFixtures.bytes('collab_diff.bin'));
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(document.getXmlFragment('doc')), collab['tree']), isTrue);
    });

    test('diff against JS state vector matches JS diff', () {
      final document = YjsFixtures.documentFrom(YjsFixtures.bytes('collab.bin'));
      final checkpoint = YjsFixtures.documentFrom(YjsFixtures.bytes('collab_checkpoint.bin'));
      final diff = YUpdate.encodeStateAsUpdate(document, YUpdate.encodeStateVector(checkpoint));
      expect(diff, YjsFixtures.bytes('collab_diff.bin'));
    });

    test('incremental JS updates applied in order converge', () {
      final document = Doc();
      for (final update in collabUpdates()) {
        YUpdate.applyUpdate(document, update);
      }
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(document.getXmlFragment('doc')), collab['tree']), isTrue);
    });

    test('incremental JS updates applied in reverse order wait in pending and converge', () {
      final document = Doc();
      final updates = collabUpdates().reversed.toList();
      for (var index = 0; index < updates.length; index++) {
        YUpdate.applyUpdate(document, updates[index]);
        if (index < updates.length - 1) {
          expect(document.store.pendingStructs != null || document.store.pendingDeleteSet != null, isTrue);
        }
      }
      expect(document.store.pendingStructs, isNull);
      expect(document.store.pendingDeleteSet, isNull);
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(document.getXmlFragment('doc')), collab['tree']), isTrue);
    });

    test('pending structs are kept in encodeStateAsUpdate', () {
      final updates = collabUpdates();
      final partial = Doc();
      YUpdate.applyUpdate(partial, updates.last);
      final forwarded = YUpdate.encodeStateAsUpdate(partial);
      final complete = Doc();
      for (final update in updates.take(updates.length - 1)) {
        YUpdate.applyUpdate(complete, update);
      }
      YUpdate.applyUpdate(complete, forwarded);
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(complete.getXmlFragment('doc')), collab['tree']), isTrue);
    });

    test('merged JS updates apply like the originals', () {
      final merged = YUpdate.mergeUpdates(collabUpdates());
      final document = YjsFixtures.documentFrom(merged);
      expect(YjsFixtures.sameJson(YjsFixtures.treeOf(document.getXmlFragment('doc')), collab['tree']), isTrue);
      expect(YUpdate.encodeStateVectorFromUpdate(merged), YjsFixtures.bytes('collab_state_vector.bin'));
    });

    test('map, array and text decode to the same values', () {
      final expected = YjsFixtures.json('map_array.json') as Map<String, Object?>;
      final document = YjsFixtures.documentFrom(YjsFixtures.bytes('map_array.bin'));
      final snapshot = {
        'map': YjsFixtures.treeOf(document.getMap('map')),
        'array': YjsFixtures.treeOf(document.getArray('array')),
        'text': YjsFixtures.treeOf(document.getText('text')),
      };
      expect(YjsFixtures.sameJson(snapshot, expected['snapshot']), isTrue, reason: YJson.stringify(snapshot));
      expect(YjsFixtures.sameJson(YjsFixtures.plain(document.getMap('map').toJson()), expected['mapJson']), isTrue);
      expect(YjsFixtures.sameJson(YjsFixtures.plain(document.getArray('array').toJson()), expected['arrayJson']), isTrue);
      expect(document.getText('text').toString(), expected['textString']);
      expect(YUpdate.encodeStateAsUpdate(document), YjsFixtures.bytes('map_array.bin'));
    });

    test('relative positions match JS JSON, binary and resolution', () {
      final entries = (YjsFixtures.json('relative.json') as List).cast<Map<String, Object?>>();
      final before = YjsFixtures.documentFrom(YjsFixtures.bytes('relative_before.bin'));
      final fragment = before.getXmlFragment('doc');
      final text = (fragment.get(0) as YXmlElement).get(0) as YXmlText;
      final after = YjsFixtures.documentFrom(YjsFixtures.bytes('relative_after.bin'));
      for (final entry in entries) {
        final AbstractType type = entry['target'] == 'text' ? text : fragment;
        final position = RelativePosition.createRelativePositionFromTypeIndex(
          type,
          entry['index'] as int,
          entry['assoc'] as int,
        );
        expect(YjsFixtures.sameJson(position.toJson(), entry['json']), isTrue, reason: '${position.toJson()}');
        expect(YjsFixtures.toHex(position.encode()), entry['hex']);
        final fromJson = RelativePosition.fromJson((entry['json'] as Map).cast<String, Object?>());
        final fromBinary = RelativePosition.decode(YjsFixtures.fromHex(entry['hex'] as String));
        expect(ID.compare(fromJson.item, fromBinary.item), isTrue);
        final absolute = RelativePosition.createAbsolutePositionFromRelativePosition(fromJson, after);
        expect(absolute?.index, entry['absoluteAfter']);
        final absoluteFromBinary = RelativePosition.createAbsolutePositionFromRelativePosition(fromBinary, after);
        expect(absoluteFromBinary?.index, entry['absoluteAfter']);
      }
    });

    test('awareness update from JS is applied', () {
      final expected = YjsFixtures.json('awareness.json') as Map<String, Object?>;
      final awareness = Awareness(Doc(clientID: 1), startTimer: false);
      final changes = <AwarenessChange>[];
      awareness.onChange.add(changes.add);
      awareness.applyAwarenessUpdate(YjsFixtures.bytes('awareness.bin'), 'remote');
      expect(YjsFixtures.sameJson(awareness.getStates()[42], expected['state']), isTrue);
      expect(awareness.meta[42]!.clock, expected['clock']);
      expect(changes.single.added, [42]);
      awareness.applyAwarenessUpdate(YjsFixtures.bytes('awareness_removed.bin'), 'remote');
      expect(awareness.getStates().containsKey(42), isFalse);
      expect(changes.last.removed, [42]);
      awareness.destroy();
    });
  });
}
