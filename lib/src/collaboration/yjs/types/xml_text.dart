import '../coder.dart';
import '../content.dart';
import '../json.dart';
import 'abstract.dart';
import 'text.dart';

class YXmlText extends YText {
  YXmlText([super.string]);

  AbstractType? get nextSibling {
    final next = item?.next;
    return next == null ? null : (next.content as ContentType).type;
  }

  AbstractType? get previousSibling {
    final previous = item?.previous;
    return previous == null ? null : (previous.content as ContentType).type;
  }

  @override
  YXmlText copy() => YXmlText();

  @override
  YXmlText clone() => YXmlText()..applyDelta(toDelta());

  @override
  String toString() {
    final buffer = StringBuffer();
    for (final operation in toDelta()) {
      final attributes = (operation['attributes'] as Map<String, Object?>?) ?? const {};
      final nodeNames = attributes.keys.toList()..sort();
      for (final nodeName in nodeNames) {
        buffer.write('<$nodeName');
        final nodeAttributes = attributes[nodeName];
        if (nodeAttributes is Map) {
          final keys = nodeAttributes.keys.map((key) => key.toString()).toList()..sort();
          for (final key in keys) {
            buffer.write(' $key="${YJson.toJsString(nodeAttributes[key])}"');
          }
        }
        buffer.write('>');
      }
      buffer.write(YJson.toJsString(operation['insert']));
      for (final nodeName in nodeNames.reversed) {
        buffer.write('</$nodeName>');
      }
    }
    return buffer.toString();
  }

  @override
  Object? toJson() => toString();

  @override
  void write(UpdateEncoder encoder) {
    encoder.writeTypeRef(ContentType.xmlTextRefID);
  }
}
