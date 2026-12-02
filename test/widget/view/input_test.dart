import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/view/input.dart';

import '../support.dart';

void main() {
  group('IME', () {
    testWidgets('mirrors the current block in the editing value', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['hello', 'world']));
      await harness.tapText('world', offset: 2);
      final value = harness.view.input.value;
      final prefix = EditorTextInput.sentinel;
      expect(value.text, '${prefix}world');
      expect(value.selection, TextSelection.collapsed(offset: prefix.length + 2));
    });

    testWidgets('composes Polish characters with a composing region', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['za']));
      await harness.tapText('za', offset: 2);
      await harness.compose('z');
      expect(harness.editor.isComposing, isTrue);
      final prefix = EditorTextInput.sentinel.length;
      expect(harness.view.input.value.composing, TextRange(start: prefix + 2, end: prefix + 3));
      await harness.compose('ż');
      expect(harness.texts, ['zaż']);
      expect(harness.editor.isComposing, isTrue);
      await harness.compose('żółć', commit: true);
      expect(harness.texts, ['zażółć']);
      expect(harness.editor.isComposing, isFalse);
      await harness.typeText(' gęślą');
      expect(harness.texts, ['zażółć gęślą']);
    });

    testWidgets('accepts full editing values without deltas', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['ab']));
      await harness.tapText('ab', offset: 2);
      harness.view.input.updateEditingValue(const TextEditingValue(text: 'abc', selection: TextSelection.collapsed(offset: 3)));
      await tester.pump();
      expect(harness.texts, ['abc']);
      expect(EditorTextInput.diff(const TextEditingValue(text: 'abc'), const TextEditingValue(text: 'axc')), isA<TextEditingDeltaReplacement>());
    });

    testWidgets('deletes backward through deltas', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['abc']));
      await harness.tapText('abc', offset: 3);
      await harness.deleteBackward();
      expect(harness.texts, ['ab']);
    });

    testWidgets('moves the selection from non text updates', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['abcdef']));
      await harness.tapText('abcdef', offset: 1);
      final value = harness.view.input.value;
      await harness.sendDeltas([
        {
          'oldText': value.text,
          'deltaText': '',
          'deltaStart': -1,
          'deltaEnd': -1,
          'selectionBase': EditorTextInput.sentinel.length + 2,
          'selectionExtent': EditorTextInput.sentinel.length + 4,
          'selectionAffinity': 'TextAffinity.downstream',
          'selectionIsDirectional': false,
          'composingBase': -1,
          'composingExtent': -1,
        },
      ]);
      final selection = harness.editor.state.selection;
      expect(harness.editor.state.doc.textBetween(selection.from, selection.to), 'cd');
    });

    testWidgets('android backspace in an empty block deletes the sentinel and joins blocks', (tester) async {
      await withPlatform(TargetPlatform.android, () async {
        final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['one', '']));
        await harness.focus();
        harness.placeCursor('one');
        await tester.pump();
        await harness.typeText('\n');
        expect(harness.texts, ['one', '', '']);
        expect(harness.view.input.value.text, EditorTextInput.androidSentinel);
        expect(harness.view.input.value.selection, const TextSelection.collapsed(offset: 1));
        await harness.deleteBackward();
        expect(harness.texts, ['one', '']);
        await tester.pumpWidget(const SizedBox());
      });
    });
  });
}
