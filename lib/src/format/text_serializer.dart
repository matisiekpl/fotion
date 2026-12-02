import '../model/model.dart';
import 'spec.dart';

class TextSerializer {
  static String serialize(Node document, {String blockSeparator = '\n\n'}) => between(document, 0, document.content.size, blockSeparator: blockSeparator);

  static String between(Node document, int from, int to, {String blockSeparator = '\n\n'}) {
    final buffer = StringBuffer();
    document.nodesBetween(from, to, (node, position, parent, index) {
      if (node.isBlock && position > from) buffer.write(blockSeparator);
      final toText = NodeFormat.of(node.type)?.toText;
      if (toText != null) {
        if (parent != null) buffer.write(toText(node));
        return false;
      }
      if (node.isText) {
        final text = node.text!;
        final start = (from > position ? from : position) - position;
        final end = (to - position).clamp(0, text.length);
        buffer.write(text.substring(start, end));
      }
      return null;
    });
    return buffer.toString();
  }
}
