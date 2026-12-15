import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/state/state.dart' as pm;

import '../support.dart';
import 'mobile_support.dart';

void main() {
  mobileTest('soft keyboard Backspace deletes a context-menu select-all after iOS selects the character before the caret', (tester) async {
    final demo = await pumpPhone(tester);
    await demo.touchText('Book a room', offset: 4);
    await tester.longPressAt(demo.offsetOf('Book a room', offset: 2));
    await tester.pump(const Duration(milliseconds: 300));
    await demo.touchKey(FotionKeys.contextAction('selectAll'));
    final value = demo.view.input.value;
    await demo.sendDeltas([
      {...EditorHarness.delta(value.text, '', -1, -1), 'selectionBase': 0, 'selectionExtent': 1},
    ]);
    await demo.deleteBackward();
    expect(demo.editor.state.doc.textContent, 'Weekly sync');
  });

  mobileTest('soft keyboard Backspace deletes a selection across blocks after iOS selects the character before the caret', (tester) async {
    final demo = await pumpPhone(tester);
    await demo.touchText('Book a room', offset: 4);
    final original = demo.editor.state.doc.textContent;
    demo.editor.dispatch(demo.editor.state.transaction.setSelection(pm.TextSelection.create(demo.editor.state.doc, demo.positionOf('Draft agenda', 0), demo.positionOf('Book a room'))));
    await tester.pump();
    final value = demo.view.input.value;
    final caret = value.selection.baseOffset;
    await demo.sendDeltas([
      {...EditorHarness.delta(value.text, '', -1, -1), 'selectionBase': caret - 1, 'selectionExtent': caret},
    ]);
    await demo.deleteBackward();
    expect(demo.editor.state.doc.textContent, original.replaceFirst('Draft agendaBook a room', ''));
  });
}
