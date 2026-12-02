import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/menus/floating.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/editor_view.dart';

import '../mobile/mobile_support.dart';
import '../support_demo.dart';

class MonkeyHost {
  final Size surface;
  final EdgeInsets padding;
  final bool nested;
  final ValueNotifier<EdgeInsets> insets = ValueNotifier(EdgeInsets.zero);
  final ValueNotifier<Brightness> brightness = ValueNotifier(Brightness.light);
  final ValueNotifier<FotionEditor> editor;

  MonkeyHost(this.surface, this.padding, this.nested, FotionEditor initial) : editor = ValueNotifier(initial);

  Widget scrollable(Widget child) {
    if (!nested) return SingleChildScrollView(child: child);
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 240),
        ClipRect(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: surface.height * 0.7),
            child: SingleChildScrollView(padding: const EdgeInsets.only(top: 32), child: child),
          ),
        ),
        SizedBox(height: surface.height),
      ]),
    );
  }

  Widget build() {
    return ListenableBuilder(
      listenable: Listenable.merge([insets, brightness]),
      builder: (context, child) => MediaQuery(
        data: MediaQueryData(size: surface, viewInsets: insets.value, padding: padding),
        child: Directionality(textDirection: TextDirection.ltr, child: FotionBrightness(brightness: brightness.value, child: child!)),
      ),
      child: Overlay(
        initialEntries: [
          OverlayEntry(builder: (context) => scrollable(ValueListenableBuilder<FotionEditor>(valueListenable: editor, builder: (context, editor, child) => editor))),
        ],
      ),
    );
  }

  static Map<String, Object?> document() {
    final initial = (DemoContent.initial()['content'] as List).cast<Map<String, Object?>>();
    return {
      'type': 'doc',
      'content': [
        ...initial.take(initial.length - 1),
        for (var index = 0; index < 18; index++) DemoContent.paragraph([DemoContent.text('Akapit $index zażółć gęślą jaźń, ${'quick brown fox ' * (1 + index % 4)}')]),
        ...initial.skip(1),
      ],
    };
  }
}

class MonkeyAction {
  final String name;
  final int weight;
  final Future<void> Function() run;

  const MonkeyAction(this.name, this.weight, this.run);
}

class Monkey {
  static const String letters = 'abcdefghijklmnopqrstuvwxyz ąćęłńóśźżĄĆĘŁŃÓŚŹŻ0123456789.,';
  static const double keyboardHeight = 300;
  static const double tolerance = 1;
  static const String demoPopover = 'the demo person popover content is taller than its fixed 300 px on phones';
  static const Map<String, List<String>> knownErrors = {
    demoPopover: ['overflowed', 'support_demo.dart'],
  };

  final WidgetTester tester;
  final int seed;
  final bool nested;
  final Random random;
  final List<String> log = [];
  final List<String> errors = [];
  final Map<String, int> known = {};
  int checkedErrors = 0;
  final DemoState state = DemoState();
  late final MonkeyHost host;
  late final DemoHarness demo;
  bool editable = true;
  bool? scrollRequested;
  TestGesture? mouse;

  Monkey(this.tester, this.seed, this.nested) : random = Random(seed);

  bool get touch => EditorViewState.touchPlatform;

  Size get surface => touch ? phone : const Size(1280, 800);

  EdgeInsets get padding => touch ? const EdgeInsets.only(top: 47, bottom: 34) : EdgeInsets.zero;

  EditorCore get editor => demo.editor;

  void note(String text) => log.add('    $text');

  void tolerate(String bug) {
    known.update(bug, (count) => count + 1, ifAbsent: () => 1);
    note('known bug: $bug');
  }

  String? knownError(String text) {
    for (final MapEntry(key: bug, value: fragments) in knownErrors.entries) {
      if (fragments.every(text.contains)) return bug;
    }
    return null;
  }

  Future<void> start() async {
    EditorView.caretBlinking = false;
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    host = MonkeyHost(surface, padding, nested, DemoHarness.build(state, value: MonkeyHost.document()));
    await tester.pumpWidget(host.build());
    await tester.pump();
    demo = DemoHarness(tester, host.editor, state);
  }

  Future<void> finish() async {
    await mouse?.removePointer();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> run(int count) async {
    final weighted = [
      for (final action in actions)
        for (var index = 0; index < action.weight; index++) action,
    ];
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add('${details.exception}\n${details.stack}\n$details');
      original?.call(details);
    };
    try {
      await steps(weighted, count);
    } finally {
      FlutterError.onError = original;
    }
  }

  Future<void> steps(List<MonkeyAction> weighted, int count) async {
    for (var step = 0; step < count; step++) {
      final action = weighted[random.nextInt(weighted.length)];
      log.add('$step ${action.name}');
      scrollRequested = null;
      try {
        await action.run();
        await settle();
        await keyboard();
        check();
        if (scrollRequested != null) checkCaret(scrollRequested!);
      } catch (error, stack) {
        fail('monkey seed $seed nested $nested platform $defaultTargetPlatform failed at step $step (${action.name})\n${log.join('\n')}\n$error\n$stack');
      }
    }
  }

  Future<void> settle() async {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
    await tester.pump();
  }

  Future<void> keyboard() async {
    if (!touch) return;
    final bottom = tester.testTextInput.isVisible ? keyboardHeight : 0.0;
    if (host.insets.value.bottom == bottom) return;
    note('keyboard ${bottom > 0 ? 'shown' : 'hidden'}');
    host.insets.value = EdgeInsets.only(bottom: bottom);
    await settle();
  }

  double between(double from, double to) => from + random.nextDouble() * (to - from);

  Rect get screen => Rect.fromLTRB(0, padding.top, surface.width, surface.height - host.insets.value.bottom);

  Offset randomPoint() => Offset(between(1, surface.width - 1), between(screen.top + 1, screen.bottom - 1));

  Offset documentPoint() {
    final blocks = [
      for (final block in demo.view.registry.textBlocks)
        if (block.attached && block.hasSize && screen.deflate(4).overlaps(block.globalRect)) block,
    ];
    if (blocks.isEmpty) return randomPoint();
    final rect = blocks[random.nextInt(blocks.length)].globalRect.intersect(screen.deflate(4));
    return Offset(between(rect.left, rect.right), between(rect.top, rect.bottom));
  }

  Finder keyed(bool Function(String key) where) => find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && where(key.value);
      }).hitTestable();

  Future<bool> tapRandom(Finder finder, String label) async {
    final elements = finder.evaluate().toList();
    if (elements.isEmpty) return false;
    final element = elements[random.nextInt(elements.length)];
    final key = (element.widget.key! as ValueKey<String>).value;
    final position = tester.getCenter(find.byElementPredicate((candidate) => identical(candidate, element)));
    if (!screen.contains(position)) return false;
    note('$label $key at $position');
    await tap(position);
    return true;
  }

  Future<void> tap(Offset position) async {
    await demo.click(position, kind: touch ? PointerDeviceKind.touch : PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> hover(Offset position) async {
    final current = mouse ?? await tester.createGesture(kind: PointerDeviceKind.mouse);
    if (mouse == null) {
      await current.addPointer(location: position);
      mouse = current;
    }
    note('hover $position');
    await current.moveTo(position);
    await tester.pump();
  }

  Future<void> typeRandom() => type(String.fromCharCodes([for (var index = 0; index < 1 + random.nextInt(6); index++) letters.codeUnitAt(random.nextInt(letters.length))]));

  Future<void> type(String text) async {
    if (!demo.view.focusNode.hasPrimaryFocus) await tap(documentPoint());
    if (!editable || !demo.view.focusNode.hasPrimaryFocus) return;
    note('type "$text"');
    await demo.typeText(text);
    await tester.pump(const Duration(milliseconds: 150));
  }

  Future<void> edit(Future<void> Function() body) async {
    final before = editor.state.doc;
    final scroll = editor.state.scrollToSelection;
    final idle = scrollables.every((scrollable) => !scrollable.position.isScrollingNotifier.value);
    await body();
    scrollRequested = idle && !identical(before, editor.state.doc) ? editor.state.scrollToSelection != scroll : null;
  }

  Future<void> key(LogicalKeyboardKey key, {bool shift = false, bool modifier = false}) async {
    note('key ${key.keyLabel}${shift ? ' shift' : ''}${modifier ? ' mod' : ''}');
    modifier ? await demo.modKey(key, shift: shift) : await demo.pressKey(key, shift: shift);
  }

  Future<void> fling() async {
    final from = random.nextBool() ? documentPoint() : randomPoint();
    final offset = Offset(between(-30, 30), between(-500, 500));
    final speed = between(300, 5000);
    note('fling $from by $offset at $speed');
    await tester.flingFrom(from, offset, speed);
    for (var frame = random.nextInt(8); frame > 0; frame--) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> drag() async {
    final from = random.nextBool() ? documentPoint() : randomPoint();
    final offset = Offset(between(-20, 20), between(-400, 400));
    note('drag $from by $offset');
    await tester.timedDragFrom(from, offset, Duration(milliseconds: 100 + random.nextInt(600)));
  }

  Future<void> wheel() async {
    final position = randomPoint();
    final delta = Offset(0, between(-600, 600));
    note('wheel $position by $delta');
    final pointer = TestPointer(77, PointerDeviceKind.mouse);
    pointer.hover(position);
    await tester.sendEventToBinding(pointer.scroll(delta));
  }

  Future<void> doubleTap() async {
    final position = documentPoint();
    note('double tap $position');
    await demo.click(position, kind: touch ? PointerDeviceKind.touch : PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 60));
    await demo.click(position, kind: touch ? PointerDeviceKind.touch : PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> longPress() async {
    final position = random.nextInt(4) == 0 ? documentPoint() - const Offset(30, 0) : documentPoint();
    note('long press $position');
    await tester.longPressAt(position);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> mouseSelect() async {
    final from = documentPoint();
    final to = documentPoint();
    note('mouse select $from -> $to');
    final gesture = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    for (var step = 1; step <= 4; step++) {
      await gesture.moveTo(Offset.lerp(from, to, step / 4)!);
      await tester.pump();
    }
    await gesture.up();
    await gesture.removePointer();
  }

  Future<void> focusText() async {
    if (!demo.view.focusNode.hasPrimaryFocus || random.nextInt(3) == 0) await tap(documentPoint());
  }

  Future<void> openSlash() async {
    await focusText();
    await type(random.nextBool() ? ' /' : '/${['', 'h', 'cal', 'li', 'zz'][random.nextInt(5)]}');
  }

  Future<void> openMention() async {
    await focusText();
    await type(random.nextBool() ? ' @a' : '@${['', 'gr', 'tod', 'x'][random.nextInt(4)]}');
  }

  Future<void> insertDate() async {
    await focusText();
    await type(' @today');
    await key(LogicalKeyboardKey.enter);
  }

  Future<void> openBlockMenu() async {
    if (touch) {
      if (await tapRandom(keyed((key) => key == 'fotion-toolbar-blockActions'), 'toolbar')) {
        await settle();
        await tapRandom(keyed((key) => key == 'fotion-toolbar-more'), 'toolbar');
      } else {
        await longPress();
      }
      return;
    }
    await hover(documentPoint());
    await tapRandom(keyed((key) => key == 'fotion-handle-grip'), 'grip');
  }

  Future<void> toggleEditable() async {
    editable = !editable;
    note('editable $editable');
    await demo.update(DemoHarness.build(state, value: demo.controller.getJson(), editable: editable));
  }

  Future<void> toggleTheme() async {
    host.brightness.value = host.brightness.value == Brightness.light ? Brightness.dark : Brightness.light;
    note('brightness ${host.brightness.value}');
  }

  Future<void> history() async {
    for (var count = 1 + random.nextInt(6); count > 0; count--) {
      await key(LogicalKeyboardKey.keyZ, modifier: true, shift: random.nextInt(3) == 0);
    }
  }

  Future<void> reload() async {
    final json = demo.controller.getJson();
    note('setContent(getJson())');
    demo.controller.setContent(json);
    await tester.pump();
    expect(demo.controller.getJson(), json, reason: 'getJson after setContent(getJson())');
  }

  List<MonkeyAction> get actions => [
        MonkeyAction('fling', 8, fling),
        MonkeyAction('drag', 4, drag),
        if (!touch) MonkeyAction('wheel', 6, wheel),
        MonkeyAction('tap document', 8, () => tap(documentPoint())),
        MonkeyAction('tap anywhere', 3, () async {
          final position = randomPoint();
          note('tap $position');
          await tap(position);
        }),
        MonkeyAction('double tap', 2, doubleTap),
        if (touch) MonkeyAction('long press', 3, longPress),
        if (!touch) MonkeyAction('mouse select', 3, mouseSelect),
        if (!touch) MonkeyAction('hover', 3, () => hover(documentPoint())),
        MonkeyAction('type', 6, typeRandom),
        MonkeyAction('enter key', 2, () => edit(() => key(LogicalKeyboardKey.enter))),
        MonkeyAction('enter delta', 2, () => edit(() => type('\n'))),
        MonkeyAction('backspace key', 2, () => edit(() => key(LogicalKeyboardKey.backspace))),
        MonkeyAction('backspace delta', 2, () => edit(() async {
              note('delete backward');
              if (editable && demo.view.focusNode.hasPrimaryFocus) await demo.deleteBackward();
            })),
        MonkeyAction('slash menu', 3, openSlash),
        MonkeyAction('mention list', 3, openMention),
        MonkeyAction('insert date', 1, insertDate),
        MonkeyAction('date chip', 2, () => tapRandom(keyed((key) => RegExp(r'^fotion-date-\d+$').hasMatch(key)), 'date chip')),
        MonkeyAction('callout icon', 2, () => tapRandom(keyed((key) => key.startsWith('fotion-callout-icon-')), 'callout')),
        MonkeyAction('person chip', 2, () => tapRandom(keyed((key) => key == 'person'), 'person')),
        MonkeyAction('block menu', 3, openBlockMenu),
        if (touch) MonkeyAction('toolbar button', 8, () => tapRandom(keyed((key) => key.startsWith('fotion-toolbar-')), 'toolbar')),
        MonkeyAction('popup item', 8, () => tapRandom(keyed((key) => key.startsWith('person-') || (key.startsWith('fotion-') && !key.startsWith('fotion-block-') && key != 'fotion-content')), 'item')),
        MonkeyAction('link shortcut', 1, () => key(LogicalKeyboardKey.keyK, modifier: true)),
        MonkeyAction('escape', 4, () => key(LogicalKeyboardKey.escape)),
        MonkeyAction('editable', 1, toggleEditable),
        MonkeyAction('theme', 1, toggleTheme),
        MonkeyAction('history', 2, history),
        MonkeyAction('reload', 1, reload),
      ];

  void check() {
    final exception = tester.takeException();
    final fresh = errors.sublist(checkedErrors);
    checkedErrors = errors.length;
    final bugs = [for (final details in fresh) knownError(details)];
    if (exception != null && bugs.isNotEmpty && !bugs.contains(null)) {
      bugs.toSet().forEach((bug) => tolerate(bug!));
    } else {
      expect(exception, isNull, reason: 'exception: $exception\nerrors:\n${fresh.map((text) => text.split('\n').take(30).join('\n')).join('\n\n')}');
    }
    final document = editor.state.doc;
    document.check();
    final json = demo.controller.getJson();
    jsonEncode(json);
    expect(editor.createDocument(json, ContentFormat.json)!.eq(document), isTrue, reason: 'getJson round trip');
    final selection = editor.state.selection;
    expect(0 <= selection.from && selection.from <= selection.to && selection.to <= document.content.size, isTrue, reason: 'selection ${selection.from}-${selection.to} in ${document.content.size}');
    if (selection is pm.TextSelection) {
      expect(selection.resolvedFrom.parent.inlineContent && selection.resolvedTo.parent.inlineContent, isTrue, reason: 'text selection endpoints in textblocks');
    }
    final view = demo.view;
    final focused = view.focusNode.hasPrimaryFocus;
    expect(view.input.attached, focused && editable, reason: 'input attached (focused $focused, editable $editable)');
    final field = tester.widgetList<EditableText>(find.byType(EditableText)).any((field) => field.focusNode.hasFocus);
    if (touch && !field) expect(tester.testTextInput.isVisible, focused && editable && !view.keyboardSuppressed.value, reason: 'soft keyboard visible');
    checkPopups();
  }

  Rect rectOf(RenderBox box, Rect local) => MatrixUtils.transformRect(box.getTransformTo(null), local);

  List<ScrollableState> get scrollables {
    final result = <ScrollableState>[];
    for (var scrollable = Scrollable.maybeOf(demo.view.context); scrollable != null; scrollable = Scrollable.maybeOf(scrollable.context)) {
      result.add(scrollable);
    }
    return result;
  }

  Rect get clip {
    var result = Offset.zero & surface;
    for (final scrollable in scrollables) {
      final box = scrollable.context.findRenderObject()! as RenderBox;
      result = result.intersect(rectOf(box, Offset.zero & box.size));
    }
    return result;
  }

  void checkPopups() {
    final portals = [for (final element in find.byType(FloatingPortal).evaluate()) (element as StatefulElement).state as FloatingPortalState];
    final layouts = {
      for (final portal in portals) portal: tester.renderObject<RenderFloating>(find.descendant(of: find.byWidget(portal.widget), matching: find.byType(FloatingLayout)).first),
    };
    final sheetRects = {
      for (final MapEntry(key: portal, value: layout) in layouts.entries)
        if (portal.widget.sheet) portal: rectOf(layout, layout.placed),
    };
    final sheets = sheetRects.values.toList();
    expect(sheets.length, lessThanOrEqualTo(1), reason: 'sheets visible: $sheets');
    for (final sheet in sheets) {
      expect(sheet.top >= screen.top - tolerance && sheet.bottom <= screen.bottom + tolerance, isTrue, reason: 'sheet $sheet inside $screen');
    }
    final visibleArea = clip.intersect(screen);
    for (final MapEntry(key: portal, value: layout) in layouts.entries) {
      if (portal.widget.sheet) continue;
      final name = '${portal.widget.key ?? portal.widget.builder.runtimeType}';
      final anchor = portal.widget.anchor();
      final nested = find.ancestor(of: find.byWidget(portal.widget), matching: find.byType(FloatingLayout)).evaluate().isNotEmpty;
      if (anchor == null || (!nested && !anchor.inflate(2).overlaps(clip))) {
        expect(layout.hidden, isTrue, reason: 'popup $name visible while its anchor $anchor is outside $clip');
        continue;
      }
      final area = nested ? screen : visibleArea;
      final anchorVisible = area.inflate(tolerance).contains(anchor.topLeft) && area.inflate(tolerance).contains(anchor.bottomRight) && (nested || !sheets.any(anchor.overlaps));
      if (!anchorVisible) continue;
      expect(layout.hidden, isFalse, reason: 'popup $name hidden while its anchor $anchor is visible');
      final rect = rectOf(layout, layout.placed);
      expect(rect.left >= -tolerance && rect.right <= surface.width + tolerance && rect.top >= screen.top - tolerance && rect.bottom <= screen.bottom + tolerance, isTrue, reason: 'popup $name $rect inside $screen (anchor $anchor)');
      for (final MapEntry(key: sheetPortal, value: sheet) in nested ? const <FloatingPortalState, Rect>{}.entries : sheetRects.entries) {
        if (!rect.overlaps(sheet.deflate(tolerance))) continue;
        fail('popup $name $rect overlaps sheet ${sheetPortal.widget.key} $sheet (anchor $anchor)');
      }
    }
    final toolbar = find.byKey(FotionKeys.mobileToolbar);
    if (toolbar.evaluate().isNotEmpty) {
      final bar = tester.getRect(toolbar);
      expect(bar.bottom <= screen.bottom + tolerance, isTrue, reason: 'toolbar $bar above keyboard ${screen.bottom}');
    }
  }

  void checkCaret(bool requested) {
    final selection = editor.state.selection;
    final top = sheetsTop;
    if (!touch || selection is! pm.TextSelection || !selection.empty || !demo.view.focusNode.hasPrimaryFocus || top == null) return;
    final caret = demo.view.coordsAtPos(selection.head);
    if (caret == null) return;
    final visibleArea = clip.intersect(Offset.zero & surface);
    if (caret.bottom <= top + tolerance && caret.top >= visibleArea.top - tolerance && caret.bottom <= visibleArea.bottom + tolerance) return;
    fail('caret $caret hidden: toolbar top $top, visible area $visibleArea');
  }

  double? get sheetsTop {
    final toolbar = find.byKey(FotionKeys.mobileToolbar);
    if (toolbar.evaluate().isEmpty) return null;
    final panel = find.byKey(FotionKeys.toolbarPanel);
    return min(tester.getRect(toolbar).top, panel.evaluate().isEmpty ? double.infinity : tester.getRect(panel).top);
  }
}
