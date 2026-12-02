import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/core/editor.dart';
import 'package:fotion/src/format/sanitize.dart';

import 'helpers.dart';

void main() {
  final document = (jsonDecode(File('test/fixtures/document.json').readAsStringSync()) as Map).cast<String, Object?>();

  group('document format', () {
    test('loads the fixture without changes', () {
      final editor = TestEditor.create(content: document);
      expect(editor.getJson(), equals(document));
    });

    test('round-trips the fixture through HTML', () {
      final editor = TestEditor.create(content: document);
      final second = TestEditor.create(content: editor.getHtml());
      expect(second.getJson(), equals(document));
    });

    test('matches the golden markdown export', () {
      final editor = TestEditor.create(content: document);
      expect(editor.getRawMarkdown(), File('test/fixtures/document.md').readAsStringSync());
    });

    test('matches the golden HTML export', () {
      final editor = TestEditor.create(content: document);
      expect(editor.getHtml(), File('test/fixtures/document.html').readAsStringSync());
    });

    test('keeps styling out of link marks', () {
      final editor = TestEditor.create(content: '<p><a href="https://a.pl" class="x" target="_self" rel="nofollow">a</a></p>');
      final paragraph = (editor.getJson()['content'] as List).first as Map;
      final link = ((paragraph['content'] as List).first as Map)['marks'] as List;
      expect(link.first, {
        'type': 'link',
        'attrs': {'href': 'https://a.pl', 'title': null},
      });
      expect(editor.getHtml(), contains('target="_blank"'));
    });

    test('stores colors as tokens and ignores pasted inline colors', () {
      final editor = TestEditor.create(content: '<p><span style="color: #ff0000">a</span><span data-text-color="blue">b</span><mark>c</mark></p>');
      final nodes = ((editor.getJson()['content'] as List).first as Map)['content'] as List;
      expect((nodes[0] as Map)['marks'], isNull);
      expect((nodes[1] as Map)['marks'], [
        {'type': 'textColor', 'attrs': {'color': 'blue'}},
      ]);
      expect((nodes[2] as Map)['marks'], [
        {'type': 'highlight', 'attrs': {'color': 'yellow'}},
      ]);
    });

    test('rejects unknown color tokens', () {
      final editor = TestEditor.create(content: '<p><span data-text-color="#123456">a</span></p>');
      final nodes = ((editor.getJson()['content'] as List).first as Map)['content'] as List;
      expect((nodes[0] as Map)['marks'], [
        {'type': 'textColor', 'attrs': {'color': 'default'}},
      ]);
    });

    test('assigns unique ids to every block', () {
      final editor = TestEditor.create(content: '<p>a</p><ul><li><p>b</p></li></ul><blockquote><p>c</p></blockquote>');
      final ids = <Object?>[];
      editor.state.doc.descendants((node, position, parent, index) {
        if (node.isBlock) ids.add(node.attrs['id']);
        return null;
      });
      expect(ids.every((id) => id is String && id.isNotEmpty), isTrue);
      expect(ids.toSet().length, ids.length);
    });

    test('regenerates duplicated ids on paste', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [TestEditor.paragraph('a', {'id': 'same'})],
      });
      editor.chain().insertContentAt(editor.state.doc.content.size, TestEditor.paragraph('b', {'id': 'same'})).run();
      final ids = <Object?>[];
      editor.state.doc.forEach((node, offset, index) => ids.add(node.attrs['id']));
      expect(ids.toSet().length, ids.length);
    });

    test('exports empty paragraphs without html entities and collapses blank runs', () {
      final editor = TestEditor.create(content: TestEditor.paragraphs(['a', '', '', 'b', '']));
      final markdown = editor.getMarkdown();
      expect(markdown, isNot(contains('&nbsp;')));
      expect(markdown, 'a\n\nb');
    });

    test('keeps image dimensions', () {
      final editor = TestEditor.create(content: {
        'type': 'doc',
        'content': [
          {'type': 'image', 'attrs': {'src': 'a.png', 'width': 300, 'height': 200}},
        ],
      });
      final attrs = ((editor.getJson()['content'] as List).first as Map)['attrs'] as Map;
      expect(attrs['width'], 300);
      expect(attrs['height'], 200);
    });

    test('parses markdown content', () {
      final editor = TestEditor.create();
      editor.setContent('# Title\n\n- [x] done\n\n**bold**', format: ContentFormat.markdown);
      expect(TestEditor.stripIds(editor.getJson()), {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [
              {'type': 'text', 'text': 'Title'},
            ],
          },
          {
            'type': 'taskList',
            'content': [
              {
                'type': 'taskItem',
                'attrs': {'checked': true},
                'content': [
                  {
                    'type': 'paragraph',
                    'content': [
                      {'type': 'text', 'text': 'done'},
                    ],
                  },
                ],
              },
            ],
          },
          {
            'type': 'paragraph',
            'content': [
              {
                'type': 'text',
                'marks': [
                  {'type': 'bold'},
                ],
                'text': 'bold',
              },
            ],
          },
        ],
      });
    });
  });

  group('unknown content', () {
    final unknownDocument = <String, Object?>{
      'type': 'doc',
      'content': [
        {
          'type': 'paragraph',
          'attrs': {'id': 'p-1'},
          'content': [
            {'type': 'text', 'text': 'a'},
            {'type': 'sparkle', 'attrs': {'size': 3}},
          ],
        },
        {
          'type': 'chart',
          'attrs': {'id': 'c-1', 'series': [1, 2, 3]},
        },
        {
          'type': 'paragraph',
          'attrs': {'id': 'p-2'},
          'content': [
            {
              'type': 'text',
              'marks': [
                {'type': 'glow'},
              ],
              'text': 'g',
            },
          ],
        },
      ],
    };

    test('wraps unknown nodes and marks instead of dropping the document', () {
      final editor = TestEditor.create();
      final sanitized = ContentSanitizer.sanitize(unknownDocument, editor.schema);
      expect(ContentSanitizer.containsUnsupported(sanitized), isTrue);
      final content = sanitized['content'] as List;
      expect((content[1] as Map)['type'], 'unsupported');
      expect((((content[0] as Map)['content'] as List)[1] as Map)['type'], 'unsupportedInline');
      expect((((content[2] as Map)['content'] as List)[0] as Map)['type'], 'unsupportedInline');
    });

    test('restores original data on export', () {
      final editor = TestEditor.create(content: unknownDocument);
      expect(editor.getText(), contains('a'));
      expect(editor.getJson(), equals(unknownDocument));
    });

    test('keeps unknown data intact while the user edits around it', () {
      final editor = TestEditor.create(content: unknownDocument);
      editor.chain().insertContentAt(1, 'x').run();
      final restored = editor.getJson()['content'] as List;
      final original = unknownDocument['content'] as List;
      expect(restored[1], equals(original[1]));
      expect(restored[2], equals(original[2]));
    });
  });
}
