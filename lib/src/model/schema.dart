import 'content.dart';
import 'fragment.dart';
import 'mark.dart';
import 'node.dart';

typedef Attrs = Map<String, Object?>;

enum Whitespace { pre, normal }

class NoDefaultValue {
  const NoDefaultValue();
}

class AttributeSpec {
  static const Object noDefault = NoDefaultValue();

  final Object? defaultValue;
  final String? validateType;
  final void Function(Object? value)? validate;

  const AttributeSpec({this.defaultValue = noDefault, this.validateType, this.validate});

  bool get hasDefault => !identical(defaultValue, noDefault);
}

class NodeSpec {
  final String? content;
  final String? marks;
  final String? group;
  final bool inline;
  final bool atom;
  final Map<String, AttributeSpec> attrs;
  final bool selectable;
  final bool draggable;
  final bool code;
  final Whitespace? whitespace;
  final bool definingAsContext;
  final bool definingForContent;
  final bool isolating;
  final String Function(Node node)? toDebugString;
  final String Function(Node node)? leafText;
  final bool linebreakReplacement;
  final bool? allowGapCursor;
  final bool createGapCursor;
  final Map<String, Object?> extra;

  const NodeSpec({
    this.content,
    this.marks,
    this.group,
    this.inline = false,
    this.atom = false,
    this.attrs = const {},
    this.selectable = true,
    this.draggable = false,
    this.code = false,
    this.whitespace,
    bool defining = false,
    bool? definingAsContext,
    bool? definingForContent,
    this.isolating = false,
    this.toDebugString,
    this.leafText,
    this.linebreakReplacement = false,
    this.allowGapCursor,
    this.createGapCursor = false,
    this.extra = const {},
  })  : definingAsContext = definingAsContext ?? defining,
        definingForContent = definingForContent ?? defining;

  bool get defining => definingAsContext && definingForContent;

  NodeSpec copyWith({
    String? content,
    String? marks,
    String? group,
    bool? inline,
    bool? atom,
    Map<String, AttributeSpec>? attrs,
    bool? selectable,
    bool? draggable,
    bool? code,
    Whitespace? whitespace,
    bool? definingAsContext,
    bool? definingForContent,
    bool? isolating,
    String Function(Node node)? toDebugString,
    String Function(Node node)? leafText,
    bool? linebreakReplacement,
    bool? allowGapCursor,
    bool? createGapCursor,
    Map<String, Object?>? extra,
  }) {
    return NodeSpec(
      content: content ?? this.content,
      marks: marks ?? this.marks,
      group: group ?? this.group,
      inline: inline ?? this.inline,
      atom: atom ?? this.atom,
      attrs: attrs ?? this.attrs,
      selectable: selectable ?? this.selectable,
      draggable: draggable ?? this.draggable,
      code: code ?? this.code,
      whitespace: whitespace ?? this.whitespace,
      definingAsContext: definingAsContext ?? this.definingAsContext,
      definingForContent: definingForContent ?? this.definingForContent,
      isolating: isolating ?? this.isolating,
      toDebugString: toDebugString ?? this.toDebugString,
      leafText: leafText ?? this.leafText,
      linebreakReplacement: linebreakReplacement ?? this.linebreakReplacement,
      allowGapCursor: allowGapCursor ?? this.allowGapCursor,
      createGapCursor: createGapCursor ?? this.createGapCursor,
      extra: extra ?? this.extra,
    );
  }
}

class MarkSpec {
  final Map<String, AttributeSpec> attrs;
  final bool inclusive;
  final String? excludes;
  final String? group;
  final bool spanning;
  final bool code;
  final Map<String, Object?> extra;

  const MarkSpec({
    this.attrs = const {},
    this.inclusive = true,
    this.excludes,
    this.group,
    this.spanning = true,
    this.code = false,
    this.extra = const {},
  });

  MarkSpec copyWith({
    Map<String, AttributeSpec>? attrs,
    bool? inclusive,
    String? excludes,
    String? group,
    bool? spanning,
    bool? code,
    Map<String, Object?>? extra,
  }) {
    return MarkSpec(
      attrs: attrs ?? this.attrs,
      inclusive: inclusive ?? this.inclusive,
      excludes: excludes ?? this.excludes,
      group: group ?? this.group,
      spanning: spanning ?? this.spanning,
      code: code ?? this.code,
      extra: extra ?? this.extra,
    );
  }
}

class SchemaSpec {
  final Map<String, NodeSpec> nodes;
  final Map<String, MarkSpec> marks;
  final String? topNode;

  const SchemaSpec({required this.nodes, this.marks = const {}, this.topNode});
}

class Attribute {
  final bool hasDefault;
  final Object? defaultValue;
  final void Function(Object? value)? validate;

  Attribute(String typeName, String attributeName, AttributeSpec options)
      : hasDefault = options.hasDefault,
        defaultValue = options.hasDefault ? options.defaultValue : null,
        validate = options.validate ??
            (options.validateType != null ? Attribute.typeValidator(typeName, attributeName, options.validateType!) : null);

  bool get isRequired => !hasDefault;

  static String typeNameOf(Object? value) {
    if (value == null) return 'null';
    if (value is bool) return 'boolean';
    if (value is num) return 'number';
    if (value is String) return 'string';
    if (value is Function) return 'function';
    return 'object';
  }

  static void Function(Object? value) typeValidator(String typeName, String attributeName, String type) {
    final types = type.split('|');
    return (value) {
      final name = typeNameOf(value);
      if (!types.contains(name)) {
        throw RangeError('Expected value of type ${types.join(',')} for attribute $attributeName on type $typeName, got $name');
      }
    };
  }

  static Map<String, Attribute> initialize(String typeName, Map<String, AttributeSpec> specs) {
    return {for (final entry in specs.entries) entry.key: Attribute(typeName, entry.key, entry.value)};
  }

  static Attrs? defaults(Map<String, Attribute> attributes) {
    final result = <String, Object?>{};
    for (final entry in attributes.entries) {
      if (!entry.value.hasDefault) return null;
      result[entry.key] = entry.value.defaultValue;
    }
    return result;
  }

  static Attrs compute(Map<String, Attribute> attributes, Attrs? value) {
    final built = <String, Object?>{};
    for (final entry in attributes.entries) {
      final attribute = entry.value;
      Object? given;
      if (value == null || !value.containsKey(entry.key)) {
        if (attribute.hasDefault) {
          given = attribute.defaultValue;
        } else {
          throw RangeError('No value supplied for attribute ${entry.key}');
        }
      } else {
        given = value[entry.key];
        if (attribute.validate != null) attribute.validate!(given);
      }
      built[entry.key] = given;
    }
    return built;
  }

  static void checkValues(Map<String, Attribute> attributes, Attrs values, String kind, String name) {
    for (final key in values.keys) {
      if (!attributes.containsKey(key)) throw RangeError('Unsupported attribute $key for $kind of type $name');
    }
    for (final entry in attributes.entries) {
      if (entry.value.validate != null) entry.value.validate!(values[entry.key]);
    }
  }
}

class NodeType {
  final String name;
  final Schema schema;
  final NodeSpec spec;
  final List<String> groups;
  final Map<String, Attribute> attrs;
  final Attrs? defaultAttrs;
  final bool isBlock;
  final bool isText;
  late ContentMatch contentMatch;
  late bool inlineContent;
  List<MarkType>? markSet;

  NodeType(this.name, this.schema, this.spec)
      : groups = spec.group != null && spec.group!.isNotEmpty ? spec.group!.split(' ') : const [],
        attrs = Attribute.initialize(name, spec.attrs),
        defaultAttrs = Attribute.defaults(Attribute.initialize(name, spec.attrs)),
        isBlock = !(spec.inline || name == 'text'),
        isText = name == 'text';

  bool get isInline => !isBlock;

  bool get isTextblock => isBlock && inlineContent;

  bool get isLeaf => identical(contentMatch, ContentMatch.empty);

  bool get isAtom => isLeaf || spec.atom;

  bool isInGroup(String group) => groups.contains(group);

  Whitespace get whitespace => spec.whitespace ?? (spec.code ? Whitespace.pre : Whitespace.normal);

  bool hasRequiredAttrs() {
    for (final attribute in attrs.values) {
      if (attribute.isRequired) return true;
    }
    return false;
  }

  bool compatibleContent(NodeType other) {
    return identical(this, other) || contentMatch.compatible(other.contentMatch);
  }

  Attrs computeAttrs(Attrs? attrs) {
    if (attrs == null && defaultAttrs != null) return defaultAttrs!;
    return Attribute.compute(this.attrs, attrs);
  }

  Node create([Attrs? attrs, Object? content, List<Mark>? marks]) {
    if (isText) throw StateError("NodeType.create can't construct text nodes");
    return Node(this, computeAttrs(attrs), Fragment.from(content), Mark.setFrom(marks));
  }

  Node createChecked([Attrs? attrs, Object? content, List<Mark>? marks]) {
    final fragment = Fragment.from(content);
    checkContent(fragment);
    return Node(this, computeAttrs(attrs), fragment, Mark.setFrom(marks));
  }

  Node? createAndFill([Attrs? attrs, Object? content, List<Mark>? marks]) {
    final computed = computeAttrs(attrs);
    var fragment = Fragment.from(content);
    if (fragment.size > 0) {
      final before = contentMatch.fillBefore(fragment);
      if (before == null) return null;
      fragment = before.append(fragment);
    }
    final matched = contentMatch.matchFragment(fragment);
    final after = matched?.fillBefore(Fragment.empty, true);
    if (after == null) return null;
    return Node(this, computed, fragment.append(after), Mark.setFrom(marks));
  }

  bool validContent(Fragment content) {
    final result = contentMatch.matchFragment(content);
    if (result == null || !result.validEnd) return false;
    for (var index = 0; index < content.childCount; index++) {
      if (!allowsMarks(content.child(index).marks)) return false;
    }
    return true;
  }

  void checkContent(Fragment content) {
    if (!validContent(content)) {
      final description = content.toString();
      throw RangeError('Invalid content for node $name: ${description.length > 50 ? description.substring(0, 50) : description}');
    }
  }

  void checkAttrs(Attrs attrs) {
    Attribute.checkValues(this.attrs, attrs, 'node', name);
  }

  bool allowsMarkType(MarkType markType) {
    return markSet == null || markSet!.contains(markType);
  }

  bool allowsMarks(List<Mark> marks) {
    if (markSet == null) return true;
    for (final mark in marks) {
      if (!allowsMarkType(mark.type)) return false;
    }
    return true;
  }

  List<Mark> allowedMarks(List<Mark> marks) {
    if (markSet == null) return marks;
    List<Mark>? copy;
    for (var index = 0; index < marks.length; index++) {
      if (!allowsMarkType(marks[index].type)) {
        copy ??= marks.sublist(0, index);
      } else if (copy != null) {
        copy.add(marks[index]);
      }
    }
    return copy == null ? marks : (copy.isNotEmpty ? copy : Mark.none);
  }

  static Map<String, NodeType> compile(Map<String, NodeSpec> nodes, Schema schema) {
    final result = <String, NodeType>{};
    nodes.forEach((name, spec) => result[name] = NodeType(name, schema, spec));
    final topType = schema.spec.topNode ?? 'doc';
    if (!result.containsKey(topType)) throw RangeError("Schema is missing its top node type ('$topType')");
    if (!result.containsKey('text')) throw RangeError("Every schema needs a 'text' type");
    if (result['text']!.attrs.isNotEmpty) throw RangeError('The text node type should not have attributes');
    return result;
  }

  @override
  String toString() => 'NodeType($name)';
}

class MarkType {
  final String name;
  final int rank;
  final Schema schema;
  final MarkSpec spec;
  final Map<String, Attribute> attrs;
  late List<MarkType> excluded;
  Mark? instance;

  MarkType(this.name, this.rank, this.schema, this.spec) : attrs = Attribute.initialize(name, spec.attrs) {
    final defaults = Attribute.defaults(attrs);
    instance = defaults != null ? Mark(this, defaults) : null;
  }

  Mark create([Attrs? attrs]) {
    if (attrs == null && instance != null) return instance!;
    return Mark(this, Attribute.compute(this.attrs, attrs));
  }

  static Map<String, MarkType> compile(Map<String, MarkSpec> marks, Schema schema) {
    final result = <String, MarkType>{};
    var rank = 0;
    marks.forEach((name, spec) => result[name] = MarkType(name, rank++, schema, spec));
    return result;
  }

  List<Mark> removeFromSet(List<Mark> set) {
    var result = set;
    for (var index = 0; index < result.length; index++) {
      if (identical(result[index].type, this)) {
        result = [...result.sublist(0, index), ...result.sublist(index + 1)];
        index--;
      }
    }
    return result;
  }

  Mark? isInSet(List<Mark> set) {
    for (final mark in set) {
      if (identical(mark.type, this)) return mark;
    }
    return null;
  }

  bool excludes(MarkType other) => excluded.contains(other);

  void checkAttrs(Attrs attrs) {
    Attribute.checkValues(this.attrs, attrs, 'mark', name);
  }

  @override
  String toString() => 'MarkType($name)';
}

class Schema {
  final SchemaSpec spec;
  late final Map<String, NodeType> nodes;
  late final Map<String, MarkType> marks;
  NodeType? linebreakReplacement;
  late final NodeType topNodeType;
  final Map<String, Object?> cached = {};

  Schema(this.spec) {
    nodes = NodeType.compile(spec.nodes, this);
    marks = MarkType.compile(spec.marks, this);
    final contentExpressionCache = <String, ContentMatch>{};
    for (final entry in nodes.entries) {
      if (marks.containsKey(entry.key)) throw RangeError('${entry.key} can not be both a node and a mark');
      final type = entry.value;
      final contentExpression = type.spec.content ?? '';
      final markExpression = type.spec.marks;
      type.contentMatch = contentExpressionCache.putIfAbsent(contentExpression, () => ContentMatch.parse(contentExpression, nodes));
      type.inlineContent = type.contentMatch.inlineContent;
      if (type.spec.linebreakReplacement) {
        if (linebreakReplacement != null) throw RangeError('Multiple linebreak nodes defined');
        if (!type.isInline || !type.isLeaf) throw RangeError('Linebreak replacement nodes must be inline leaf nodes');
        linebreakReplacement = type;
      }
      type.markSet = markExpression == '_'
          ? null
          : markExpression != null && markExpression.isNotEmpty
              ? gatherMarks(markExpression.split(' '))
              : markExpression == '' || !type.inlineContent
                  ? <MarkType>[]
                  : null;
    }
    for (final type in marks.values) {
      final excludes = type.spec.excludes;
      type.excluded = excludes == null ? [type] : (excludes == '' ? <MarkType>[] : gatherMarks(excludes.split(' ')));
    }
    topNodeType = nodes[spec.topNode ?? 'doc']!;
    cached['wrappings'] = <String, Object?>{};
  }

  List<MarkType> gatherMarks(List<String> names) {
    final found = <MarkType>[];
    for (final name in names) {
      final mark = marks[name];
      var matched = mark != null;
      if (mark != null) {
        found.add(mark);
      } else {
        for (final candidate in marks.values) {
          if (name == '_' || (candidate.spec.group != null && candidate.spec.group!.split(' ').contains(name))) {
            found.add(candidate);
            matched = true;
          }
        }
      }
      if (!matched) throw FormatException("Unknown mark type: '$name'");
    }
    return found;
  }

  Node node(Object type, [Attrs? attrs, Object? content, List<Mark>? marks]) {
    NodeType nodeType;
    if (type is String) {
      nodeType = this.nodeType(type);
    } else if (type is NodeType) {
      if (!identical(type.schema, this)) throw RangeError('Node type from different schema used (${type.name})');
      nodeType = type;
    } else {
      throw RangeError('Invalid node type: $type');
    }
    return nodeType.createChecked(attrs, content, marks);
  }

  Node text(String text, [List<Mark>? marks]) {
    final type = nodes['text']!;
    return TextNode(type, type.defaultAttrs ?? Node.emptyAttrs, text, Mark.setFrom(marks));
  }

  Mark mark(Object type, [Attrs? attrs]) {
    final markType = type is String ? marks[type]! : type as MarkType;
    return markType.create(attrs);
  }

  Node nodeFromJson(Object? json) => Node.fromJson(this, json);

  Mark markFromJson(Object? json) => Mark.fromJson(this, json);

  NodeType nodeType(String name) {
    final found = nodes[name];
    if (found == null) throw RangeError('Unknown node type: $name');
    return found;
  }
}
