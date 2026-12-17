import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/commands/registry.dart';
import 'package:fotion/src/i18n/labels.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/state/view.dart';

import 'helpers.dart';

Map<String, Object?> paragraph(String text) => {'type': 'paragraph', if (text.isNotEmpty) 'content': [{'type': 'text', 'text': text}]};

void main() {
  for (final command in ['orderedList', 'bulletList', 'taskList']) {
    test('adds a $command below the first line of a callout from the slash range', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          paragraph('before'),
          {'type': 'callout', 'attrs': {'icon': 'x', 'color': 'gray'}, 'content': [paragraph('/list Drag')]},
          paragraph('after'),
        ],
      });
      const start = 10;
      editor.dispatch(editor.state.transaction.setSelection(pm.TextSelection.create(editor.state.doc, start + 5)));
      final item = CommandRegistry.createDefaults(const FotionLabels.of(FotionLocale.en)).firstWhere((item) => item.id == command);
      item.command(editor, (from: start, to: start + 5));
      final callout = editor.state.doc.child(1);
      expect(callout.firstChild!.type.name, 'paragraph');
      expect(callout.firstChild!.textContent, ' Drag');
      expect(callout.child(1).type.name, command);
      expect(callout.child(1).textContent, '');
    });
  }

  test('Enter in an empty last nested item outdents it when the parent item has more content', () {
    final editor = TestEditor.create(content: {
      'type': 'doc',
      'content': [
        {'type': 'bulletList', 'content': [
          {'type': 'listItem', 'content': [
            paragraph('Engineering'),
            {'type': 'bulletList', 'content': [
              {'type': 'listItem', 'content': [paragraph('Frontend')]},
              {'type': 'listItem', 'content': [paragraph('')]},
            ]},
            paragraph('Notes'),
          ]},
        ]},
      ],
    });
    var position = 0;
    editor.state.doc.descendants((node, pos, parent, index) {
      if (position == 0 && node.type.name == 'paragraph' && node.content.size == 0) position = pos + 1;
      return true;
    });
    editor.dispatch(editor.state.transaction.setSelection(pm.TextSelection.create(editor.state.doc, position)));
    expect(editor.handleKeyDown(const EditorKeyEvent('Enter')), isTrue);
    final list = editor.state.doc.firstChild!;
    expect([for (final item in list.children) item.textContent], ['EngineeringFrontend', '', 'Notes']);
    expect(editor.state.selection.resolvedFrom.parent.content.size, 0);
  });
}
