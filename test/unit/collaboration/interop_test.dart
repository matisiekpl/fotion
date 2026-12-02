import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/collaboration/convert.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

import 'support.dart';

void main() {
  final nodeMissing = Process.runSync('which', ['node']).exitCode != 0 || !Directory('${Platform.environment['VOTION_PATH'] ?? '${Platform.environment['HOME']}/repos/votion'}/node_modules/yjs').existsSync();

  Future<Map<String, Object?>> runScript(List<String> arguments) async {
    final result = await Process.run('node', ['tool/binding_fixtures.mjs', ...arguments]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    return jsonDecode(result.stdout as String) as Map<String, Object?>;
  }

  group('interop', () {
    late Directory directory;

    setUp(() => directory = Directory.systemTemp.createTempSync('fotion_binding'));

    tearDown(() => directory.deleteSync(recursive: true));

    test('Dart reads a y-tiptap update into the same ProseMirror JSON', () async {
      final documentPath = '${directory.path}/document.json';
      final updatePath = '${directory.path}/from_js.bin';
      File(documentPath).writeAsStringSync(jsonEncode(CollaborationSchema.rich));
      final javascript = await runScript(['encode', documentPath, updatePath]);
      expect(javascript['document'], CollaborationSchema.rich);
      final peer = LocalSync.createLocalPeer(startTimer: false);
      YUpdate.applyUpdate(peer.document, File(updatePath).readAsBytesSync());
      final fragment = peer.document.getXmlFragment('doc');
      expect(fragment.toString(), javascript['xml']);
      expect(YConvert.fragmentToJson(fragment), javascript['raw']);
      final editor = PeerEditor.create(peer);
      expect(editor.json, CollaborationSchema.rich);
      final rebuilt = Doc();
      YConvert.jsonToFragment(CollaborationSchema.modern, CollaborationSchema.rich, rebuilt.getXmlFragment('doc'));
      expect(rebuilt.getXmlFragment('doc').toString(), javascript['xml']);
      editor.destroy();
      peer.awareness.destroy();
    }, skip: nodeMissing ? 'node or votion node_modules are not installed' : false);

    test('y-tiptap reads a Dart update into the same ProseMirror JSON', () async {
      final peer = LocalSync.createLocalPeer(startTimer: false);
      final editor = PeerEditor.create(peer);
      editor.setContent(CollaborationSchema.rich);
      editor.placeCursor('item');
      editor.insertText('s');
      final updatePath = '${directory.path}/from_dart.bin';
      File(updatePath).writeAsBytesSync(YUpdate.encodeStateAsUpdate(peer.document));
      final javascript = await runScript(['decode', updatePath]);
      expect(javascript['document'], editor.json);
      expect(javascript['xml'], peer.document.getXmlFragment('doc').toString());
      expect(javascript['raw'], YConvert.fragmentToJson(peer.document.getXmlFragment('doc')));
      editor.destroy();
      peer.awareness.destroy();
    }, skip: nodeMissing ? 'node or votion node_modules are not installed' : false);
  });
}
