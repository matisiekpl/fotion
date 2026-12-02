import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

import '../support.dart';

void main() {
  testWidgets('remounting the editor under a new parent keeps a shared controller attached to the new editor', (tester) async {
    final controller = FotionController();
    addTearDown(controller.dispose);
    final wrap = ValueNotifier(false);
    final value = FotionTester.paragraphs(['keep me']);
    Widget editor() => FotionEditor(controller: controller, value: value, services: FotionTester.services, today: FotionTester.today);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Overlay(initialEntries: [
          OverlayEntry(builder: (context) => ValueListenableBuilder<bool>(valueListenable: wrap, builder: (context, wrapped, child) => wrapped ? Container(color: const Color(0xFF000000), child: SingleChildScrollView(child: editor())) : SingleChildScrollView(child: editor()))),
        ]),
      ),
    ));
    await tester.pump();
    expect(find.text('keep me', findRichText: true), findsOneWidget);
    wrap.value = true;
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(controller.getText(), 'keep me');
    expect(find.text('keep me', findRichText: true), findsOneWidget);
  });
}
