import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

import '../support.dart';
import '../support_demo.dart';

void main() {
  group('single line field', () {
    demoTest('keeps one line and submits on Enter', (tester) async {
      final (fields, harness) = await pumpFields(tester);
      final note = FieldHarness(tester, harness.widget, 'note');
      await note.tapField();
      await note.typeText('First');
      await note.pressKey(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fields.submitted, 'Note: 1 nodes');
      expect(note.view.focusNode.hasFocus, isFalse);
      await note.tapField();
      await note.pressKey(LogicalKeyboardKey.arrowRight, meta: true);
      await note.pressKey(LogicalKeyboardKey.enter, shift: true);
      expect(note.editor.state.doc.childCount, 1);
      await note.tapField();
      await note.pressKey(LogicalKeyboardKey.arrowRight, meta: true);
      FotionTester.clipboard = const FotionClipboardData(text: 'second\nthird');
      await note.modKey(LogicalKeyboardKey.keyV);
      await tester.pump();
      expect(note.editor.state.doc.childCount, 1);
      expect(note.text, 'Firstsecond third');
    });

    demoTest('ignores @ in a text only field', (tester) async {
      final (fields, harness) = await pumpFields(tester);
      final note = FieldHarness(tester, harness.widget, 'note');
      await note.tapField();
      await note.typeText('@ada');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(FotionKeys.mentionList), findsNothing);
      expect(fields.values['note'], isNotNull);
    });

    demoTest('searches mentions of one group without @ and drops loose text', (tester) async {
      final (fields, harness) = await pumpFields(tester);
      final owner = FieldHarness(tester, harness.widget, 'owner');
      await owner.tapField();
      await owner.typeText('design');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('Design team')), findsNothing);
      await owner.modKey(LogicalKeyboardKey.keyA);
      await owner.typeText('ada');
      await owner.settleFor();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('Ada Lovelace')), findsOneWidget);
      await owner.pressKey(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(owner.controller.nodes.findNodes('person'), hasLength(1));
      await owner.typeText('loose');
      await FieldHarness(tester, harness.widget, 'note').tapField();
      expect(owner.text, isNot(contains('loose')));
      expect(owner.controller.nodes.findNodes('person').single.node.attrs['name'], 'Ada Lovelace');
    });

    demoTest('renders the header slot between the title and the content', (tester) async {
      final (fields, harness) = await pumpFields(tester);
      final title = harness.view.registry.frameAt(0)!.globalRect;
      final header = tester.getRect(find.byKey(FotionKeys.header));
      final body = harness.view.registry.frameAt(harness.editor.state.doc.firstChild!.nodeSize)!.globalRect;
      expect(title.bottom, lessThanOrEqualTo(header.top));
      expect(header.bottom, lessThanOrEqualTo(body.top));
      final note = FieldHarness(tester, harness.widget, 'note');
      await note.tapField();
      await note.typeText('Inside');
      expect(note.text, 'Inside');
      expect(harness.texts, ['Visit', '']);
      await harness.tapText('Visit', offset: 5);
      await harness.pressKey(LogicalKeyboardKey.arrowDown);
      await harness.typeText('Body');
      expect(harness.texts, ['Visit', 'Body']);
      expect(note.text, 'Inside');
      await harness.pressKey(LogicalKeyboardKey.arrowUp);
      await harness.typeText('!');
      expect(harness.texts.first, 'Visit!');
    });
  });
}

extension FieldWaits on FieldHarness {
  Future<void> settleFor() async {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump();
  }
}
