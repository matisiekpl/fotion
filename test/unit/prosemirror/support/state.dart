import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';

import 'builder.dart';

class StateTesting {
  static Selection selectionFor(Node document) {
    final anchor = document.tag['a'];
    if (anchor != null) {
      final resolvedAnchor = document.resolve(anchor);
      if (resolvedAnchor.parent.inlineContent) {
        final head = document.tag['b'];
        return TextSelection(resolvedAnchor, head != null ? document.resolve(head) : null);
      }
      return NodeSelection(resolvedAnchor);
    }
    return Selection.atStart(document);
  }

  static EditorState stateFor(Node document, {List<Plugin>? plugins}) {
    return EditorState.create(EditorStateConfig(doc: document, selection: selectionFor(document), plugins: plugins));
  }

  static void apply(Node document, Command command, Node? result, {EditorViewInterface? view}) {
    var state = stateFor(document);
    command(state, (transaction) => state = state.apply(transaction), view);
    expect(state.doc, equalsNode(result ?? document));
    if (result != null && result.tag['a'] != null) {
      final expected = selectionFor(result);
      expect(state.selection.eq(expected), isTrue, reason: 'selection ${state.selection.toJson()} vs ${expected.toJson()}');
    }
  }
}

class TestState {
  EditorState state;

  TestState({Selection? selection, Node? document, Schema? schema, List<Plugin>? plugins})
      : state = EditorState.create(EditorStateConfig(
          doc: document,
          schema: schema,
          selection: selection ?? (document != null ? StateTesting.selectionFor(document) : null),
          plugins: plugins,
        ));

  void apply(Transaction transaction) {
    state = state.apply(transaction);
  }

  bool command(Command command, [EditorViewInterface? view]) {
    return command(state, apply, view);
  }

  void type(String text) {
    apply(transaction.insertText(text));
  }

  void deleteSelection() {
    apply(transaction.deleteSelection());
  }

  void textSelection(int anchor, [int? head]) {
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, anchor, head)));
  }

  void nodeSelection(int position) {
    state = state.apply(state.transaction.setSelection(NodeSelection.create(state.doc, position)));
  }

  Node get doc => state.doc;

  Selection get selection => state.selection;

  Transaction get transaction => state.transaction;
}

class TestView implements EditorViewInterface {
  @override
  EditorState state;
  @override
  bool editable;
  @override
  bool composing;
  final bool Function(String direction, EditorState state)? endOfTextblockHandler;
  final List<Transaction> dispatched = [];

  TestView(this.state, {this.editable = true, this.composing = false, this.endOfTextblockHandler});

  @override
  void dispatch(Transaction transaction) {
    dispatched.add(transaction);
    state = state.apply(transaction);
  }

  @override
  bool endOfTextblock(String direction) {
    if (endOfTextblockHandler != null) return endOfTextblockHandler!(direction, state);
    final selection = state.selection;
    final head = selection.resolvedHead;
    if (!head.parent.inlineContent) return true;
    switch (direction) {
      case 'backward':
      case 'left':
      case 'up':
        return head.parentOffset == 0;
      default:
        return head.parentOffset == head.parent.content.size;
    }
  }
}
