import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

import '../support.dart';
import '../support_demo.dart';

final TargetPlatformVariant touchPlatforms = TargetPlatformVariant(const {TargetPlatform.iOS, TargetPlatform.android});

const Size phone = Size(390, 844);

void mobileTest(String description, Future<void> Function(WidgetTester tester) body, {bool? skip}) {
  testWidgets(
    description,
    (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    },
    variant: touchPlatforms,
    skip: skip,
  );
}

Future<DemoHarness> pumpPhone(
  WidgetTester tester, {
  EdgeInsets viewInsets = EdgeInsets.zero,
  EdgeInsets padding = EdgeInsets.zero,
  List<String> lockedNodes = const [],
  bool insetsRemoved = false,
  ScrollViewKeyboardDismissBehavior keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
}) {
  return pumpDemo(tester, surface: phone, viewInsets: viewInsets, padding: padding, lockedNodes: lockedNodes, insetsRemoved: insetsRemoved, keyboardDismissBehavior: keyboardDismissBehavior);
}

extension TouchHarness on EditorHarness {
  Future<void> touch(Offset position) async {
    await click(position, kind: PointerDeviceKind.touch);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> touchText(String text, {int? offset}) => touch(offsetOf(text, offset: offset));

  Future<void> touchKey(Key key) async {
    final finder = find.byKey(key);
    await tester.ensureVisible(finder);
    await tester.pump();
    await touch(tester.getCenter(finder));
  }

  Future<void> touchPanelItem(Key key) async {
    await tester.scrollUntilVisible(
      find.byKey(key),
      120,
      scrollable: find.descendant(of: find.byKey(FotionKeys.toolbarPanel), matching: find.byType(Scrollable)),
    );
    await touchKey(key);
  }

  Future<void> doubleTouch(Offset position) async {
    await tester.tapAt(position);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(position);
    await tester.pump();
    await tester.pump();
  }

  Offset gutterOf(String text) {
    final block = textBlockContaining(text);
    return block.localToGlobal(Offset(-8, block.size.height / 2));
  }

  Future<void> longPressDrag(Offset from, Offset to) async {
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 600));
    for (var step = 1; step <= 8; step++) {
      await gesture.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  bool get toolbarVisible => find.byKey(FotionKeys.mobileToolbar).evaluate().isNotEmpty;

  bool inside(Finder finder) {
    final rect = tester.getRect(finder);
    return rect.left >= -0.5 && rect.top >= -0.5 && rect.right <= phone.width + 0.5 && rect.bottom <= phone.height + 0.5;
  }
}
