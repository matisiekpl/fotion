import 'definition.dart';

class BuiltinBlocks {
  static String quote(String markdown, String firstLinePrefix) {
    final lines = markdown.trimRight().split('\n');
    return [
      for (var index = 0; index < lines.length; index++) '> ${index == 0 ? firstLinePrefix : ''}${lines[index]}'.trimRight(),
    ].join('\n');
  }

  static final FotionBlock callout = FotionBlock(
    name: 'callout',
    content: BlockContent.blocks,
    attrs: const {'icon': BlockAttribute('💡'), 'color': BlockAttribute('gray')},
    markdownSerialize: (node, helpers) => quote(helpers.renderChildren(node, '\n\n'), '${node.attrs['icon'] ?? ''} '),
  );

  static final FotionBlock file = FotionBlock(
    name: 'file',
    attrs: const {
      'src': BlockAttribute(null, type: BlockAttributeType.string),
      'name': BlockAttribute(''),
      'size': BlockAttribute(null, type: BlockAttributeType.number),
      'mimeType': BlockAttribute(null, type: BlockAttributeType.string),
    },
    renderText: (attributes) => (attributes['name'] ?? '').toString(),
    markdownSerialize: (node, helpers) => '[${node.attrs['name'] ?? ''}](${node.attrs['src'] ?? ''})',
  );

  static final FotionBlock mediaUpload = FotionBlock(
    name: 'mediaUpload',
    attrs: const {'kind': BlockAttribute('file')},
    renderText: (attributes) => '',
    markdownSerialize: (node, helpers) => '',
  );

  static final FotionBlock unsupported = FotionBlock(
    name: 'unsupported',
    attrs: const {
      'originalType': BlockAttribute(null, type: BlockAttributeType.string),
      'data': BlockAttribute(null, type: BlockAttributeType.json),
    },
  );

  static final FotionBlock unsupportedInline = FotionBlock(
    name: 'unsupportedInline',
    kind: BlockKind.inline,
    attrs: const {
      'originalType': BlockAttribute(null, type: BlockAttributeType.string),
      'data': BlockAttribute(null, type: BlockAttributeType.json),
    },
  );

  static final FotionBlock date = FotionBlock(
    name: 'date',
    kind: BlockKind.inline,
    attrs: const {
      'date': BlockAttribute(null, type: BlockAttributeType.string),
      'time': BlockAttribute(null, type: BlockAttributeType.string),
    },
    renderText: (attributes) {
      final time = attributes['time'];
      return '@${attributes['date'] ?? ''}${time != null && time != '' ? ' $time' : ''}';
    },
  );

  static List<FotionBlock> get all => [callout, file, mediaUpload, date, unsupported, unsupportedInline];
}
