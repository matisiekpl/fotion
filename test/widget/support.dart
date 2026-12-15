import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/editor_view.dart';
import 'package:fotion/src/view/render.dart';

class FotionTester {
  static final Uint8List transparentImage = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

  static final List<String> launched = [];
  static FotionClipboardData clipboard = const FotionClipboardData();

  static Future<void> launch(String url) async => launched.add(url);

  static ImageProvider image(String src) => MemoryImage(transparentImage);

  static Future<FotionClipboardData> readClipboard() async => clipboard;

  static Future<void> writeClipboard(FotionClipboardData data) async => clipboard = data;

  static const FotionServices services = FotionServices(
    launcher: FotionTester.launch,
    imageProvider: FotionTester.image,
    clipboardReader: FotionTester.readClipboard,
    clipboardWriter: FotionTester.writeClipboard,
  );

  static Map<String, Object?> fixture() => (jsonDecode(File('test/fixtures/document.json').readAsStringSync()) as Map).cast<String, Object?>();

  static Map<String, Object?> paragraphs(List<String> texts) => {
        'type': 'doc',
        'content': [
          for (final text in texts)
            text.isEmpty
                ? {'type': 'paragraph'}
                : {
                    'type': 'paragraph',
                    'content': [
                      {'type': 'text', 'text': text},
                    ],
                  },
        ],
      };

  static DateTime today() => DateTime(2026, 11, 28);

  static Map<String, Object?> fixtureCopy(Map<String, Object?> value) => (jsonDecode(jsonEncode(value)) as Map).cast<String, Object?>();
}

class EditorHarness {
  final WidgetTester tester;
  final ValueNotifier<FotionEditor> widget;

  EditorHarness(this.tester, this.widget);

  FotionEditorState get state => tester.state<FotionEditorState>(find.byType(FotionEditor));

  FotionController get controller => state.controller;

  EditorCore get editor => controller.editor;

  EditorViewState get view => tester.state<EditorViewState>(find.byType(EditorView).first);

  pm.EditorState get editorState => editor.state;

  Future<void> update(FotionEditor next) async {
    widget.value = next;
    await tester.pump();
    await tester.pump();
  }

  List<String> get texts {
    final result = <String>[];
    editor.state.doc.forEach((node, offset, index) => result.add(node.textContent));
    return result;
  }

  List<String> get types {
    final result = <String>[];
    editor.state.doc.forEach((node, offset, index) => result.add(node.type.name));
    return result;
  }

  int positionOf(String text, [int? offset]) {
    var target = -1;
    editor.state.doc.descendants((node, position, parent, index) {
      if (target >= 0) return false;
      if (node.isText && node.text!.contains(text)) {
        target = position + node.text!.indexOf(text) + (offset ?? text.length);
        return false;
      }
      return true;
    });
    if (target < 0) throw StateError('text "$text" not found');
    return target;
  }

  void placeCursor(String text, [int? offset]) {
    editor.dispatch(editor.state.transaction.setSelection(pm.TextSelection.create(editor.state.doc, positionOf(text, offset))));
  }

  RenderTextBlock textBlockContaining(String text) {
    for (final block in view.registry.textBlocks) {
      if (block.node.textBetween(0, block.node.content.size, null, '￼').contains(text)) return block;
    }
    throw StateError('no text block contains "$text"');
  }

  Offset offsetOf(String text, {int? offset}) {
    final block = textBlockContaining(text);
    final local = block.node.textBetween(0, block.node.content.size, null, '￼').indexOf(text) + (offset ?? 0);
    final rect = block.caretRect(local);
    return block.localToGlobal(rect.centerLeft + const Offset(1, 0));
  }

  Future<void> focus() async {
    if (!view.focusNode.hasFocus) {
      view.focusNode.requestFocus();
      await tester.pump();
    }
  }

  Future<void> click(Offset position, {PointerDeviceKind kind = PointerDeviceKind.mouse}) async {
    final gesture = await tester.startGesture(position, kind: kind);
    await gesture.up();
    if (kind == PointerDeviceKind.mouse) await gesture.removePointer();
  }

  Future<void> tapText(String text, {int? offset, PointerDeviceKind kind = PointerDeviceKind.mouse}) async {
    await click(offsetOf(text, offset: offset), kind: kind);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> sendDeltas(List<Map<String, Object?>> deltas) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(MethodCall('TextInputClient.updateEditingStateWithDeltas', <Object?>[
        -1,
        {'deltas': deltas},
      ])),
      (data) {},
    );
    await tester.pump();
  }

  static Map<String, Object?> delta(String oldText, String text, int start, int end, {int? selection, TextRange composing = TextRange.empty}) => {
        'oldText': oldText,
        'deltaText': text,
        'deltaStart': start,
        'deltaEnd': end,
        'selectionBase': selection ?? start + text.length,
        'selectionExtent': selection ?? start + text.length,
        'selectionAffinity': 'TextAffinity.downstream',
        'selectionIsDirectional': false,
        'composingBase': composing.start,
        'composingExtent': composing.end,
      };

  Future<void> typeText(String text) async {
    await focus();
    for (final character in text.characters) {
      final value = view.input.value;
      final selection = value.selection;
      await sendDeltas([delta(value.text, character, selection.start, selection.end)]);
    }
  }

  Future<void> compose(String text, {bool commit = false}) async {
    await focus();
    final value = view.input.value;
    final composing = value.composing.isValid ? value.composing : TextRange.collapsed(value.selection.start);
    final next = composing.start + text.length;
    await sendDeltas([
      delta(value.text, text, composing.start, composing.end, selection: next, composing: commit ? TextRange.empty : TextRange(start: composing.start, end: next)),
    ]);
  }

  Future<void> deleteBackward() async {
    await focus();
    final value = view.input.value;
    final selection = value.selection;
    final start = selection.isCollapsed ? selection.start - 1 : selection.start;
    if (start < 0) return;
    await sendDeltas([delta(value.text, '', start, selection.end, selection: start)]);
  }

  Future<void> pressKey(LogicalKeyboardKey key, {bool meta = false, bool shift = false, bool alt = false, bool control = false}) async {
    final modifiers = [
      if (meta) LogicalKeyboardKey.metaLeft,
      if (control) LogicalKeyboardKey.controlLeft,
      if (alt) LogicalKeyboardKey.altLeft,
      if (shift) LogicalKeyboardKey.shiftLeft,
    ];
    for (final modifier in modifiers) {
      await tester.sendKeyDownEvent(modifier);
    }
    await tester.sendKeyEvent(key);
    for (final modifier in modifiers.reversed) {
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.pump();
  }

  Future<void> modKey(LogicalKeyboardKey key, {bool shift = false, bool alt = false}) {
    final apple = defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;
    return pressKey(key, meta: apple, control: !apple, shift: shift, alt: alt);
  }

  Future<void> dragSelect(String from, String to, {int? toOffset}) async {
    final start = offsetOf(from);
    final end = offsetOf(to, offset: toOffset ?? to.length);
    final gesture = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await tester.pump();
    const steps = 6;
    for (var step = 1; step <= steps; step++) {
      await gesture.moveTo(Offset.lerp(start, end, step / steps)!);
      await tester.pump();
    }
    await gesture.up();
    await gesture.removePointer();
    await tester.pump();
  }

  Future<TestGesture> hover(Offset position) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(position);
    await tester.pump();
    return gesture;
  }
}

Future<EditorHarness> pumpEditor(
  WidgetTester tester, {
  Map<String, Object?>? value,
  FotionEditor? widget,
  Size surface = const Size(1000, 3000),
  EdgeInsets viewInsets = EdgeInsets.zero,
  EdgeInsets padding = EdgeInsets.zero,
  bool insetsRemoved = false,
  ScrollViewKeyboardDismissBehavior keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
}) async {
  EditorView.caretBlinking = false;
  tester.view.physicalSize = surface;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final notifier = ValueNotifier<FotionEditor>(widget ?? FotionEditor(value: value, services: FotionTester.services, today: FotionTester.today));
  addTearDown(notifier.dispose);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: surface, viewInsets: viewInsets, padding: padding),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => MediaQuery.removeViewInsets(
                context: context,
                removeBottom: insetsRemoved,
                child: SingleChildScrollView(
                  keyboardDismissBehavior: keyboardDismissBehavior,
                  child: ValueListenableBuilder<FotionEditor>(valueListenable: notifier, builder: (context, editor, child) => editor),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  return EditorHarness(tester, notifier);
}

Future<void> withPlatform(TargetPlatform platform, Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}
