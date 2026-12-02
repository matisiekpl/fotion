import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/collaboration/undo.dart';
import 'package:fotion/src/view/editor_view.dart';

import '../support_demo.dart';

class PeerHarness extends DemoHarness {
  final int index;

  PeerHarness(super.tester, super.widget, super.demo, this.index);

  @override
  FotionEditorState get state => tester.state<FotionEditorState>(find.byType(FotionEditor).at(index));

  @override
  EditorViewState get view => tester.state<EditorViewState>(find.byType(EditorView).at(index));

  Future<void> focusFirstLine() async {
    final first = view.registry.textBlocks.reduce((first, second) => first.position < second.position ? first : second);
    await click(first.localToGlobal(Offset(first.size.width - 2, first.size.height / 2)));
    await tester.pump(const Duration(milliseconds: 400));
    await pressKey(LogicalKeyboardKey.arrowRight, meta: true);
  }
}

Future<(PeerHarness, PeerHarness)> pumpPeers(WidgetTester tester) async {
  EditorView.caretBlinking = false;
  tester.view.physicalSize = const Size(1400, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final first = LocalSync.createLocalPeer(startTimer: false);
  final second = LocalSync.createLocalPeer(startTimer: false);
  addTearDown(LocalSync.connectLocalPeers([first, second]));
  final states = [DemoState(), DemoState()];
  FotionEditor peer(int index, LocalPeer local, String color, String kind) => DemoHarness.build(
        states[index],
        withTitle: false,
        collaboration: CollaborationOptions(document: local.document, awareness: local.awareness, field: 'demo', user: CollaborationUser(name: 'Anna', color: color, kind: kind)),
      );
  final notifier = ValueNotifier(peer(0, first, '#2383e2', 'WEB'));
  addTearDown(notifier.dispose);
  final right = peer(1, second, '#d9730d', 'PHONE');
  await tester.pumpWidget(MediaQuery(
    data: const MediaQueryData(size: Size(1400, 1200)),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Overlay(initialEntries: [
        OverlayEntry(
          builder: (context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: SingleChildScrollView(child: notifier.value)),
            Expanded(child: SingleChildScrollView(child: right)),
          ]),
        ),
      ]),
    ),
  ));
  await tester.pump();
  return (PeerHarness(tester, notifier, states[0], 0), PeerHarness(tester, notifier, states[1], 1));
}

String text(PeerHarness peer) => peer.editor.state.doc.textContent;

void main() {
  group('collaboration', () {
    demoTest('syncs typing between two editors', (tester) async {
      final (left, right) = await pumpPeers(tester);
      await left.focusFirstLine();
      await left.typeText('Hello from web');
      await left.settle();
      expect(text(right), contains('Hello from web'));
      await right.focusFirstLine();
      await right.pressKey(LogicalKeyboardKey.enter);
      await right.typeText('Reply from phone');
      await right.settle();
      expect(text(left), contains('Reply from phone'));
    });

    demoTest('shows the remote caret with name and device', (tester) async {
      final (left, right) = await pumpPeers(tester);
      await left.focusFirstLine();
      await left.typeText('caret');
      await left.settle();
      expect(find.descendant(of: find.byType(FotionEditor).at(1), matching: find.text('Anna · WEB')), findsOneWidget);
      expect(right.editor.state.doc.textContent, 'caret');
    });

    demoTest('undo in one editor reverts only its own changes', (tester) async {
      final (left, right) = await pumpPeers(tester);
      await left.focusFirstLine();
      await left.typeText('mine');
      await tester.pump(const Duration(milliseconds: 600));
      UndoPlugin.stopCapturing(left.editor.state);
      await right.focusFirstLine();
      await right.pressKey(LogicalKeyboardKey.enter);
      await right.typeText('theirs');
      await right.settle();
      expect(text(left), contains('theirs'));
      left.controller.undo();
      await left.settle();
      expect(text(left), isNot(contains('mine')));
      expect(text(left), contains('theirs'));
      expect(text(right), isNot(contains('mine')));
      expect(left.controller.canRedo.value, isTrue);
    });

    demoTest('syncs block moves and attribute changes', (tester) async {
      final (left, right) = await pumpPeers(tester);
      await left.focusFirstLine();
      await left.typeText('first');
      await left.pressKey(LogicalKeyboardKey.enter);
      await left.typeText('second');
      await left.pressKey(LogicalKeyboardKey.arrowUp, alt: true, shift: true);
      await left.settle();
      expect(right.editor.state.doc.firstChild!.textContent, startsWith('second'));
      await left.typeText(' @ada');
      await left.settle();
      expect(find.descendant(of: find.byKey(FotionKeys.mentionList), matching: find.text('Ada Lovelace')), findsOneWidget);
      await left.pressKey(LogicalKeyboardKey.enter);
      await left.settle();
      final chips = find.byType(DemoPersonChip);
      expect(tester.widget<DemoPersonChip>(chips.at(1)).status, 'suggested');
      await left.click(tester.getCenter(chips.at(0)));
      await left.settle();
      await left.tapKey(const ValueKey('person-confirm'));
      await left.settle();
      expect(tester.widget<DemoPersonChip>(find.byType(DemoPersonChip).at(1)).status, 'confirmed');
    });
  });
}
