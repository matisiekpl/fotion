import '../model/model.dart';
import 'attr_step.dart';
import 'map.dart';
import 'mark_step.dart';
import 'replace_step.dart';

typedef StepDeserializer = Step Function(Schema schema, Map<String, Object?> json);

abstract class Step {
  StepResult apply(Node document);

  StepMap getMap() => StepMap.empty;

  Step invert(Node document);

  Step? map(Mappable mapping);

  Step? merge(Step other) => null;

  Map<String, Object?> toJson();

  static final Map<String, StepDeserializer> stepsById = {
    'replace': ReplaceStep.fromJson,
    'replaceAround': ReplaceAroundStep.fromJson,
    'addMark': AddMarkStep.fromJson,
    'removeMark': RemoveMarkStep.fromJson,
    'markSet': MarkSetStep.fromJson,
    'addNodeMark': AddNodeMarkStep.fromJson,
    'removeNodeMark': RemoveNodeMarkStep.fromJson,
    'attr': AttrStep.fromJson,
    'docAttr': DocAttrStep.fromJson,
  };

  static Step fromJson(Schema schema, Object? json) {
    if (json is! Map || json['stepType'] == null) throw RangeError('Invalid input for Step.fromJSON');
    final deserializer = stepsById[json['stepType']];
    if (deserializer == null) throw RangeError('No step type ${json['stepType']} defined');
    return deserializer(schema, json.cast<String, Object?>());
  }

  static StepDeserializer jsonID(String id, StepDeserializer deserializer) {
    if (stepsById.containsKey(id)) throw RangeError('Duplicate use of step JSON ID $id');
    stepsById[id] = deserializer;
    return deserializer;
  }

  static int readInteger(Map<String, Object?> json, String key, String description) {
    final value = json[key];
    if (value is! num) throw RangeError('Invalid input for $description.fromJSON');
    return value.toInt();
  }
}

class StepResult {
  final Node? doc;
  final String? failed;

  StepResult(this.doc, this.failed);

  static StepResult ok(Node document) => StepResult(document, null);

  static StepResult fail(String message) => StepResult(null, message);

  static StepResult fromReplace(Node document, int from, int to, Slice slice) {
    try {
      return StepResult.ok(document.replace(from, to, slice));
    } on ReplaceError catch (error) {
      return StepResult.fail(error.message);
    }
  }
}
