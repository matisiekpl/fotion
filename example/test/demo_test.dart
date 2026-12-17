import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion_example/app.dart';
import 'package:fotion_example/settings.dart';
import 'package:fotion_example/upload.dart';
import 'package:fotion_example/widgets/controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePlatform {
  static final List<String> launched = [];
  static final List<UploadFile> files = [];

  static Future<void> launch(String url) async => launched.add(url);

  static Future<List<UploadFile>> pick(UploadKind kind) async => files.isEmpty ? const [] : [files.removeAt(0)];

  static ImageProvider image(String src) => MemoryImage(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='));

  static Future<String> emoji(String locale) async => File('../assets/emoji/${locale == 'pl' ? 'pl' : 'en'}.json').readAsStringSync();

  static FotionServices services() => FotionServices(
        launcher: launch,
        filePicker: pick,
        imageProvider: image,
        emojiLoader: emoji,
        preferences: MemoryPreferences(),
      );
}

Future<void> pumpDemo(WidgetTester tester, {Size size = const Size(1400, 2400)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(DemoApp(key: UniqueKey(), services: FakePlatform.services()));
  await tester.pump();
  await tester.pump();
}

Future<void> unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

Color pageColor(WidgetTester tester) => tester.widget<ColoredBox>(find.byKey(const ValueKey('demo'))).color;

FotionEditorState editorIn(WidgetTester tester, String key) => tester.state<FotionEditorState>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(FotionEditor), matchRoot: true).first);

Future<void> navigate(WidgetTester tester, String section) async {
  if (find.byKey(const ValueKey('drawer')).hitTestable().evaluate().isEmpty) await openSettings(tester);
  await tester.tap(find.byKey(ValueKey('nav-$section')));
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('menu')));
  await tester.pumpAndSettle();
}

Future<void> choose(WidgetTester tester, String select, String option) async {
  await tester.tap(find.byKey(ValueKey(select)));
  await tester.pump();
  await tester.pump();
  await tester.tap(find.byKey(ValueKey('option-$option')));
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('follows the system theme by default and remembers theme and locale', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpDemo(tester);
    await openSettings(tester);
    expect(find.descendant(of: find.byKey(const ValueKey('theme')), matching: find.text('system')), findsOneWidget);
    expect(pageColor(tester), const Color(0xFF111111));
    expect(editorIn(tester, 'main-editor').rootClasses, contains('votion--dark'));
    await choose(tester, 'locale', 'pl');
    await choose(tester, 'theme', 'light');
    expect(pageColor(tester), const Color(0xFFF7F7F5));
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(DemoSettings.themeKey), 'light');
    expect(preferences.getString(DemoSettings.localeKey), 'pl');
    await unmount(tester);
    await pumpDemo(tester);
    expect(find.descendant(of: find.byKey(const ValueKey('theme')), matching: find.text('light')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('locale')), matching: find.text('pl')), findsOneWidget);
    expect(pageColor(tester), const Color(0xFFF7F7F5));
    expect(editorIn(tester, 'main-editor').widget.locale, FotionLocale.pl);
    expect(find.descendant(of: find.byType(DemoHeader), matching: find.text('Edytor')), findsOneWidget);
    expect(editorIn(tester, 'main-editor').rootClasses, contains('votion--light'));
    await unmount(tester);
  });

  testWidgets('opens on the editor alone and reaches every section from the drawer', (tester) async {
    await pumpDemo(tester);
    expect(find.byKey(const ValueKey('main-editor')), findsOneWidget);
    expect(find.text('Weekly sync', findRichText: true), findsOneWidget);
    for (final key in ['inline-section', 'collaboration-section', 'markdown', 'json']) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    expect(find.descendant(of: find.byType(IndexedStack), matching: find.byType(Scrollable)), findsOneWidget);
    for (final (section, keys) in [
      ('fields', ['inline-section', 'visit-editor', 'field-note', 'field-owner', 'field-due', 'field-reviewers']),
      ('collaboration', ['collaboration-section', 'peer-a', 'peer-b']),
      ('markdown', ['markdown']),
      ('json', ['json']),
      ('editor', ['main-section', 'main-editor']),
    ]) {
      await navigate(tester, section);
      for (final key in keys) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      expect(find.descendant(of: find.byType(IndexedStack), matching: find.byType(Scrollable)), findsOneWidget, reason: section);
      expect(find.byKey(const ValueKey('drawer')).hitTestable(), findsNothing);
    }
    await navigate(tester, 'collaboration');
    expect(find.text('Two editors bound to two Y.Doc instances synced in memory.'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('closes the drawer on a barrier tap without changing the section', (tester) async {
    await pumpDemo(tester, size: const Size(390, 844));
    await openSettings(tester);
    expect(find.byKey(const ValueKey('drawer')).hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(380, 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('drawer')).hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('main-editor')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('typing in the main editor updates the markdown panel and history buttons', (tester) async {
    await pumpDemo(tester);
    final controller = editorIn(tester, 'main-editor').controller;
    final title = controller.editor.state.doc.firstChild!.nodeSize - 1;
    controller.focus(title);
    await tester.pump();
    controller.editor.insertText(' notes');
    await tester.pump();
    await tester.pump();
    expect(controller.canUndo.value, isTrue);
    await navigate(tester, 'markdown');
    expect(tester.widget<Text>(find.byKey(const ValueKey('markdown'))).data, contains('# Weekly sync notes'));
    await navigate(tester, 'json');
    expect(tester.widget<Text>(find.byKey(const ValueKey('json'))).data, contains('Weekly sync notes'));
    await navigate(tester, 'editor');
    await tester.tap(find.byKey(const ValueKey('main-undo')));
    await tester.pump();
    expect(controller.editor.state.doc.firstChild!.textContent, 'Weekly sync');
    await navigate(tester, 'markdown');
    expect(tester.widget<Text>(find.byKey(const ValueKey('markdown'))).data, isNot(contains('notes')));
    await unmount(tester);
  });

  testWidgets('syncs typing between the collaboration peers', (tester) async {
    await pumpDemo(tester);
    await navigate(tester, 'collaboration');
    final web = editorIn(tester, 'peer-a').controller;
    final phone = editorIn(tester, 'peer-b').controller;
    web.focus(1);
    await tester.pump();
    web.editor.insertText('Hello from web');
    await tester.pump();
    await tester.pump();
    expect(phone.editor.state.doc.textContent, 'Hello from web');
    await unmount(tester);
  });

  testWidgets('submitting a document field updates the submitted line', (tester) async {
    await pumpDemo(tester);
    await navigate(tester, 'fields');
    final note = tester.state<FotionInlineState>(find.descendant(of: find.byKey(const ValueKey('field-note')), matching: find.byType(FotionInline))).controller;
    note.focus(1);
    await tester.pump();
    await tester.pump();
    note.editor.insertText('First');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('inline-submitted'))).data, 'Note: 1 nodes');
    await unmount(tester);
  });

  testWidgets('toggles editable for the main editor', (tester) async {
    await pumpDemo(tester);
    await openSettings(tester);
    await tester.tap(find.byKey(const ValueKey('editable')));
    await tester.pump();
    await navigate(tester, 'editor');
    expect(editorIn(tester, 'main-editor').readOnly, isTrue);
    await navigate(tester, 'collaboration');
    expect(editorIn(tester, 'peer-a').readOnly, isFalse);
    await unmount(tester);
  });

  testWidgets('places the header below the top safe area', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 47);
    await pumpDemo(tester);
    expect(tester.getTopLeft(find.byKey(const ValueKey('menu'))).dy, greaterThanOrEqualTo(47));
    await unmount(tester);
  });

  testWidgets('fills the screen below the header with the editor page', (tester) async {
    await pumpDemo(tester, size: const Size(390, 3000));
    expect(tester.getBottomLeft(find.byKey(const ValueKey('main-section'))).dy, 3000);
    await unmount(tester);
  });

  testWidgets('lays out the sections without overflow on a 390 wide phone', (tester) async {
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      await pumpDemo(tester, size: const Size(390, 844));
      for (final section in ['fields', 'collaboration', 'markdown', 'json', 'editor']) {
        await navigate(tester, section);
      }
      await openSettings(tester);
    } finally {
      FlutterError.onError = previous;
    }
    expect([for (final error in errors) error.exceptionAsString()], isEmpty);
    await unmount(tester);
  });

  testWidgets('a long person name in a narrow document field shortens instead of overflowing', (tester) async {
    await pumpDemo(tester, size: const Size(390, 844));
    await navigate(tester, 'fields');
    final reviewers = tester.state<FotionInlineState>(find.descendant(of: find.byKey(const ValueKey('field-reviewers')), matching: find.byType(FotionInline))).controller;
    reviewers.focus(1);
    await tester.pump();
    reviewers.editor.chain().insertContent({
      'type': 'person',
      'attrs': {'personId': 'margaret', 'name': 'Margaret Hamilton-Lovelace Hopper', 'status': 'confirmed', 'role': 'Owner'},
    }).run();
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(reviewers.getText(), contains('Margaret'));
    await unmount(tester);
  });

  testWidgets('scrolling the editor page to the end keeps the last block in the lower half of a phone screen', (tester) async {
    await pumpDemo(tester, size: const Size(390, 844));
    final position = tester.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('main-section')), matching: find.byType(Scrollable))).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(tester.getRect(find.textContaining('Can we move', findRichText: true)).bottom, greaterThan(844 * 0.5));
    await unmount(tester);
  });

  test('a picked file with a path uploads as a file URI without reading its bytes', () async {
    final file = UploadFile(name: 'clip.mov', size: 50000000, mimeType: 'video/quicktime', path: '/tmp/clip.mov', reader: () => throw StateError('read'));
    final result = await DemoUpload.handle(file, UploadContext(UploadKind.video, CancellationToken(), (fraction) {}));
    expect(result.src, 'file:///tmp/clip.mov');
  });

  testWidgets('the demo input keyboard follows the theme', (tester) async {
    for (final (data, appearance) in [(FotionThemeData.dark, 'Brightness.dark'), (FotionThemeData.light, 'Brightness.light')]) {
      await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: FotionTheme(key: UniqueKey(), data: data, child: DemoInput(placeholder: 'Search', onChanged: (value) {}))));
      tester.testTextInput.log.clear();
      await tester.showKeyboard(find.byType(EditableText));
      final call = tester.testTextInput.log.lastWhere((call) => call.method == 'TextInput.setClient');
      expect(((call.arguments as List)[1] as Map)['keyboardAppearance'], appearance);
    }
  });
}
