import '../coder.dart';
import '../content.dart';
import '../json.dart';
import 'abstract.dart';
import 'fragment.dart';

class YXmlElement extends YXmlFragment {
  final String nodeName;
  Map<String, Object?>? prelimAttributes = {};

  YXmlElement([this.nodeName = 'UNDEFINED']);

  AbstractType? get nextSibling {
    final next = item?.next;
    return next == null ? null : (next.content as ContentType).type;
  }

  AbstractType? get previousSibling {
    final previous = item?.previous;
    return previous == null ? null : (previous.content as ContentType).type;
  }

  @override
  void integrate(document, item) {
    super.integrate(document, item);
    final attributes = prelimAttributes!;
    prelimAttributes = null;
    attributes.forEach(setAttribute);
  }

  @override
  YXmlElement copy() => YXmlElement(nodeName);

  @override
  YXmlElement clone() {
    final element = YXmlElement(nodeName);
    getAttributes().forEach(element.setAttribute);
    element.insert(0, [for (final value in toArray()) value is AbstractType ? value.clone() : value]);
    return element;
  }

  @override
  String toString() {
    final attributes = getAttributes();
    final keys = attributes.keys.toList()..sort();
    final attributesString = keys.isEmpty ? '' : ' ${keys.map((key) => '$key="${YJson.toJsString(attributes[key])}"').join(' ')}';
    final name = nodeName.toLowerCase();
    return '<$name$attributesString>${super.toString()}</$name>';
  }

  void removeAttribute(String attributeName) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => mapDelete(transaction, attributeName));
    } else {
      prelimAttributes!.remove(attributeName);
    }
  }

  void setAttribute(String attributeName, Object? attributeValue) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => mapSet(transaction, attributeName, attributeValue));
    } else {
      prelimAttributes![attributeName] = attributeValue;
    }
  }

  Object? getAttribute(String attributeName) =>
      prelimAttributes != null ? prelimAttributes![attributeName] : mapGet(attributeName);

  bool hasAttribute(String attributeName) =>
      prelimAttributes != null ? prelimAttributes!.containsKey(attributeName) : mapHas(attributeName);

  Map<String, Object?> getAttributes() => prelimAttributes != null ? Map.of(prelimAttributes!) : mapGetAll();

  @override
  void write(UpdateEncoder encoder) {
    encoder.writeTypeRef(ContentType.xmlElementRefID);
    encoder.writeKey(nodeName);
  }
}
