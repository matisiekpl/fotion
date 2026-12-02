import '../model/model.dart';
import '../transform/transform.dart';
import 'state.dart';

typedef Command = bool Function(EditorState state, void Function(Transaction transaction)? dispatch, EditorViewInterface? view);

class TransactionFlags {
  static const int selection = 1;
  static const int marks = 2;
  static const int scroll = 4;
}

class Transaction extends Transform {
  static int Function() clock = () => DateTime.now().millisecondsSinceEpoch;

  int time;
  Selection currentSelection;
  int currentSelectionFor = 0;
  int updated = 0;
  final Map<String, Object?> meta = {};
  List<Mark>? storedMarks;

  Transaction(EditorState state)
      : time = Transaction.clock(),
        currentSelection = state.selection,
        storedMarks = state.storedMarks,
        super(state.doc);

  Selection get selection {
    if (currentSelectionFor < steps.length) {
      currentSelection = currentSelection.map(doc, mapping.slice(currentSelectionFor));
      currentSelectionFor = steps.length;
    }
    return currentSelection;
  }

  Transaction setSelection(Selection selection) {
    if (!identical(selection.resolvedFrom.doc, doc)) {
      throw RangeError('Selection passed to setSelection must point at the current document');
    }
    currentSelection = selection;
    currentSelectionFor = steps.length;
    updated = (updated | TransactionFlags.selection) & ~TransactionFlags.marks;
    storedMarks = null;
    return this;
  }

  bool get selectionSet => (updated & TransactionFlags.selection) > 0;

  Transaction setStoredMarks(List<Mark>? marks) {
    storedMarks = marks;
    updated |= TransactionFlags.marks;
    return this;
  }

  Transaction ensureMarks(List<Mark> marks) {
    if (!Mark.sameSet(storedMarks ?? selection.resolvedFrom.marks(), marks)) setStoredMarks(marks);
    return this;
  }

  Transaction addStoredMark(Mark mark) {
    return ensureMarks(mark.addToSet(storedMarks ?? selection.resolvedHead.marks()));
  }

  Transaction removeStoredMark(Object mark) {
    final current = storedMarks ?? selection.resolvedHead.marks();
    return ensureMarks(mark is Mark ? mark.removeFromSet(current) : (mark as MarkType).removeFromSet(current));
  }

  bool get storedMarksSet => (updated & TransactionFlags.marks) > 0;

  @override
  void addStep(Step step, Node document) {
    super.addStep(step, document);
    updated = updated & ~TransactionFlags.marks;
    storedMarks = null;
  }

  Transaction setTime(int time) {
    this.time = time;
    return this;
  }

  Transaction replaceSelection(Slice slice) {
    selection.replace(this, slice);
    return this;
  }

  Transaction replaceSelectionWith(Node node, [bool inheritMarks = true]) {
    final current = selection;
    var replacement = node;
    if (inheritMarks) {
      replacement = replacement.mark(
        storedMarks ??
            (current.empty ? current.resolvedFrom.marks() : (current.resolvedFrom.marksAcross(current.resolvedTo) ?? Mark.none)),
      );
    }
    current.replaceWith(this, replacement);
    return this;
  }

  Transaction deleteSelection() {
    selection.replace(this);
    return this;
  }

  Transaction insertText(String text, [int? from, int? to]) {
    final schema = doc.type.schema;
    if (from == null) {
      if (text.isEmpty) return deleteSelection();
      return replaceSelectionWith(schema.text(text), true);
    }
    final end = to ?? from;
    if (text.isEmpty) {
      deleteRange(from, end);
      return this;
    }
    var marks = storedMarks;
    if (marks == null) {
      final resolvedFrom = doc.resolve(from);
      marks = end == from ? resolvedFrom.marks() : resolvedFrom.marksAcross(doc.resolve(end));
    }
    replaceRangeWith(from, end, schema.text(text, marks));
    if (!selection.empty && selection.to == from + text.length) setSelection(Selection.near(selection.resolvedTo));
    return this;
  }

  static String metaKey(Object key) {
    if (key is String) return key;
    if (key is Plugin) return key.key;
    if (key is PluginKey) return key.key;
    throw ArgumentError('Invalid meta key $key');
  }

  Transaction setMeta(Object key, Object? value) {
    meta[Transaction.metaKey(key)] = value;
    return this;
  }

  Object? getMeta(Object key) => meta[Transaction.metaKey(key)];

  bool get isGeneric => meta.isEmpty;

  Transaction scrollIntoView() {
    updated |= TransactionFlags.scroll;
    return this;
  }

  bool get scrolledIntoView => (updated & TransactionFlags.scroll) > 0;

  @override
  Transaction step(Step step) {
    super.step(step);
    return this;
  }

  @override
  Transaction replace(int from, [int? to, Slice? slice]) {
    super.replace(from, to, slice);
    return this;
  }

  @override
  Transaction replaceWith(int from, int to, Object content) {
    super.replaceWith(from, to, content);
    return this;
  }

  @override
  Transaction delete(int from, int to) {
    super.delete(from, to);
    return this;
  }

  @override
  Transaction insert(int position, Object content) {
    super.insert(position, content);
    return this;
  }

  @override
  Transaction replaceRange(int from, int to, Slice slice) {
    super.replaceRange(from, to, slice);
    return this;
  }

  @override
  Transaction replaceRangeWith(int from, int to, Node node) {
    super.replaceRangeWith(from, to, node);
    return this;
  }

  @override
  Transaction deleteRange(int from, int to) {
    super.deleteRange(from, to);
    return this;
  }

  @override
  Transaction lift(NodeRange range, int target) {
    super.lift(range, target);
    return this;
  }

  @override
  Transaction join(int position, [int depth = 1]) {
    super.join(position, depth);
    return this;
  }

  @override
  Transaction wrap(NodeRange range, List<NodeTypeWithAttrs> wrappers) {
    super.wrap(range, wrappers);
    return this;
  }

  @override
  Transaction setBlockType(int from, int? to, NodeType type, [Object? attrs]) {
    super.setBlockType(from, to, type, attrs);
    return this;
  }

  @override
  Transaction setNodeMarkup(int position, [NodeType? type, Attrs? attrs, List<Mark>? marks]) {
    super.setNodeMarkup(position, type, attrs, marks);
    return this;
  }

  @override
  Transaction setNodeAttribute(int position, String attribute, Object? value) {
    super.setNodeAttribute(position, attribute, value);
    return this;
  }

  @override
  Transaction setDocAttribute(String attribute, Object? value) {
    super.setDocAttribute(attribute, value);
    return this;
  }

  @override
  Transaction addNodeMark(int position, Mark mark) {
    super.addNodeMark(position, mark);
    return this;
  }

  @override
  Transaction removeNodeMark(int position, Object mark) {
    super.removeNodeMark(position, mark);
    return this;
  }

  @override
  Transaction split(int position, [int depth = 1, List<NodeTypeWithAttrs?>? typesAfter]) {
    super.split(position, depth, typesAfter);
    return this;
  }

  @override
  Transaction addMark(int from, int to, Mark mark) {
    super.addMark(from, to, mark);
    return this;
  }

  @override
  Transaction removeMark(int from, int to, [Object? mark]) {
    super.removeMark(from, to, mark);
    return this;
  }

  @override
  Transaction clearIncompatible(int position, NodeType parentType, [ContentMatch? match]) {
    super.clearIncompatible(position, parentType, match);
    return this;
  }
}
