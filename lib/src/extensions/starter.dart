import 'package:html/dom.dart' as dom;

import '../commands/commands.dart';
import '../commands/list.dart';
import '../core/chain.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../format/markdown_serializer.dart';
import '../format/spec.dart';
import '../input/rules.dart';
import '../model/model.dart';
import '../state/gap_cursor.dart';
import '../state/state.dart';
import '../theme/colors.dart';
import '../transform/transform.dart';
import 'links.dart';
import 'media.dart';
import 'rules.dart';

class StarterExtensions {
  static HtmlOutput element(String tag, Node node, [Map<String, String?> attributes = const {}, bool hole = true]) {
    return HtmlOutput(tag, {...HtmlOutput.idAttributes(node), ...attributes}, hole ? const [HtmlOutput.hole] : const []);
  }

  static FotionExtension document({String content = 'block+'}) {
    return FotionExtension(
      name: 'doc',
      nodes: {
        'doc': NodeSpec(
          content: content,
          extra: {NodeFormat.key: NodeFormat(toMarkdown: (node, serializer, context) => node.childCount == 0 ? '' : serializer.renderChildren(node, '\n\n'))},
        ),
      },
    );
  }

  static final FotionExtension text = FotionExtension(name: 'text', nodes: {'text': const NodeSpec(group: 'inline')});

  static final FotionExtension paragraph = FotionExtension(
    name: 'paragraph',
    priority: 1000,
    nodes: {
      'paragraph': NodeSpec(
        content: 'inline*',
        group: 'block',
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('p', node),
            parseRules: const [HtmlParseRule('p')],
            toMarkdown: (node, serializer, context) => serializer.renderChildren(node),
          ),
        },
      ),
    },
  );

  static final FotionExtension headingExtension = FotionExtension(
    name: 'heading',
    nodes: {
      'heading': NodeSpec(
        content: 'inline*',
        group: 'block',
        defining: true,
        attrs: const {'level': AttributeSpec(defaultValue: 1)},
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('h${node.attrs['level']}', node),
            parseRules: [for (var level = 1; level <= 6; level++) HtmlParseRule('h$level', attributes: (element) => {'level': level})],
            toMarkdown: (node, serializer, context) {
              if (node.childCount == 0) return '';
              final level = node.attrs['level'] is num ? (node.attrs['level'] as num).toInt() : 1;
              return '${'#' * level} ${serializer.renderChildren(node)}';
            },
          ),
        },
      ),
    },
    inputRules: (editor) => [
      for (var level = 1; level <= 6; level++)
        EditorRules.textblock(RegExp('^(#{1,$level})\\s\$'), editor.schema.nodes['heading']!, (match) => {'level': level}),
    ],
    keyboardShortcuts: (editor) => {
      for (var level = 1; level <= 6; level++) 'Mod-Alt-$level': EditorRules.chained(editor, (chain) => chain.toggleNode('heading', 'paragraph', {'level': level})),
    },
  );

  static final FotionExtension blockquote = FotionExtension(
    name: 'blockquote',
    nodes: {
      'blockquote': NodeSpec(
        content: 'block+',
        group: 'block',
        defining: true,
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('blockquote', node),
            parseRules: const [HtmlParseRule('blockquote')],
            toMarkdown: (node, serializer, context) {
              final parts = <String>[];
              for (var index = 0; index < node.childCount; index++) {
                parts.add(serializer.renderChild(node, index).split('\n').map((line) => line.trim().isEmpty ? '>' : '> $line').join('\n'));
              }
              return parts.join('\n>\n');
            },
          ),
        },
      ),
    },
    inputRules: (editor) => [EditorRules.wrapping(RegExp(r'^\s*>\s$'), editor.schema.nodes['blockquote']!)],
    keyboardShortcuts: (editor) => {'Mod-Shift-b': EditorRules.chained(editor, (chain) => chain.toggleWrap('blockquote'))},
  );

  static String listMarkdown(Node node, MarkdownSerializer serializer, MarkdownContext context) {
    return node.childCount == 0 ? '' : serializer.renderChildren(node, '\n');
  }

  static final FotionExtension bulletList = FotionExtension(
    name: 'bulletList',
    nodes: {
      'bulletList': NodeSpec(
        content: 'listItem+',
        group: 'block list',
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('ul', node),
            parseRules: const [HtmlParseRule('ul')],
            toMarkdown: listMarkdown,
          ),
        },
      ),
    },
    inputRules: (editor) => [EditorRules.wrapping(RegExp(r'^\s*([-+*])\s$'), editor.schema.nodes['bulletList']!)],
    keyboardShortcuts: (editor) => {'Mod-Shift-8': EditorRules.chained(editor, (chain) => chain.toggleBulletList())},
  );

  static final FotionExtension orderedList = FotionExtension(
    name: 'orderedList',
    nodes: {
      'orderedList': NodeSpec(
        content: 'listItem+',
        group: 'block list',
        attrs: const {'start': AttributeSpec(defaultValue: 1), 'type': AttributeSpec(defaultValue: null)},
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('ol', node, {
              if (node.attrs['start'] != 1) 'start': node.attrs['start']?.toString(),
              'type': node.attrs['type']?.toString(),
            }),
            parseRules: [
              HtmlParseRule('ol', attributes: (element) => {
                    'start': element.attributes.containsKey('start') ? (int.tryParse(element.attributes['start']!) ?? 1) : 1,
                    'type': element.attributes['type'],
                  }),
            ],
            toMarkdown: listMarkdown,
          ),
        },
      ),
    },
    inputRules: (editor) => [
      EditorRules.wrapping(
        RegExp(r'^(\d+)[.)]\s$'),
        editor.schema.nodes['orderedList']!,
        attributes: (match) => {'start': int.parse(match.group(1)!)},
        joinPredicate: (match, node) => node.childCount + ((node.attrs['start'] as num?) ?? 1).toInt() == int.parse(match.group(1)!),
      ),
    ],
    keyboardShortcuts: (editor) => {'Mod-Shift-7': EditorRules.chained(editor, (chain) => chain.toggleOrderedList())},
  );

  static String listMarker(Object? type, int index) {
    final position = index + 1;
    String alpha(int value) {
      var result = '';
      var number = value;
      while (number > 0) {
        number -= 1;
        result = String.fromCharCode(97 + number % 26) + result;
        number ~/= 26;
      }
      return result;
    }

    String roman(int value) {
      const numerals = [(1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), (90, 'xc'), (50, 'l'), (40, 'xl'), (10, 'x'), (9, 'ix'), (5, 'v'), (4, 'iv'), (1, 'i')];
      var number = value;
      final buffer = StringBuffer();
      for (final (amount, symbol) in numerals) {
        while (number >= amount) {
          buffer.write(symbol);
          number -= amount;
        }
      }
      return buffer.toString();
    }

    return switch (type) {
      'a' => '${alpha(position)}. ',
      'A' => '${alpha(position).toUpperCase()}. ',
      'i' => '${roman(position)}. ',
      'I' => '${roman(position).toUpperCase()}. ',
      _ => '$position. ',
    };
  }

  static final FotionExtension listItem = FotionExtension(
    name: 'listItem',
    nodes: {
      'listItem': NodeSpec(
        content: 'paragraph block*',
        defining: true,
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('li', node),
            parseRules: const [HtmlParseRule('li')],
            toMarkdown: (node, serializer, context) {
              final parent = context.parent;
              var prefix = '- ';
              if (parent != null && parent.type.name == 'orderedList') {
                final start = ((parent.attrs['start'] as num?) ?? 1).toInt();
                prefix = listMarker(parent.attrs['type'], start - 1 + context.index);
              }
              return serializer.renderNested(node, prefix, alignNestedToPrefix: parent?.type.name == 'orderedList');
            },
          ),
        },
      ),
    },
    keyboardShortcuts: (editor) {
      final type = editor.schema.nodes['listItem']!;
      return {
        'Enter': ListCommands.splitListItem(type),
        'Tab': ListCommands.sinkListItem(type),
        'Shift-Tab': ListCommands.liftListItem(type),
      };
    },
  );

  static final FotionExtension taskList = FotionExtension(
    name: 'taskList',
    nodes: {
      'taskList': NodeSpec(
        content: 'taskItem+',
        group: 'block list',
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('ul', node, {'data-type': 'taskList'}),
            parseRules: [HtmlParseRule('ul', matches: (element) => element.attributes['data-type'] == 'taskList', priority: 51)],
            toMarkdown: listMarkdown,
          ),
        },
      ),
    },
    keyboardShortcuts: (editor) => {'Mod-Shift-9': EditorRules.chained(editor, (chain) => chain.toggleTaskList())},
  );

  static final FotionExtension taskItem = FotionExtension(
    name: 'taskItem',
    nodes: {
      'taskItem': NodeSpec(
        content: 'paragraph block*',
        defining: true,
        attrs: const {'checked': AttributeSpec(defaultValue: false)},
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => HtmlOutput('li', {
              ...HtmlOutput.idAttributes(node),
              'data-checked': '${node.attrs['checked'] == true}',
              'data-type': 'taskItem',
            }, [
              HtmlOutput('label', const {}, [
                HtmlOutput('input', {'type': 'checkbox', 'checked': node.attrs['checked'] == true ? 'checked' : null}),
                const HtmlOutput('span'),
              ]),
              const HtmlOutput('div', {}, [HtmlOutput.hole]),
            ]),
            parseRules: [
              HtmlParseRule(
                'li',
                matches: (element) => element.attributes['data-type'] == 'taskItem',
                priority: 51,
                attributes: (element) {
                  final checked = element.attributes['data-checked'];
                  return {'checked': checked == '' || checked == 'true'};
                },
              ),
            ],
            toMarkdown: (node, serializer, context) => serializer.renderNested(node, '- [${node.attrs['checked'] == true ? 'x' : ' '}] ', indentMainContent: true),
          ),
        },
      ),
    },
    inputRules: (editor) => [
      EditorRules.wrapping(
        RegExp(r'^\s*(\[([( |x])?\])\s$'),
        editor.schema.nodes['taskItem']!,
        attributes: (match) => {'checked': match.group(match.groupCount) == 'x'},
      ),
    ],
    keyboardShortcuts: (editor) {
      final type = editor.schema.nodes['taskItem']!;
      return {
        'Enter': ListCommands.splitListItem(type, const {'checked': false}),
        'Tab': ListCommands.sinkListItem(type),
        'Shift-Tab': ListCommands.liftListItem(type),
      };
    },
  );

  static String? codeLanguage(dom.Element element) {
    final first = element.children.isEmpty ? null : element.children.first;
    for (final name in first?.classes ?? const <String>{}) {
      if (name.startsWith('language-')) return name.substring('language-'.length);
    }
    return null;
  }

  static final FotionExtension codeBlock = FotionExtension(
    name: 'codeBlock',
    nodes: {
      'codeBlock': NodeSpec(
        content: 'text*',
        marks: '',
        group: 'block',
        code: true,
        defining: true,
        attrs: const {'language': AttributeSpec(defaultValue: null)},
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => HtmlOutput('pre', HtmlOutput.idAttributes(node), [
              HtmlOutput('code', {'class': node.attrs['language'] != null ? 'language-${node.attrs['language']}' : null}, const [HtmlOutput.hole]),
            ]),
            parseRules: [HtmlParseRule('pre', preserveWhitespace: true, attributes: (element) => {'language': codeLanguage(element)})],
            toMarkdown: (node, serializer, context) {
              final language = node.attrs['language'] ?? '';
              if (node.childCount == 0) return '```$language\n\n```';
              return '```$language\n${serializer.renderChildren(node)}\n```';
            },
          ),
        },
      ),
    },
    inputRules: (editor) {
      final type = editor.schema.nodes['codeBlock']!;
      return [
        EditorRules.textblock(RegExp(r'^```([a-z]+)?[\s\n]$'), type, (match) => {'language': match.group(1)}),
        EditorRules.textblock(RegExp(r'^~~~([a-z]+)?[\s\n]$'), type, (match) => {'language': match.group(1)}),
      ];
    },
    keyboardShortcuts: (editor) => {
      'Mod-Alt-c': EditorRules.chained(editor, (chain) => chain.toggleNode('codeBlock', 'paragraph')),
      'Backspace': (state, dispatch, view) {
        final selection = state.selection;
        if (!selection.empty || selection.resolvedFrom.parent.type.name != 'codeBlock') return false;
        final atStart = Selection.atStart(state.doc).from == selection.resolvedFrom.pos;
        if (!atStart && selection.resolvedFrom.parent.textContent.isNotEmpty) return selection.resolvedFrom.parentOffset == 0;
        return EditorRules.chained(editor, (chain) => chain.clearNodes())(state, dispatch, view);
      },
      'ArrowDown': (state, dispatch, view) {
        final selection = state.selection;
        final resolved = selection.resolvedFrom;
        if (!selection.empty || resolved.parent.type.name != 'codeBlock' || resolved.parentOffset != resolved.parent.nodeSize - 2) return false;
        final after = resolved.after();
        if (state.doc.nodeAt(after) != null) {
          if (dispatch != null) dispatch(state.transaction.setSelection(Selection.near(state.doc.resolve(after))));
          return true;
        }
        return Commands.exitCode(state, dispatch, view);
      },
      'Tab': (state, dispatch, view) {
        final selection = state.selection;
        if (selection.resolvedFrom.parent.type.name != 'codeBlock' || !selection.resolvedFrom.sameParent(selection.resolvedTo)) return false;
        if (dispatch != null) {
          final text = state.doc.textBetween(selection.from, selection.to);
          final indented = selection.empty ? '  ' : text.split('\n').map((line) => '  $line').join('\n');
          dispatch(state.transaction.insertText(indented, selection.from, selection.to).scrollIntoView());
        }
        return true;
      },
    },
  );

  static final FotionExtension horizontalRule = FotionExtension(
    name: 'horizontalRule',
    nodes: {
      'horizontalRule': NodeSpec(
        group: 'block',
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('hr', node, const {}, false),
            parseRules: const [HtmlParseRule('hr')],
            toMarkdown: (node, serializer, context) => '---',
          ),
        },
      ),
    },
    inputRules: (editor) => [EditorRules.node(RegExp(r'^(?:---|—-|___\s|\*\*\*\s)$'), editor.schema.nodes['horizontalRule']!)],
  );

  static final FotionExtension hardBreak = FotionExtension(
    name: 'hardBreak',
    nodes: {
      'hardBreak': NodeSpec(
        inline: true,
        group: 'inline',
        selectable: false,
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => const HtmlOutput('br'),
            parseRules: const [HtmlParseRule('br')],
            toMarkdown: (node, serializer, context) => '  \n',
            toText: (node) => '\n',
          ),
        },
      ),
    },
    keyboardShortcuts: (editor) => {
      'Mod-Enter': EditorRules.chained(editor, (chain) => chain.setHardBreak()),
      'Shift-Enter': EditorRules.chained(editor, (chain) => chain.setHardBreak()),
    },
  );

  static final FotionExtension image = FotionExtension(
    name: 'image',
    nodes: {
      'image': NodeSpec(
        group: 'block',
        draggable: true,
        attrs: const {
          'src': AttributeSpec(defaultValue: null),
          'alt': AttributeSpec(defaultValue: null),
          'title': AttributeSpec(defaultValue: null),
          'width': AttributeSpec(defaultValue: null),
          'height': AttributeSpec(defaultValue: null),
        },
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => element('img', node, {
              for (final name in const ['src', 'alt', 'title', 'width', 'height']) name: node.attrs[name]?.toString(),
            }, false),
            parseRules: [
              HtmlParseRule(
                'img',
                matches: (element) => element.attributes['src'] != null && !element.attributes['src']!.startsWith('data:'),
                attributes: (element) => {
                  for (final name in const ['src', 'alt', 'title', 'width', 'height']) name: AttributeValues.fromString(element.attributes[name]),
                },
              ),
            ],
            toMarkdown: (node, serializer, context) {
              final src = node.attrs['src'] ?? '';
              final alt = node.attrs['alt'] ?? '';
              final title = node.attrs['title'] ?? '';
              return title != '' ? '![$alt]($src "$title")' : '![$alt]($src)';
            },
          ),
        },
      ),
    },
    inputRules: (editor) => [
      InputRule(
        RegExp(r'''(?:^|\s)(!\[(.+|:?)]\((\S+)(?:(?:\s+)["'](\S+)["'])?\))$'''),
        (state, match, start, end, text) {
          final type = state.schema.nodes['image']!;
          final transaction = state.transaction;
          final attributes = {'alt': match.group(2), 'src': match.group(3), 'title': match.group(4)};
          var matchStart = start + match.group(0)!.lastIndexOf(match.group(1)!);
          var matchEnd = end;
          if (matchStart > matchEnd) {
            matchStart = matchEnd;
          } else {
            matchEnd = matchStart + match.group(1)!.length;
          }
          if (end - start < match.group(0)!.length) {
            final whole = match.group(0)!;
            transaction.insertText(whole[whole.length - 1], start + whole.length - 1);
          }
          transaction.replaceWith(matchStart, matchEnd, type.create(attributes));
          return transaction.scrollIntoView();
        },
        inCodeMark: false,
      ),
    ],
  );

  static final FotionExtension details = FotionExtension(
    name: 'details',
    nodes: {
      'details': NodeSpec(
        content: 'detailsSummary detailsContent',
        group: 'block',
        defining: true,
        isolating: true,
        allowGapCursor: false,
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => HtmlOutput('details', {'class': 'votion-toggle', ...HtmlOutput.idAttributes(node)}, const [HtmlOutput.hole]),
            parseRules: const [HtmlParseRule('details')],
            toMarkdown: (node, serializer, context) {
              final summary = node.childCount > 0 ? node.child(0) : null;
              final content = node.childCount > 1 ? node.child(1) : null;
              final title = summary == null ? '' : serializer.renderChildren(summary);
              final body = content == null ? '' : serializer.renderChildren(content, '\n\n').trim();
              return '<details>\n<summary>$title</summary>\n\n$body\n\n</details>';
            },
          ),
        },
      ),
      'detailsSummary': NodeSpec(
        content: 'text*',
        defining: true,
        selectable: false,
        isolating: true,
        extra: {
          NodeFormat.key: NodeFormat(toHtml: (node) => const HtmlOutput('summary', {}, [HtmlOutput.hole]), parseRules: const [HtmlParseRule('summary')]),
        },
      ),
      'detailsContent': NodeSpec(
        content: 'block+',
        defining: true,
        selectable: false,
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => const HtmlOutput('div', {'data-type': 'detailsContent'}, [HtmlOutput.hole]),
            parseRules: [HtmlParseRule('div', matches: (element) => element.attributes['data-type'] == 'detailsContent')],
          ),
        },
      ),
    },
    keyboardShortcuts: (editor) => {
      'Backspace': (state, dispatch, view) {
        final selection = state.selection;
        final anchor = selection.resolvedAnchor;
        if (!selection.empty || anchor.parent.type.name != 'detailsSummary') return false;
        if (anchor.parentOffset != 0) {
          if (dispatch != null) dispatch(state.transaction.delete(anchor.pos - 1, anchor.pos));
          return true;
        }
        return unwrapDetails(state, dispatch);
      },
      'Shift-Tab': (state, dispatch, view) {
        final head = state.selection.resolvedFrom;
        final from = head.parent.type.name == 'detailsSummary' ? state.doc.resolve(head.before(-1) + 1) : head;
        final shift = head.pos - from.pos;
        const items = {'listItem', 'taskItem'};
        if (from.depth > 2 && items.contains(from.node(-1).type.name) && from.index(-1) > 0) {
          final range = from.blockRange(state.doc.resolve(from.end(-1)));
          final target = range == null ? null : Structure.liftTarget(range);
          if (range != null && target != null && dispatch != null) dispatch(state.transaction.lift(range, target).scrollIntoView());
          return true;
        }
        if (from.depth > 2 && items.contains(from.node(-1).type.name) && !items.contains(from.node(-3).type.name)) {
          if (from.node(-3).type.name != 'detailsContent' || dispatch == null) return true;
          final list = from.node(-2);
          final item = from.node(-1);
          final index = from.index(-2);
          final following = list.content.cut(from.after(-1) - from.start(-2));
          final moved = following.size == 0
              ? item
              : item.lastChild!.type == list.type
                  ? item.copy(item.content.replaceChild(item.childCount - 1, item.lastChild!.copy(item.lastChild!.content.append(following))))
                  : item.copy(item.content.addToEnd(list.type.create(list.attrs, following)));
          final after = from.after(-4);
          final start = index == 0 ? from.before(-2) : from.before(-1);
          final end = index == 0 ? from.after(-2) : from.after(-2) - 1;
          final filler = index == 0 && from.node(-3).childCount == 1 ? state.schema.nodeType('paragraph').create() : null;
          final transaction = state.transaction.insert(after, list.type.create(list.attrs, [moved])).replaceWith(start, end, filler ?? Fragment.empty);
          final caret = after - (end - start) + (filler?.nodeSize ?? 0) + 1 + (from.pos - from.before(-1)) + shift;
          dispatch(transaction.setSelection(TextSelection.create(transaction.doc, caret)).scrollIntoView());
          return true;
        }
        if (from.depth < 3 || from.node(-1).type.name != 'detailsContent') return false;
        if (dispatch != null) {
          final index = from.index(-1);
          final start = from.posAtIndex(index, from.depth - 1);
          final end = from.end(-1);
          final after = from.after(-2);
          final filler = index == 0 ? state.schema.nodeType('paragraph').create() : null;
          final transaction = state.transaction.insert(after, from.node(-1).content.cut(start - from.start(-1))).replaceWith(start, end, filler ?? Fragment.empty);
          final caret = after - (end - start) + (filler?.nodeSize ?? 0) + (from.pos - start) + shift;
          dispatch(transaction.setSelection(TextSelection.create(transaction.doc, caret)).scrollIntoView());
        }
        return true;
      },
      'Enter': (state, dispatch, view) {
        final selection = state.selection;
        final head = selection.resolvedHead;
        if (!selection.empty || head.parent.type.name != 'detailsSummary') return false;
        if (head.parent.content.size == 0) return unwrapDetails(state, dispatch);
        final schema = state.schema;
        final rest = head.parent.content.cut(head.parentOffset);
        if (dispatch != null) {
          final transaction = state.transaction;
          final int caret;
          if (editor.isToggleOpen(head.before(head.depth - 1))) {
            final start = head.after() + 1;
            transaction.insert(start, schema.nodes['paragraph']!.create(null, rest)).delete(head.pos, head.end());
            caret = start - rest.size + 1;
          } else {
            final after = head.after(-1);
            final toggle = head.node(-1).type.create(null, [
              schema.nodes['detailsSummary']!.create(null, rest),
              schema.nodes['detailsContent']!.create(null, [schema.nodes['paragraph']!.create()]),
            ]);
            transaction.insert(after, toggle).delete(head.pos, head.end());
            caret = after - (head.end() - head.pos) + 2;
          }
          dispatch(transaction.setSelection(TextSelection.create(transaction.doc, caret)).scrollIntoView());
        }
        return true;
      },
    },
  );

  static final FotionExtension detailsContentKeys = FotionExtension(
    name: 'detailsContentKeys',
    keyboardShortcuts: (editor) => {'Enter': detailsContentEnter},
  );

  static bool unwrapDetails(EditorState state, Dispatch? dispatch) {
    final anchor = state.selection.resolvedAnchor;
    final position = anchor.before(anchor.depth - 1);
    final toggle = anchor.node(anchor.depth - 1);
    final body = toggle.lastChild!;
    final children = body.childCount > 1 || !body.firstChild!.isTextblock || body.firstChild!.content.size > 0 ? body.content : Fragment.empty;
    if (dispatch != null) {
      final transaction = state.transaction.replaceWith(position, position + toggle.nodeSize, Fragment.from(state.schema.nodes['paragraph']!.create(null, anchor.parent.content)).append(children));
      dispatch(transaction.setSelection(TextSelection.create(transaction.doc, position + 1)).scrollIntoView());
    }
    return true;
  }

  static bool detailsContentEnter(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final selection = state.selection;
    final from = selection.resolvedFrom;
    final content = ParentNode.closest(from, (node) => node.type.name == 'detailsContent');
    if (!selection.empty || content == null || content.node.childCount == 0) return false;
    final fromIndex = from.index(content.depth);
    final count = content.node.childCount;
    if (count != fromIndex + 1) return false;
    final defaultNode = content.node.type.contentMatch.defaultType?.createAndFill();
    if (defaultNode == null) return false;
    final lastNode = content.node.child(count - 1);
    final lastPosition = state.doc.resolve(content.position + 1).posAtIndex(count - 1, content.depth);
    if (!lastNode.eq(defaultNode)) return false;
    if (from.depth < 3) return false;
    final above = from.node(-3);
    final after = from.indexAfter(-3);
    final type = Commands.defaultBlockAt(above.contentMatchAt(after));
    if (type == null || !above.canReplaceWith(after, after, type)) return false;
    final node = type.createAndFill();
    if (node == null) return false;
    if (dispatch != null) {
      final position = from.after(-2);
      final transaction = state.transaction.replaceWith(position, position, node);
      transaction.setSelection(Selection.near(transaction.doc.resolve(position), 1));
      transaction.delete(lastPosition, lastPosition + lastNode.nodeSize);
      dispatch(transaction.scrollIntoView());
    }
    return true;
  }

  static final FotionExtension link = FotionExtension(
    name: 'link',
    priority: 1000,
    marks: {
      'link': MarkSpec(
        attrs: const {'href': AttributeSpec(defaultValue: null), 'title': AttributeSpec(defaultValue: null)},
        inclusive: true,
        extra: {
          MarkFormat.key: MarkFormat(
            toHtml: (mark) => HtmlOutput('a', {
              'target': '_blank',
              'rel': 'noopener noreferrer nofollow',
              'class': 'votion-link',
              'href': mark.attrs['href']?.toString(),
              'title': mark.attrs['title']?.toString(),
            }, const [HtmlOutput.hole]),
            parseRules: [
              HtmlParseRule(
                'a',
                matches: (element) {
                  final href = element.attributes['href'];
                  return href != null && !href.trim().toLowerCase().startsWith('javascript:');
                },
                attributes: (element) => {'href': element.attributes['href'], 'title': element.attributes['title']},
              ),
            ],
            toMarkdown: (mark) => ('[', mark.attrs['title'] != null ? '](${mark.attrs['href']} "${mark.attrs['title']}")' : '](${mark.attrs['href'] ?? ''})'),
          ),
        },
      ),
    },
    handlePaste: LinkSupport.handlePaste,
    plugins: (editor) => [LinkSupport.autolink()],
  );

  static FotionExtension simpleMark(String name, String tag, List<String> parseTags, (String, String) markdown, Map<String, String> shortcuts,
      {bool code = false, String? excludes, List<InputRule> Function(MarkType type)? rules}) {
    return FotionExtension(
      name: name,
      marks: {
        name: MarkSpec(
          code: code,
          excludes: excludes,
          extra: {
            MarkFormat.key: MarkFormat(
              toHtml: (mark) => HtmlOutput(tag, const {}, const [HtmlOutput.hole]),
              parseRules: [for (final parseTag in parseTags) HtmlParseRule(parseTag)],
              toMarkdown: (mark) => markdown,
            ),
          },
        ),
      },
      keyboardShortcuts: (editor) => {
        for (final entry in shortcuts.entries) entry.key: EditorRules.chained(editor, (chain) => chain.toggleMark(name)),
      },
      inputRules: rules == null ? null : (editor) => rules(editor.schema.marks[name]!),
    );
  }

  static final FotionExtension bold = simpleMark('bold', 'strong', const ['strong', 'b'], ('**', '**'), const {'Mod-b': 'bold', 'Mod-B': 'bold'},
      rules: (type) => [
            EditorRules.mark(RegExp(r'(?:^|\s)(\*\*(?!\s+\*\*)((?:[^*]+))\*\*(?!\s+\*\*))$'), type),
            EditorRules.mark(RegExp(r'(?:^|\s)(__(?!\s+__)((?:[^_]+))__(?!\s+__))$'), type),
          ]);

  static final FotionExtension code = simpleMark('code', 'code', const ['code'], ('`', '`'), const {'Mod-e': 'code'},
      code: true, excludes: '_', rules: (type) => [EditorRules.mark(RegExp(r'(^|[^`])`([^`]+)`(?!`)$'), type)]);

  static final FotionExtension italic = simpleMark('italic', 'em', const ['em', 'i'], ('*', '*'), const {'Mod-i': 'italic', 'Mod-I': 'italic'},
      rules: (type) => [
            EditorRules.mark(RegExp(r'(?:^|\s)(\*(?!\s+\*)((?:[^*]+))\*(?!\s+\*))$'), type),
            EditorRules.mark(RegExp(r'(?:^|\s)(_(?!\s+_)((?:[^_]+))_(?!\s+_))$'), type),
          ]);

  static final FotionExtension strike = simpleMark('strike', 's', const ['s', 'del', 'strike'], ('~~', '~~'), const {'Mod-Shift-s': 'strike'},
      rules: (type) => [
            EditorRules.mark(RegExp(r'(?:^|\s)(~~(?!\s+~~)((?:[^~]+))~~(?!\s+~~))$'), type),
            EditorRules.mark(RegExp(r'(?:^|\s)(~(?!\s)([^~]+)(?<!\s)~)$'), type),
          ]);

  static final FotionExtension underline = simpleMark('underline', 'u', const ['u'], ('<u>', '</u>'), const {'Mod-u': 'underline', 'Mod-U': 'underline'});

  static MarkSpec colorMark(String dataAttribute, String tag, String className, String missing, HtmlParseRule rule) {
    return MarkSpec(
      attrs: const {'color': AttributeSpec(defaultValue: 'default')},
      extra: {
        MarkFormat.key: MarkFormat(
          toHtml: (mark) => HtmlOutput(tag, {'class': className, dataAttribute: mark.attrs['color']?.toString()}, const [HtmlOutput.hole]),
          parseRules: [
            HtmlParseRule(rule.tag, matches: rule.matches, attributes: (element) {
              if (!element.attributes.containsKey(dataAttribute)) return {'color': missing};
              final value = element.attributes[dataAttribute];
              return {'color': ColorToken.isColorToken(value) ? value : 'default'};
            }),
          ],
        ),
      },
    );
  }

  static final FotionExtension textColor = FotionExtension(
    name: 'textColor',
    marks: {
      'textColor': colorMark(
        'data-text-color',
        'span',
        'votion-text-color',
        'default',
        HtmlParseRule('span', matches: (element) => element.attributes.containsKey('data-text-color')),
      ),
    },
  );

  static final FotionExtension highlight = FotionExtension(
    name: 'highlight',
    marks: {'highlight': colorMark('data-highlight', 'mark', 'votion-highlight', 'yellow', const HtmlParseRule('mark'))},
    keyboardShortcuts: (editor) => {
      'Mod-Shift-h': EditorRules.chained(editor, (chain) => chain.toggleMark('highlight', const {'color': 'yellow'})),
    },
  );

  static final FotionExtension gapCursor = FotionExtension(name: 'gapCursor', plugins: (editor) => [GapCursorPlugin.plugin()]);

  static FotionExtension undoRedo() {
    return FotionExtension(
      name: 'undoRedo',
      plugins: (editor) => editor.history.plugins,
      keyboardShortcuts: (editor) => {
        'Mod-z': (state, dispatch, view) => editor.history.undo(state, dispatch, view),
        'Shift-Mod-z': (state, dispatch, view) => editor.history.redo(state, dispatch, view),
        'Mod-y': (state, dispatch, view) => editor.history.redo(state, dispatch, view),
      },
    );
  }

  static bool clearOnBackspace(EditorCore editor, EditorState state, Dispatch? dispatch) {
    final selection = state.selection;
    final anchor = selection.resolvedAnchor;
    final parent = anchor.parent;
    final parentPosition = parent.isTextblock && anchor.pos > 0 ? state.doc.resolve(anchor.pos - 1) : anchor;
    final isolating = parentPosition.parent.type.spec.isolating;
    final start = anchor.pos - anchor.parentOffset;
    final atStart = isolating && parentPosition.parent.childCount == 1 ? start == anchor.pos : Selection.atStart(state.doc).from == anchor.pos;
    if (!selection.empty || !parent.type.isTextblock || parent.textContent.isNotEmpty || !atStart || parent.type.name == 'paragraph') return false;
    return EditorRules.chained(editor, (chain) => chain.clearNodes())(state, dispatch, editor);
  }

  static FotionExtension keymap() {
    return FotionExtension(
      name: 'keymap',
      keyboardShortcuts: (editor) {
        final backspace = Commands.chainCommands([
          (state, dispatch, view) => clearOnBackspace(editor, state, dispatch),
          Commands.deleteSelection,
          Commands.joinBackward,
          Commands.selectNodeBackward,
        ]);
        final delete = Commands.chainCommands([Commands.deleteSelection, Commands.joinForward, Commands.selectNodeForward]);
        return {
          ...Commands.baseKeymap,
          'Backspace': backspace,
          'Mod-Backspace': backspace,
          'Shift-Backspace': backspace,
          'Delete': delete,
          'Mod-Delete': delete,
        };
      },
    );
  }

  static List<FotionExtension> all({String documentContent = 'block+'}) => [
        keymap(),
        document(content: documentContent),
        paragraph,
        text,
        headingExtension,
        blockquote,
        bulletList,
        orderedList,
        listItem,
        codeBlock,
        horizontalRule,
        hardBreak,
        bold,
        code,
        italic,
        strike,
        underline,
        gapCursor,
        undoRedo(),
        link,
        textColor,
        highlight,
        taskList,
        taskItem,
        details,
        detailsContentKeys,
        image,
        MediaExtensions.youtube,
        MediaExtensions.video,
      ];
}
