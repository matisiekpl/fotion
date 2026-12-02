import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/state/state.dart' as pm;

import '../support.dart';
import 'mobile_support.dart';

void main() {
  mobileTest('Enter from the soft keyboard on a selected image adds a paragraph after it', (tester) async {
    final harness = await pumpEditor(
      tester,
      value: {
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'Before'},
            ],
          },
          {
            'type': 'image',
            'attrs': {'src': 'https://example.com/photo.png'},
          },
        ],
      },
      surface: phone,
    );
    await harness.focus();
    final image = harness.editor.state.doc.firstChild!.nodeSize;
    final count = harness.editor.state.doc.childCount;
    harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.NodeSelection.create(harness.editor.state.doc, image)));
    await tester.pump();
    await harness.typeText('\n');
    final document = harness.editor.state.doc;
    expect(document.child(1).type.name, 'image');
    expect(document.childCount, count + 1);
    expect(document.child(2).type.name, 'paragraph');
    expect(harness.editor.state.selection.from, greaterThan(image));
  });
}
