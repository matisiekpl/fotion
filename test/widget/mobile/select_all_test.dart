import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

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
}
