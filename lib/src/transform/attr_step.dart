import '../model/model.dart';
import 'map.dart';
import 'step.dart';

class AttrStep extends Step {
  final int pos;
  final String attr;
  final Object? value;

  AttrStep(this.pos, this.attr, this.value);

  @override
  StepResult apply(Node document) {
    final node = document.nodeAt(pos);
    if (node == null) return StepResult.fail("No node at attribute step's position");
    final attributes = <String, Object?>{...node.attrs, attr: value};
    final updated = node.type.create(attributes, null, node.marks);
    return StepResult.fromReplace(document, pos, pos + 1, Slice(Fragment.from(updated), 0, node.isLeaf ? 0 : 1));
  }

  @override
  StepMap getMap() => StepMap.empty;

  @override
  Step invert(Node document) {
    return AttrStep(pos, attr, document.nodeAt(pos)!.attrs[attr]);
  }

  @override
  Step? map(Mappable mapping) {
    final mapped = mapping.mapResult(pos, 1);
    return mapped.deletedAfter ? null : AttrStep(mapped.pos, attr, value);
  }

  @override
  Map<String, Object?> toJson() {
    return {'stepType': 'attr', 'pos': pos, 'attr': attr, 'value': value};
  }

  static AttrStep fromJson(Schema schema, Map<String, Object?> json) {
    final attribute = json['attr'];
    if (attribute is! String) throw RangeError('Invalid input for AttrStep.fromJSON');
    return AttrStep(Step.readInteger(json, 'pos', 'AttrStep'), attribute, json['value']);
  }
}

class DocAttrStep extends Step {
  final String attr;
  final Object? value;

  DocAttrStep(this.attr, this.value);

  @override
  StepResult apply(Node document) {
    final attributes = <String, Object?>{...document.attrs, attr: value};
    final updated = document.type.create(attributes, document.content, document.marks);
    return StepResult.ok(updated);
  }

  @override
  StepMap getMap() => StepMap.empty;

  @override
  Step invert(Node document) {
    return DocAttrStep(attr, document.attrs[attr]);
  }

  @override
  Step? map(Mappable mapping) => this;

  @override
  Map<String, Object?> toJson() {
    return {'stepType': 'docAttr', 'attr': attr, 'value': value};
  }

  static DocAttrStep fromJson(Schema schema, Map<String, Object?> json) {
    final attribute = json['attr'];
    if (attribute is! String) throw RangeError('Invalid input for DocAttrStep.fromJSON');
    return DocAttrStep(attribute, json['value']);
  }
}
