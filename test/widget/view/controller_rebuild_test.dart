import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

import '../support.dart';

void main() {
  testWidgets('rebuilding the editor on a locale change notifies host listeners after the frame', (tester) async {
    final controller = FotionController();
    addTearDown(controller.dispose);
    final locale = ValueNotifier(FotionLocale.en);
    addTearDown(locale.dispose);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (context) => Column(children: [
                  ValueListenableBuilder<bool>(valueListenable: controller.canUndo, builder: (context, value, child) => Text('undo $value')),
                  Expanded(
                    child: ValueListenableBuilder<FotionLocale>(
                      valueListenable: locale,
                      builder: (context, current, child) => FotionEditor(
                        controller: controller,
                        locale: current,
                        value: FotionTester.paragraphs(['keep']),
                        services: FotionTester.services,
                        today: FotionTester.today,
                      ),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    controller.editor.insertText('!');
    await tester.pump();
    expect(find.text('undo true'), findsOneWidget);
    locale.value = FotionLocale.pl;
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(controller.getText(), contains('keep'));
    expect(find.text('undo false'), findsOneWidget);
  });
}
