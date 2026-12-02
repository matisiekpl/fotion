import 'dart:convert';

import 'compare.dart';
import 'content.dart';
import 'fragment.dart';
import 'mark.dart';
import 'replace.dart';
import 'resolved.dart';
import 'schema.dart';

class Node {
  final NodeType type;
  final Attrs attrs;
  final Fragment content;
  final List<Mark> marks;

  Node(this.type, this.attrs, [Fragment? content, List<Mark>? marks])
      : content = content ?? Fragment.empty,
        marks = marks ?? Mark.none;

  static const Attrs emptyAttrs = <String, Object?>{};

  List<Node> get children => content.content;

  String? get text => null;

  int get nodeSize => isLeaf ? 1 : 2 + content.size;

  int get childCount => content.childCount;

  Node child(int index) => content.child(index);

  Node? maybeChild(int index) => content.maybeChild(index);

  void forEach(void Function(Node node, int offset, int index) visitor) => content.forEach(visitor);

  void nodesBetween(int from, int to, NodeVisitor visitor, [int startPosition = 0]) {
    content.nodesBetween(from, to, visitor, startPosition, this);
  }

  void descendants(NodeVisitor visitor) {
    nodesBetween(0, content.size, visitor);
  }

  String get textContent {
    if (isLeaf && type.spec.leafText != null) return type.spec.leafText!(this);
    return textBetween(0, content.size, '');
  }

  String textBetween(int from, int to, [String? blockSeparator, Object? leafText]) {
    return content.textBetween(from, to, blockSeparator, leafText);
  }

  Node? get firstChild => content.firstChild;

  Node? get lastChild => content.lastChild;

  bool eq(Node other) {
    return identical(this, other) || (sameMarkup(other) && content.eq(other.content));
  }

  bool sameMarkup(Node other) {
    return hasMarkup(other.type, other.attrs, other.marks);
  }

  bool hasMarkup(NodeType type, [Attrs? attrs, List<Mark>? marks]) {
    return identical(this.type, type) &&
        DeepEquality.equal(this.attrs, attrs ?? type.defaultAttrs ?? emptyAttrs) &&
        Mark.sameSet(this.marks, marks ?? Mark.none);
  }

  Node copy([Fragment? content]) {
    if (identical(content, this.content)) return this;
    return Node(type, attrs, content, marks);
  }

  Node mark(List<Mark> marks) {
    return identical(marks, this.marks) ? this : Node(type, attrs, content, marks);
  }

  Node cut(int from, [int? to]) {
    final end = to ?? content.size;
    if (from == 0 && end == content.size) return this;
    return copy(content.cut(from, end));
  }

  Slice slice(int from, [int? to, bool includeParents = false]) {
    final end = to ?? content.size;
    if (from == end) return Slice.empty;
    final resolvedFrom = resolve(from);
    final resolvedTo = resolve(end);
    final depth = includeParents ? 0 : resolvedFrom.sharedDepth(end);
    final start = resolvedFrom.start(depth);
    final node = resolvedFrom.node(depth);
    final sliced = node.content.cut(resolvedFrom.pos - start, resolvedTo.pos - start);
    return Slice(sliced, resolvedFrom.depth - depth, resolvedTo.depth - depth);
  }

  Node replace(int from, int to, Slice slice) {
    return ReplaceAlgorithm.replace(resolve(from), resolve(to), slice);
  }

  Node? nodeAt(int position) {
    for (Node? node = this;;) {
      final found = node!.content.findIndex(position);
      node = node.maybeChild(found.index);
      if (node == null) return null;
      if (found.offset == position || node.isText) return node;
      position -= found.offset + 1;
    }
  }

  ({Node? node, int index, int offset}) childAfter(int position) {
    final found = content.findIndex(position);
    return (node: content.maybeChild(found.index), index: found.index, offset: found.offset);
  }

  ({Node? node, int index, int offset}) childBefore(int position) {
    if (position == 0) return (node: null, index: 0, offset: 0);
    final found = content.findIndex(position);
    if (found.offset < position) return (node: content.child(found.index), index: found.index, offset: found.offset);
    final node = content.child(found.index - 1);
    return (node: node, index: found.index - 1, offset: found.offset - node.nodeSize);
  }

  ResolvedPos resolve(int position) => ResolvedPos.resolveCached(this, position);

  ResolvedPos resolveNoCache(int position) => ResolvedPos.resolve(this, position);

  bool rangeHasMark(int from, int to, Object type) {
    var found = false;
    if (to > from) {
      nodesBetween(from, to, (node, position, parent, index) {
        if (type is Mark ? type.isInSet(node.marks) : (type as MarkType).isInSet(node.marks) != null) found = true;
        return !found;
      });
    }
    return found;
  }

  bool get isBlock => type.isBlock;

  bool get isTextblock => type.isTextblock;

  bool get inlineContent => type.inlineContent;

  bool get isInline => type.isInline;

  bool get isText => type.isText;

  bool get isLeaf => type.isLeaf;

  bool get isAtom => type.isAtom;

  @override
  String toString() {
    if (type.spec.toDebugString != null) return type.spec.toDebugString!(this);
    var name = type.name;
    if (content.size > 0) name += '(${content.toStringInner()})';
    return wrapMarks(marks, name);
  }

  static String wrapMarks(List<Mark> marks, String text) {
    var result = text;
    for (var index = marks.length - 1; index >= 0; index--) {
      result = '${marks[index].type.name}($result)';
    }
    return result;
  }

  ContentMatch contentMatchAt(int index) {
    final match = type.contentMatch.matchFragment(content, 0, index);
    if (match == null) throw StateError('Called contentMatchAt on a node with invalid content');
    return match;
  }

  bool canReplace(int from, int to, [Fragment? replacement, int start = 0, int? end]) {
    final fragment = replacement ?? Fragment.empty;
    final finish = end ?? fragment.childCount;
    final one = contentMatchAt(from).matchFragment(fragment, start, finish);
    final two = one?.matchFragment(content, to);
    if (two == null || !two.validEnd) return false;
    for (var index = start; index < finish; index++) {
      if (!type.allowsMarks(fragment.child(index).marks)) return false;
    }
    return true;
  }

  bool canReplaceWith(int from, int to, NodeType type, [List<Mark>? marks]) {
    if (marks != null && !this.type.allowsMarks(marks)) return false;
    final start = contentMatchAt(from).matchType(type);
    final end = start?.matchFragment(content, to);
    return end != null ? end.validEnd : false;
  }

  bool canAppend(Node other) {
    if (other.content.size > 0) return canReplace(childCount, childCount, other.content);
    return type.compatibleContent(other.type);
  }

  void check() {
    type.checkContent(content);
    Attribute.checkValues(type.attrs, attrs, 'node', type.name);
    var copy = Mark.none;
    for (final mark in marks) {
      Attribute.checkValues(mark.type.attrs, mark.attrs, 'mark', mark.type.name);
      copy = mark.addToSet(copy);
    }
    if (!Mark.sameSet(copy, marks)) {
      throw RangeError('Invalid collection of marks for node ${type.name}: ${marks.map((mark) => mark.type.name).join(',')}');
    }
    content.forEach((node, offset, index) => node.check());
  }

  Map<String, Object?> toJson() {
    final result = <String, Object?>{'type': type.name};
    if (attrs.isNotEmpty) result['attrs'] = Map<String, Object?>.of(attrs);
    if (content.size > 0) result['content'] = content.toJson();
    if (marks.isNotEmpty) result['marks'] = [for (final mark in marks) mark.toJson()];
    return result;
  }

  static Node fromJson(Schema schema, Object? json) {
    if (json is! Map) throw RangeError('Invalid input for Node.fromJSON');
    List<Mark>? marks;
    final marksJson = json['marks'];
    if (marksJson != null) {
      if (marksJson is! List) throw RangeError('Invalid mark data for Node.fromJSON');
      marks = [for (final mark in marksJson) schema.markFromJson(mark)];
    }
    if (json['type'] == 'text') {
      final text = json['text'];
      if (text is! String) throw RangeError('Invalid text node in JSON');
      return schema.text(text, marks);
    }
    final content = Fragment.fromJson(schema, json['content']);
    final attributes = json['attrs'];
    return schema
        .nodeType(json['type'] as String)
        .create(attributes is Map ? attributes.cast<String, Object?>() : null, content, marks);
  }
}

class TextNode extends Node {
  @override
  final String text;

  TextNode(NodeType type, Attrs attrs, this.text, [List<Mark>? marks]) : super(type, attrs, null, marks) {
    if (text.isEmpty) throw RangeError('Empty text nodes are not allowed');
  }

  @override
  String toString() {
    if (type.spec.toDebugString != null) return type.spec.toDebugString!(this);
    return Node.wrapMarks(marks, jsonEncode(text));
  }

  @override
  String get textContent => text;

  @override
  String textBetween(int from, int to, [String? blockSeparator, Object? leafText]) => text.substring(from, to);

  @override
  int get nodeSize => text.length;

  @override
  Node mark(List<Mark> marks) {
    return identical(marks, this.marks) ? this : TextNode(type, attrs, text, marks);
  }

  TextNode withText(String text) {
    if (text == this.text) return this;
    return TextNode(type, attrs, text, marks);
  }

  @override
  Node cut(int from, [int? to]) {
    final end = to ?? text.length;
    if (from == 0 && end == text.length) return this;
    return withText(text.substring(from, end));
  }

  @override
  bool eq(Node other) {
    return sameMarkup(other) && text == other.text;
  }

  @override
  Map<String, Object?> toJson() {
    final result = super.toJson();
    result['text'] = text;
    return result;
  }
}
