import 'package:html/dom.dart' as dom;
import 'package:markdown/markdown.dart' as markdown;

import '../model/model.dart';
import 'html_parser.dart';
import 'html_serializer.dart';

class MarkdownParser {
  final Schema schema;

  MarkdownParser(this.schema);

  String toHtml(String source) {
    final html = markdown.markdownToHtml(source, extensionSet: markdown.ExtensionSet.gitHubFlavored);
    final body = HtmlParser.parseBody(html);
    normalize(body);
    final buffer = StringBuffer();
    for (final node in body.nodes) {
      buffer.write(node is dom.Element ? node.outerHtml : HtmlSerializer.escapeText(node.text ?? ''));
    }
    return buffer.toString();
  }

  void normalize(dom.Element root) {
    for (final paragraph in root.querySelectorAll('p')) {
      final elements = paragraph.children;
      final onlyImage = elements.length == 1 && elements.first.localName == 'img' && paragraph.text.trim().isEmpty;
      if (onlyImage) paragraph.replaceWith(elements.first);
    }
    for (final code in root.querySelectorAll('pre > code')) {
      final text = code.text;
      if (text.endsWith('\n')) code.text = text.substring(0, text.length - 1);
    }
    for (final list in root.querySelectorAll('ul')) {
      final items = list.children.where((child) => child.localName == 'li').toList();
      final tasks = items.where((item) => item.querySelector('input[type="checkbox"]') != null).toList();
      if (items.isEmpty || tasks.length != items.length) continue;
      list.attributes['data-type'] = 'taskList';
      for (final item in items) {
        final checkbox = item.querySelector('input[type="checkbox"]')!;
        item.attributes['data-type'] = 'taskItem';
        item.attributes['data-checked'] = checkbox.attributes.containsKey('checked') ? 'true' : 'false';
        checkbox.remove();
      }
    }
  }

  Node parse(String source) => HtmlParser(schema).parseDocument(toHtml(source));
}
