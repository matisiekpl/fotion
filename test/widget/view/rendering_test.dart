import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/state/state.dart' as pm;

import '../support.dart';

TextSpan? spanWithText(InlineSpan root, String text) {
  TextSpan? found;
  root.visitChildren((span) {
    if (found == null && span is TextSpan && span.text == text) found = span;
    return found == null;
  });
  return found;
}

RichText richTextIn(WidgetTester tester, String id) => tester.widget<RichText>(find.descendant(of: find.byKey(FotionKeys.block(id)), matching: find.byType(RichText)).first);

TextStyle resolvedStyle(WidgetTester tester, String id, String text) {
  final root = richTextIn(tester, id).text;
  TextStyle style = root.style ?? const TextStyle();
  final path = <TextSpan>[];
  bool visit(InlineSpan span) {
    if (span is! TextSpan) return false;
    path.add(span);
    if (span.text == text) return true;
    for (final child in span.children ?? const <InlineSpan>[]) {
      if (visit(child)) return true;
    }
    path.removeLast();
    return false;
  }

  visit(root);
  for (final span in path) {
    style = style.merge(span.style);
  }
  return style;
}

Finder richText(String text) => find.text(text, findRichText: true);

void main() {
  group('document fixture', () {
    testWidgets('renders every block type by key', (tester) async {
      await pumpEditor(tester, value: FotionTester.fixture());
      for (final id in [
        'b-01', 'b-02', 'b-03', 'b-04', 'b-05', 'b-07', 'b-09', 'b-10', 'b-12', 'b-13', 'b-15', 'b-17', 'b-18', 'b-20', 'b-22', 'b-24', 'b-25', 'b-26', 'b-27', 'b-28', 'b-29', 'b-30', 'b-31', 'b-32', 'b-34', 'b-35', 'b-date', 'b-33',
      ]) {
        expect(find.byKey(FotionKeys.block(id)), findsOneWidget, reason: id);
      }
      for (final text in ['Heading one', 'Heading four', 'Bullet', 'Parent', 'Child', 'First', 'Second', 'Done', 'Todo', 'Toggle title', 'Quoted', 'Careful', 'const value = 1']) {
        expect(richText(text), findsOneWidget, reason: text);
      }
      expect(find.text('report.pdf'), findsOneWidget);
      expect(find.text('2.0 KB'), findsOneWidget);
      expect(find.text('clip.mp4'), findsOneWidget);
      expect(find.text('Upload an image'), findsOneWidget);
      expect(find.text('⚠️'), findsOneWidget);
      expect(find.byKey(FotionKeys.checkbox('b-18')), findsOneWidget);
      expect(find.byKey(FotionKeys.toggle('b-22')), findsOneWidget);
      expect(find.byKey(FotionKeys.calloutIcon('b-26')), findsOneWidget);
      expect(find.byKey(FotionKeys.youtubePlay('b-32')), findsOneWidget);
    });

    testWidgets('draws list markers by type and depth', (tester) async {
      await pumpEditor(tester, value: FotionTester.fixture());
      expect(find.descendant(of: find.byKey(FotionKeys.block('b-05')), matching: find.text('•')), findsOneWidget);
      expect(find.descendant(of: find.byKey(FotionKeys.block('b-10')), matching: find.text('◦')), findsOneWidget);
      expect(find.descendant(of: find.byKey(FotionKeys.block('b-13')), matching: find.text('1.')), findsOneWidget);
      expect(find.descendant(of: find.byKey(FotionKeys.block('b-15')), matching: find.text('2.')), findsOneWidget);
    });

    testWidgets('maps marks to text styles', (tester) async {
      await pumpEditor(tester, value: FotionTester.fixture());
      expect(resolvedStyle(tester, 'b-03', 'bold').fontWeight, FontWeight.w600);
      expect(resolvedStyle(tester, 'b-03', 'italic').fontStyle, FontStyle.italic);
      expect(resolvedStyle(tester, 'b-03', 'underline').decoration, TextDecoration.underline);
      expect(resolvedStyle(tester, 'b-03', 'strike').decoration, TextDecoration.lineThrough);
      final code = resolvedStyle(tester, 'b-03', 'code');
      expect(code.color, FotionThemeData.inlineCode);
      expect(code.backgroundColor, FotionThemeData.inlineCodeBackground);
      expect(code.fontSize, closeTo(13.6, 0.01));
      final link = resolvedStyle(tester, 'b-03', 'link');
      expect(link.decoration, TextDecoration.underline);
      expect(link.decorationColor, FotionThemeData.light.textTertiary);
      expect(resolvedStyle(tester, 'b-03', 'red').color, FotionThemeData.light.textColor(ColorToken.red));
      expect(resolvedStyle(tester, 'b-03', 'marked').backgroundColor, FotionThemeData.light.backgroundColor(ColorToken.yellow));
    });

    testWidgets('applies typography to headings, code and checked tasks', (tester) async {
      await pumpEditor(tester, value: FotionTester.fixture());
      final first = richTextIn(tester, 'b-01').text.style!;
      expect(first.fontSize, closeTo(30, 0.01));
      expect(first.fontWeight, FontWeight.w600);
      expect(richTextIn(tester, 'b-02').text.style!.fontSize, closeTo(17.6, 0.01));
      expect(richTextIn(tester, 'b-28').text.style!.fontSize, closeTo(13.6, 0.01));
      final done = richTextIn(tester, 'b-19').text.style!;
      expect(done.decoration, TextDecoration.lineThrough);
      expect(done.color, FotionThemeData.light.textTertiary);
      expect(richTextIn(tester, 'b-21').text.style!.decoration, isNot(TextDecoration.lineThrough));
    });

    testWidgets('colors the callout and draws the quote border', (tester) async {
      await pumpEditor(tester, value: FotionTester.fixture());
      final callout = tester.widget<Container>(find.descendant(of: find.byKey(FotionKeys.block('b-26')), matching: find.byType(Container)).first);
      expect((callout.decoration! as BoxDecoration).color, FotionThemeData.light.backgroundColor(ColorToken.red));
      final quote = tester.widget<Container>(find.descendant(of: find.byKey(FotionKeys.block('b-24')), matching: find.byType(Container)).first);
      final border = (quote.decoration! as BoxDecoration).border! as Border;
      expect(border.left.width, 3);
    });

    testWidgets('shows dates as chips with an at sign', (tester) async {
      await pumpEditor(tester, value: FotionTester.fixture());
      expect(richText('@Dec 5, 2026, 09:30'), findsOneWidget);
      expect(richText('@Jan 10, 2027'), findsOneWidget);
    });

    testWidgets('renders resize handles for selected images and keeps the size attributes', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.fixture());
      expect(find.byKey(FotionKeys.resizeHandle('right')), findsNothing);
      final image = harness.controller.nodes.findNodeById('b-30')!;
      harness.editor.dispatch(harness.editor.state.transaction.setSelection(pm.NodeSelection.create(harness.editor.state.doc, image.position)));
      await tester.pump();
      for (final side in ['left', 'right', 'bottom-left', 'bottom-right']) {
        expect(find.byKey(FotionKeys.resizeHandle(side)), findsOneWidget, reason: side);
      }
      expect(find.byKey(FotionKeys.selectionOverlay('b-30')), findsOneWidget);
      expect(image.node.attrs['width'], 640);
      expect(image.node.attrs['height'], 480);
    });
  });

  group('dates', () {
    Map<String, Object?> dated(String date, String? time) => {
          'type': 'doc',
          'content': [
            {
              'type': 'paragraph',
              'content': [
                {
                  'type': 'date',
                  'attrs': {'date': date, 'time': time},
                },
              ],
            },
          ],
        };

    testWidgets('uses relative labels near today', (tester) async {
      await pumpEditor(tester, value: dated('2026-11-28', null));
      expect(richText('@Today'), findsOneWidget);
    });

    testWidgets('adds the time to relative labels', (tester) async {
      await pumpEditor(tester, value: dated('2026-11-29', '09:00'));
      expect(richText('@Tomorrow, 09:00'), findsOneWidget);
    });

    testWidgets('formats absolute dates', (tester) async {
      await pumpEditor(tester, value: dated('2031-12-05', null));
      expect(richText('@Dec 5, 2031'), findsOneWidget);
    });
  });

  group('unknown content', () {
    testWidgets('shows an unsupported chip', (tester) async {
      await pumpEditor(tester, value: {
        'type': 'doc',
        'content': [
          {
            'type': 'chart',
            'attrs': {'id': 'c-1'},
          },
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'after'},
            ],
          },
        ],
      });
      expect(find.text('Unsupported block: chart'), findsOneWidget);
    });
  });

  group('theme', () {
    testWidgets('applies light and dark tokens', (tester) async {
      final harness = await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['hello']), theme: FotionThemeMode.dark, services: FotionTester.services));
      expect(find.byWidgetPredicate((widget) => widget is ColoredBox && widget.color == FotionThemeData.dark.background), findsOneWidget);
      expect(tester.widget<RichText>(richText('hello')).text.style!.color, FotionThemeData.dark.text);
      expect(harness.state.rootClasses, contains('votion--dark'));
      await harness.update(FotionEditor(value: FotionTester.paragraphs(['hello']), theme: FotionThemeMode.light, services: FotionTester.services));
      expect(tester.widget<RichText>(richText('hello')).text.style!.color, FotionThemeData.light.text);
      expect(harness.state.rootClasses, contains('votion--light'));
    });

    testWidgets('follows the inherited brightness in auto mode', (tester) async {
      await pumpEditor(tester, widget: FotionEditor(value: FotionTester.paragraphs(['hello']), services: FotionTester.services));
      expect(tester.widget<RichText>(richText('hello')).text.style!.color, FotionThemeData.light.text);
    });
  });

  group('caret', () {
    testWidgets('the caret after a trailing space at the end of a paragraph spans the text line', (tester) async {
      final harness = await pumpEditor(tester, value: FotionTester.paragraphs(['tes ']));
      final block = harness.textBlockContaining('tes ');
      final inside = block.caretRect(2);
      final end = block.caretRect(4);
      expect(end.top, inside.top);
      expect(end.height, inside.height);
      expect(end.left, greaterThan(block.caretRect(3).left));
    });
  });

  group('block text', () {
    testWidgets('read only block text lines up with an editable line of the same block layout', (tester) async {
      Widget row(Widget child) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const SizedBox(width: 88), const SizedBox(width: 8), Expanded(child: child)]);
      final live = FotionBlock(name: 'live', widgetBuilder: (context, block) => row(const FotionBlockText(TextSpan(text: 'hello world'))));
      final line = FotionBlock(name: 'line', content: BlockContent.inline, widgetBuilder: (context, block) => row(const FotionBlockContent()));
      await pumpEditor(
        tester,
        widget: FotionEditor(
          value: {
            'type': 'doc',
            'content': [
              {'type': 'live'},
              {
                'type': 'line',
                'content': [
                  {'type': 'text', 'text': 'hello world'},
                ],
              },
            ],
          },
          blocks: [live, line],
          services: FotionTester.services,
        ),
      );
      final texts = find.text('hello world', findRichText: true);
      expect(texts, findsNWidgets(2));
      final readOnly = tester.getRect(texts.at(0));
      final editable = tester.getRect(texts.at(1));
      expect(readOnly.left, editable.left);
      expect(readOnly.size, editable.size);
      final rows = find.byType(Row);
      expect(tester.getRect(rows.at(1)).top - tester.getRect(rows.at(0)).top, tester.getSize(rows.at(0)).height + 2);
      expect(tester.getSize(rows.at(0)).height, tester.getSize(rows.at(1)).height);
    });
  });

  group('inline blocks', () {
    testWidgets('a chip with its own text keeps the paragraph line height', (tester) async {
      final badge = FotionBlock(
        name: 'badge',
        kind: BlockKind.inline,
        widgetBuilder: (context, block) => const Padding(
          padding: EdgeInsets.symmetric(vertical: 2),
          child: Text('Badge', style: TextStyle(fontSize: 15)),
        ),
      );
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: {
            'type': 'doc',
            'content': [
              {
                'type': 'paragraph',
                'content': [
                  {'type': 'badge'},
                  {'type': 'text', 'text': ' with'},
                ],
              },
              {
                'type': 'paragraph',
                'content': [
                  {'type': 'text', 'text': 'plain'},
                ],
              },
            ],
          },
          blocks: [badge],
          services: FotionTester.services,
        ),
      );
      expect(harness.textBlockContaining(' with').size.height, harness.textBlockContaining('plain').size.height);
    });

    testWidgets('the caret after a trailing space before a wrapped chip spans the text line', (tester) async {
      final badge = FotionBlock(
        name: 'badge',
        kind: BlockKind.inline,
        widgetBuilder: (context, block) => const Padding(
          padding: EdgeInsets.symmetric(vertical: 2),
          child: SizedBox(width: 400, child: Text('Badge', style: TextStyle(fontSize: 12))),
        ),
      );
      const text = 'No kurwa, no! Co ty gadasz? ';
      final harness = await pumpEditor(
        tester,
        widget: FotionEditor(
          value: {
            'type': 'doc',
            'content': [
              {
                'type': 'paragraph',
                'content': [
                  {'type': 'text', 'text': text},
                  {'type': 'badge'},
                ],
              },
            ],
          },
          blocks: [badge],
          services: FotionTester.services,
        ),
      );
      final block = harness.textBlockContaining(text);
      final inside = block.caretRect(text.length - 1);
      final end = block.caretRect(text.length);
      expect(end.top, inside.top);
      expect(end.height, inside.height);
      expect(end.left, greaterThan(inside.left));
    });
  });
}
