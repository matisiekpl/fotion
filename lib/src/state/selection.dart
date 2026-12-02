import '../model/model.dart';
import '../transform/transform.dart';
import 'transaction.dart';

typedef SelectionDeserializer = Selection Function(Node document, Map<String, Object?> json);

abstract class SelectionBookmark {
  SelectionBookmark map(Mappable mapping);

  Selection resolve(Node document);
}

class SelectionRange {
  final ResolvedPos resolvedFrom;
  final ResolvedPos resolvedTo;

  SelectionRange(this.resolvedFrom, this.resolvedTo);
}

abstract class Selection {
  final ResolvedPos resolvedAnchor;
  final ResolvedPos resolvedHead;
  final List<SelectionRange> ranges;

  Selection(this.resolvedAnchor, this.resolvedHead, [List<SelectionRange>? ranges])
      : ranges = ranges ?? [SelectionRange(resolvedAnchor.min(resolvedHead), resolvedAnchor.max(resolvedHead))];

  int get anchor => resolvedAnchor.pos;

  int get head => resolvedHead.pos;

  int get from => resolvedFrom.pos;

  int get to => resolvedTo.pos;

  ResolvedPos get resolvedFrom => ranges[0].resolvedFrom;

  ResolvedPos get resolvedTo => ranges[0].resolvedTo;

  bool get empty {
    for (final range in ranges) {
      if (range.resolvedFrom.pos != range.resolvedTo.pos) return false;
    }
    return true;
  }

  bool get visible => true;

  bool eq(Selection selection);

  Selection map(Node document, Mappable mapping);

  Slice content() => resolvedFrom.doc.slice(from, to, true);

  void replace(Transaction transaction, [Slice? content]) {
    final replacement = content ?? Slice.empty;
    var lastNode = replacement.content.lastChild;
    Node? lastParent;
    for (var index = 0; index < replacement.openEnd; index++) {
      lastParent = lastNode;
      lastNode = lastNode!.lastChild;
    }
    final mapFrom = transaction.steps.length;
    for (var index = 0; index < ranges.length; index++) {
      final range = ranges[index];
      final mapping = transaction.mapping.slice(mapFrom);
      transaction.replaceRange(
        mapping.map(range.resolvedFrom.pos),
        mapping.map(range.resolvedTo.pos),
        index > 0 ? Slice.empty : replacement,
      );
      if (index == 0) {
        final inline = lastNode != null ? lastNode.isInline : (lastParent != null && lastParent.isTextblock);
        Selection.selectionToInsertionEnd(transaction, mapFrom, inline ? -1 : 1);
      }
    }
  }

  void replaceWith(Transaction transaction, Node node) {
    final mapFrom = transaction.steps.length;
    for (var index = 0; index < ranges.length; index++) {
      final range = ranges[index];
      final mapping = transaction.mapping.slice(mapFrom);
      final rangeFrom = mapping.map(range.resolvedFrom.pos);
      final rangeTo = mapping.map(range.resolvedTo.pos);
      if (index > 0) {
        transaction.deleteRange(rangeFrom, rangeTo);
      } else {
        transaction.replaceRangeWith(rangeFrom, rangeTo, node);
        Selection.selectionToInsertionEnd(transaction, mapFrom, node.isInline ? -1 : 1);
      }
    }
  }

  Map<String, Object?> toJson();

  SelectionBookmark getBookmark() => TextSelection.between(resolvedAnchor, resolvedHead).getBookmark();

  static Selection? findFrom(ResolvedPos position, int direction, [bool textOnly = false]) {
    final inner = position.parent.inlineContent
        ? TextSelection(position)
        : findSelectionIn(position.node(0), position.parent, position.pos, position.index(), direction, textOnly);
    if (inner != null) return inner;
    for (var depth = position.depth - 1; depth >= 0; depth--) {
      final found = direction < 0
          ? findSelectionIn(position.node(0), position.node(depth), position.before(depth + 1), position.index(depth), direction, textOnly)
          : findSelectionIn(position.node(0), position.node(depth), position.after(depth + 1), position.index(depth) + 1, direction, textOnly);
      if (found != null) return found;
    }
    return null;
  }

  static Selection near(ResolvedPos position, [int bias = 1]) {
    return findFrom(position, bias) ?? findFrom(position, -bias) ?? AllSelection(position.node(0));
  }

  static Selection atStart(Node document) {
    return findSelectionIn(document, document, 0, 0, 1) ?? AllSelection(document);
  }

  static Selection atEnd(Node document) {
    return findSelectionIn(document, document, document.content.size, document.childCount, -1) ?? AllSelection(document);
  }

  static final Map<String, SelectionDeserializer> classesById = {
    'text': TextSelection.fromJson,
    'node': NodeSelection.fromJson,
    'all': AllSelection.fromJson,
  };

  static Selection fromJson(Node document, Object? json) {
    if (json is! Map || json['type'] == null) throw RangeError('Invalid input for Selection.fromJSON');
    final deserializer = classesById[json['type']];
    if (deserializer == null) throw RangeError('No selection type ${json['type']} defined');
    return deserializer(document, json.cast<String, Object?>());
  }

  static SelectionDeserializer jsonID(String id, SelectionDeserializer deserializer) {
    if (classesById.containsKey(id)) throw RangeError('Duplicate use of selection JSON ID $id');
    classesById[id] = deserializer;
    return deserializer;
  }

  static Selection? findSelectionIn(Node document, Node node, int position, int index, int direction, [bool text = false]) {
    if (node.inlineContent) return TextSelection.create(document, position);
    var current = position;
    for (var childIndex = index - (direction > 0 ? 0 : 1);
        direction > 0 ? childIndex < node.childCount : childIndex >= 0;
        childIndex += direction) {
      final child = node.child(childIndex);
      if (!child.isAtom) {
        final inner = findSelectionIn(document, child, current + direction, direction < 0 ? child.childCount : 0, direction, text);
        if (inner != null) return inner;
      } else if (!text && NodeSelection.isSelectable(child)) {
        return NodeSelection.create(document, current - (direction < 0 ? child.nodeSize : 0));
      }
      current += child.nodeSize * direction;
    }
    return null;
  }

  static void selectionToInsertionEnd(Transaction transaction, int startLength, int bias) {
    final last = transaction.steps.length - 1;
    if (last < startLength) return;
    final step = transaction.steps[last];
    if (!(step is ReplaceStep || step is ReplaceAroundStep)) return;
    final map = transaction.mapping.maps[last];
    int? end;
    map.forEach((oldStart, oldEnd, newStart, newEnd) {
      end ??= newEnd;
    });
    transaction.setSelection(Selection.near(transaction.doc.resolve(end!), bias));
  }
}

class TextSelection extends Selection {
  TextSelection(ResolvedPos resolvedAnchor, [ResolvedPos? resolvedHead]) : super(resolvedAnchor, resolvedHead ?? resolvedAnchor);

  ResolvedPos? get resolvedCursor => resolvedAnchor.pos == resolvedHead.pos ? resolvedHead : null;

  @override
  Selection map(Node document, Mappable mapping) {
    final mappedHead = document.resolve(mapping.map(head));
    if (!mappedHead.parent.inlineContent) return Selection.near(mappedHead);
    final mappedAnchor = document.resolve(mapping.map(anchor));
    return TextSelection(mappedAnchor.parent.inlineContent ? mappedAnchor : mappedHead, mappedHead);
  }

  @override
  void replace(Transaction transaction, [Slice? content]) {
    final replacement = content ?? Slice.empty;
    super.replace(transaction, replacement);
    if (identical(replacement, Slice.empty)) {
      final marks = resolvedFrom.marksAcross(resolvedTo);
      if (marks != null) transaction.ensureMarks(marks);
    }
  }

  @override
  bool eq(Selection other) {
    return other is TextSelection && other.anchor == anchor && other.head == head;
  }

  @override
  SelectionBookmark getBookmark() => TextBookmark(anchor, head);

  @override
  Map<String, Object?> toJson() => {'type': 'text', 'anchor': anchor, 'head': head};

  static TextSelection fromJson(Node document, Map<String, Object?> json) {
    final anchor = json['anchor'];
    final head = json['head'];
    if (anchor is! num || head is! num) throw RangeError('Invalid input for TextSelection.fromJSON');
    return TextSelection(document.resolve(anchor.toInt()), document.resolve(head.toInt()));
  }

  static TextSelection create(Node document, int anchor, [int? head]) {
    final resolvedAnchor = document.resolve(anchor);
    return TextSelection(resolvedAnchor, head == null || head == anchor ? resolvedAnchor : document.resolve(head));
  }

  static Selection between(ResolvedPos resolvedAnchor, ResolvedPos resolvedHead, [int? bias]) {
    var anchorPosition = resolvedAnchor;
    var headPosition = resolvedHead;
    final distance = anchorPosition.pos - headPosition.pos;
    var direction = bias ?? 0;
    if (direction == 0 || distance != 0) direction = distance >= 0 ? 1 : -1;
    if (!headPosition.parent.inlineContent) {
      final found = Selection.findFrom(headPosition, direction, true) ?? Selection.findFrom(headPosition, -direction, true);
      if (found != null) {
        headPosition = found.resolvedHead;
      } else {
        return Selection.near(headPosition, direction);
      }
    }
    if (!anchorPosition.parent.inlineContent) {
      if (distance == 0) {
        anchorPosition = headPosition;
      } else {
        anchorPosition = (Selection.findFrom(anchorPosition, -direction, true) ?? Selection.findFrom(anchorPosition, direction, true))!.resolvedAnchor;
        if ((anchorPosition.pos < headPosition.pos) != (distance < 0)) anchorPosition = headPosition;
      }
    }
    return TextSelection(anchorPosition, headPosition);
  }
}

class TextBookmark implements SelectionBookmark {
  final int anchor;
  final int head;

  TextBookmark(this.anchor, this.head);

  @override
  SelectionBookmark map(Mappable mapping) => TextBookmark(mapping.map(anchor), mapping.map(head));

  @override
  Selection resolve(Node document) => TextSelection.between(document.resolve(anchor), document.resolve(head));
}

class NodeSelection extends Selection {
  final Node node;

  NodeSelection.withNode(ResolvedPos position, this.node) : super(position, position.node(0).resolve(position.pos + node.nodeSize));

  factory NodeSelection(ResolvedPos position) => NodeSelection.withNode(position, position.nodeAfter!);

  @override
  bool get visible => false;

  @override
  Selection map(Node document, Mappable mapping) {
    final result = mapping.mapResult(anchor);
    final position = document.resolve(result.pos);
    if (result.deleted) return Selection.near(position);
    return NodeSelection(position);
  }

  @override
  Slice content() => Slice(Fragment.from(node), 0, 0);

  @override
  bool eq(Selection other) => other is NodeSelection && other.anchor == anchor;

  @override
  Map<String, Object?> toJson() => {'type': 'node', 'anchor': anchor};

  @override
  SelectionBookmark getBookmark() => NodeBookmark(anchor);

  static NodeSelection fromJson(Node document, Map<String, Object?> json) {
    final anchor = json['anchor'];
    if (anchor is! num) throw RangeError('Invalid input for NodeSelection.fromJSON');
    return NodeSelection(document.resolve(anchor.toInt()));
  }

  static NodeSelection create(Node document, int from) => NodeSelection(document.resolve(from));

  static bool isSelectable(Node node) => !node.isText && node.type.spec.selectable;
}

class NodeBookmark implements SelectionBookmark {
  final int anchor;

  NodeBookmark(this.anchor);

  @override
  SelectionBookmark map(Mappable mapping) {
    final result = mapping.mapResult(anchor);
    return result.deleted ? TextBookmark(result.pos, result.pos) : NodeBookmark(result.pos);
  }

  @override
  Selection resolve(Node document) {
    final position = document.resolve(anchor);
    final node = position.nodeAfter;
    if (node != null && NodeSelection.isSelectable(node)) return NodeSelection(position);
    return Selection.near(position);
  }
}

class AllSelection extends Selection {
  AllSelection(Node document) : super(document.resolve(0), document.resolve(document.content.size));

  @override
  void replace(Transaction transaction, [Slice? content]) {
    if (content == null || identical(content, Slice.empty)) {
      transaction.delete(0, transaction.doc.content.size);
      final selection = Selection.atStart(transaction.doc);
      if (!selection.eq(transaction.selection)) transaction.setSelection(selection);
    } else {
      super.replace(transaction, content);
    }
  }

  @override
  Map<String, Object?> toJson() => {'type': 'all'};

  static AllSelection fromJson(Node document, Map<String, Object?> json) => AllSelection(document);

  @override
  Selection map(Node document, Mappable mapping) => AllSelection(document);

  @override
  bool eq(Selection other) => other is AllSelection;

  @override
  SelectionBookmark getBookmark() => AllBookmark.instance;
}

class AllBookmark implements SelectionBookmark {
  static final AllBookmark instance = AllBookmark();

  @override
  SelectionBookmark map(Mappable mapping) => this;

  @override
  Selection resolve(Node document) => AllSelection(document);
}
