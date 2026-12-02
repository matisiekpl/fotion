import 'package:fotion/src/model/model.dart';

import 'builder.dart';

export 'builder.dart';

class TestSchema {
  static const Map<String, NodeSpec> basicNodes = {
    'doc': NodeSpec(content: 'block+'),
    'paragraph': NodeSpec(content: 'inline*', group: 'block'),
    'blockquote': NodeSpec(content: 'block+', group: 'block', defining: true),
    'horizontal_rule': NodeSpec(group: 'block'),
    'heading': NodeSpec(
      attrs: {'level': AttributeSpec(defaultValue: 1, validateType: 'number')},
      content: 'inline*',
      group: 'block',
      defining: true,
    ),
    'code_block': NodeSpec(content: 'text*', marks: '', group: 'block', code: true, defining: true),
    'text': NodeSpec(group: 'inline'),
    'image': NodeSpec(
      inline: true,
      attrs: {
        'src': AttributeSpec(validateType: 'string'),
        'alt': AttributeSpec(defaultValue: null, validateType: 'string|null'),
        'title': AttributeSpec(defaultValue: null, validateType: 'string|null'),
      },
      group: 'inline',
      draggable: true,
    ),
    'hard_break': NodeSpec(inline: true, group: 'inline', selectable: false),
  };

  static const Map<String, NodeSpec> listNodes = {
    'ordered_list': NodeSpec(
      attrs: {'order': AttributeSpec(defaultValue: 1, validateType: 'number')},
      content: 'list_item+',
      group: 'block',
    ),
    'bullet_list': NodeSpec(content: 'list_item+', group: 'block'),
    'list_item': NodeSpec(content: 'paragraph block*', defining: true),
  };

  static const Map<String, MarkSpec> basicMarks = {
    'link': MarkSpec(
      attrs: {
        'href': AttributeSpec(validateType: 'string'),
        'title': AttributeSpec(defaultValue: null, validateType: 'string|null'),
      },
      inclusive: false,
    ),
    'em': MarkSpec(),
    'strong': MarkSpec(),
    'code': MarkSpec(code: true),
  };

  static final Schema schema = Schema(SchemaSpec(nodes: {...basicNodes, ...listNodes}, marks: basicMarks));
}

final Schema schema = TestSchema.schema;

final NodeBuilder doc = NodeBuilder(schema.nodes['doc']!);
final NodeBuilder p = NodeBuilder(schema.nodes['paragraph']!);
final NodeBuilder paragraph = p;
final NodeBuilder blockquote = NodeBuilder(schema.nodes['blockquote']!);
final NodeBuilder pre = NodeBuilder(schema.nodes['code_block']!);
final NodeBuilder codeBlock = pre;
final NodeBuilder h1 = NodeBuilder(schema.nodes['heading']!, {'level': 1});
final NodeBuilder h2 = NodeBuilder(schema.nodes['heading']!, {'level': 2});
final NodeBuilder h3 = NodeBuilder(schema.nodes['heading']!, {'level': 3});
final NodeBuilder li = NodeBuilder(schema.nodes['list_item']!);
final NodeBuilder ul = NodeBuilder(schema.nodes['bullet_list']!);
final NodeBuilder ol = NodeBuilder(schema.nodes['ordered_list']!);
final NodeBuilder br = NodeBuilder(schema.nodes['hard_break']!);
final NodeBuilder img = NodeBuilder(schema.nodes['image']!, {'src': 'img.png'});
final NodeBuilder hr = NodeBuilder(schema.nodes['horizontal_rule']!);
final MarkBuilder a = MarkBuilder(schema.marks['link']!, {'href': 'foo'});
final MarkBuilder em = MarkBuilder(schema.marks['em']!);
final MarkBuilder strong = MarkBuilder(schema.marks['strong']!);
final MarkBuilder code = MarkBuilder(schema.marks['code']!);
