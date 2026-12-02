import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/history/history.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';
import 'package:fotion/src/transform/transform.dart';

import '../support/schema.dart';

void main() {
  final defaultPlugin = History.plugin();

  EditorState makeState({Node? document, HistoryOptions? options, bool preserveItems = false, List<Plugin> plugins = const []}) {
    final list = <Plugin>[options != null ? History.plugin(options) : defaultPlugin];
    if (preserveItems) list.add(Plugin(const PluginSpec(historyPreserveItems: true)));
    return EditorState.create(EditorStateConfig(schema: schema, plugins: [...list, ...plugins], doc: document));
  }

  EditorState type(EditorState state, String text) => state.apply(state.transaction.insertText(text));

  EditorState command(EditorState state, Command command) {
    var current = state;
    command(current, (transaction) => current = current.apply(transaction), null);
    return current;
  }

  void compress(EditorState state) {
    final history = History.key.getState(state)!;
    history.done = history.done.compress();
  }

  test('enables undo', () {
    var state = makeState();
    state = type(state, 'a');
    state = type(state, 'b');
    expect(state.doc, equalsNode(doc(p('ab'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p())));
  });

  test('enables redo', () {
    var state = makeState();
    state = type(state, 'a');
    state = type(state, 'b');
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p())));
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p('ab'))));
  });

  test('tracks multiple levels of history', () {
    var state = makeState();
    state = type(state, 'a');
    state = type(state, 'b');
    state = state.apply(state.transaction.insertText('c', 1));
    expect(state.doc, equalsNode(doc(p('cab'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('ab'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p())));
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p('ab'))));
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p('cab'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('ab'))));
  });

  test('starts a new event when newGroupDelay elapses', () {
    var state = makeState(options: const HistoryOptions(newGroupDelay: 1000));
    state = state.apply(state.transaction.insertText('a').setTime(1000));
    state = state.apply(state.transaction.insertText('b').setTime(1600));
    expect(History.undoDepth(state), 1);
    state = state.apply(state.transaction.insertText('c').setTime(2700));
    expect(History.undoDepth(state), 2);
    state = command(state, History.undo);
    state = state.apply(state.transaction.insertText('d').setTime(2800));
    expect(History.undoDepth(state), 2);
  });

  test('uses the injectable clock for transaction time', () {
    final original = Transaction.clock;
    var now = 1000;
    Transaction.clock = () => now;
    addTearDown(() => Transaction.clock = original);
    var state = makeState(options: const HistoryOptions(newGroupDelay: 1000));
    state = type(state, 'a');
    now = 1500;
    state = type(state, 'b');
    expect(History.undoDepth(state), 1);
    now = 3000;
    state = type(state, 'c');
    expect(History.undoDepth(state), 2);
  });

  test('starts a new event for non-adjacent changes', () {
    var state = makeState(document: doc(p('abc')), options: const HistoryOptions(newGroupDelay: 1000));
    state = state.apply(state.transaction.insertText('x', 1));
    state = state.apply(state.transaction.insertText('y', 5));
    expect(History.undoDepth(state), 2);
  });

  test("doesn't get confused by non-replacement steps when checking adjacency", () {
    var state = makeState(document: doc(p()), options: const HistoryOptions(newGroupDelay: 1000));
    state = state.apply(state.transaction.insertText('x', 1).addMark(1, 2, schema.marks['em']!.create()));
    state = state.apply(state.transaction.insertText('y', 2).addMark(2, 3, schema.marks['em']!.create()));
    expect(History.undoDepth(state), 1);
  });

  test("allows changes that aren't part of the history", () {
    var state = makeState();
    state = type(state, 'hello');
    state = state.apply(state.transaction.insertText('oops', 1).setMeta('addToHistory', false));
    state = state.apply(state.transaction.insertText('!', 10).setMeta('addToHistory', false));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('oops!'))));
  });

  test("doesn't get confused by an undo not adding any redo item", () {
    var state = makeState();
    state = state.apply(state.transaction.insertText('foo'));
    state = state.apply(state.transaction.replaceWith(1, 4, schema.text('bar')).setMeta('addToHistory', false));
    state = command(state, History.undo);
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p('bar'))));
  });

  void unsyncedComplex(EditorState initial, bool doCompress) {
    var state = initial;
    state = type(state, 'hello');
    state = state.apply(History.closeHistory(state.transaction));
    state = type(state, '!');
    state = state.apply(state.transaction.insertText('....', 1).setMeta('addToHistory', false));
    state = state.apply(state.transaction.split(3));
    expect(state.doc, equalsNode(doc(p('..'), p('..hello!'))));
    state = state.apply(state.transaction.split(2).setMeta('addToHistory', false));
    if (doCompress) compress(state);
    state = command(state, History.undo);
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('.'), p('...hello'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('.'), p('...'))));
  }

  test('can handle complex editing sequences', () => unsyncedComplex(makeState(), false));

  test('can handle complex editing sequences with compression', () => unsyncedComplex(makeState(), true));

  test('supports overlapping edits', () {
    var state = makeState();
    state = type(state, 'hello');
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.delete(1, 6));
    expect(state.doc, equalsNode(doc(p())));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('hello'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p())));
  });

  test("supports overlapping edits that aren't collapsed", () {
    var state = makeState();
    state = state.apply(state.transaction.insertText('h', 1).setMeta('addToHistory', false));
    state = type(state, 'ello');
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.delete(1, 6));
    expect(state.doc, equalsNode(doc(p())));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('hello'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('h'))));
  });

  test('supports overlapping unsynced deletes', () {
    var state = makeState();
    state = type(state, 'hi');
    state = state.apply(History.closeHistory(state.transaction));
    state = type(state, 'hello');
    state = state.apply(state.transaction.delete(1, 8).setMeta('addToHistory', false));
    expect(state.doc, equalsNode(doc(p())));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p())));
  });

  test('can go back and forth through history multiple times', () {
    var state = makeState();
    state = type(state, 'one');
    state = type(state, ' two');
    state = state.apply(History.closeHistory(state.transaction));
    state = type(state, ' three');
    state = state.apply(state.transaction.insertText('zero ', 1));
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.split(1));
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 1)));
    state = type(state, 'top');
    for (var round = 0; round < 6; round++) {
      final redoing = round % 2 == 1;
      for (var step = 0; step < 4; step++) {
        state = command(state, redoing ? History.redo : History.undo);
      }
      expect(state.doc, equalsNode(redoing ? doc(p('top'), p('zero one two three')) : doc(p())));
    }
  });

  test('supports non-tracked changes next to tracked changes', () {
    var state = makeState();
    state = type(state, 'o');
    state = state.apply(state.transaction.split(1));
    state = state.apply(state.transaction.insertText('zzz', 4).setMeta('addToHistory', false));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('zzz'))));
  });

  test('can go back and forth through history when preserving items', () {
    var state = makeState();
    state = type(state, 'one');
    state = type(state, ' two');
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.insertText('xxx', state.selection.head).setMeta('addToHistory', false));
    state = type(state, ' three');
    state = state.apply(state.transaction.insertText('zero ', 1));
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.split(1));
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 1)));
    state = type(state, 'top');
    state = state.apply(state.transaction.insertText('yyy', 1).setMeta('addToHistory', false));
    for (var round = 0; round < 3; round++) {
      if (round == 2) compress(state);
      for (var step = 0; step < 4; step++) {
        state = command(state, History.undo);
      }
      expect(state.doc, equalsNode(doc(p('yyyxxx'))));
      for (var step = 0; step < 4; step++) {
        state = command(state, History.redo);
      }
      expect(state.doc, equalsNode(doc(p('yyytop'), p('zero one twoxxx three'))));
    }
  });

  test('restores selection on undo', () {
    var state = makeState();
    state = type(state, 'hi');
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 1, 3)));
    final selection = state.selection;
    state = state.apply(state.transaction.replaceWith(selection.from, selection.to, schema.text('hello')));
    expect(state.selection.eq(TextSelection.create(state.doc, 1, 6)), isTrue);
    state = command(state, History.undo);
    expect(state.selection.eq(selection), isTrue);
    state = command(state, History.redo);
    expect(state.selection.eq(TextSelection.create(state.doc, 6)), isTrue);
  });

  test('rebases selection on undo', () {
    var state = makeState();
    state = type(state, 'hi');
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 1, 3)));
    state = state.apply(state.transaction.insert(1, schema.text('hello')));
    state = state.apply(state.transaction.insert(1, schema.text('---')).setMeta('addToHistory', false));
    state = command(state, History.undo);
    expect(state.selection.head, 6);
  });

  test('handles change overwriting in item-preserving mode', () {
    var state = makeState(preserveItems: true, options: const HistoryOptions());
    state = type(state, 'a');
    state = type(state, 'b');
    state = state.apply(History.closeHistory(state.transaction));
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 1, 3)));
    state = type(state, 'c');
    state = command(state, History.undo);
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p())));
  });

  test('supports querying for the undo and redo depth', () {
    var state = makeState();
    state = type(state, 'a');
    expect(History.undoDepth(state), 1);
    expect(History.redoDepth(state), 0);
    state = state.apply(state.transaction.insertText('b', 1).setMeta('addToHistory', false));
    expect(History.undoDepth(state), 1);
    expect(History.redoDepth(state), 0);
    state = command(state, History.undo);
    expect(History.undoDepth(state), 0);
    expect(History.redoDepth(state), 1);
    state = command(state, History.redo);
    expect(History.undoDepth(state), 1);
    expect(History.redoDepth(state), 0);
  });

  test('all functions gracefully handle EditorStates without history', () {
    final state = EditorState.create(EditorStateConfig(schema: schema));
    expect(History.undoDepth(state), 0);
    expect(History.redoDepth(state), 0);
    expect(History.undo(state, null, null), isFalse);
    expect(History.redo(state, null, null), isFalse);
  });

  test('truncates history', () {
    var state = makeState(options: const HistoryOptions(depth: 2));
    for (var index = 1; index < 40; ++index) {
      state = type(state, 'a');
      state = state.apply(History.closeHistory(state.transaction));
      expect(History.undoDepth(state), (index - 2).remainder(21) + 2);
    }
  });

  test('supports transactions with multiple steps', () {
    var state = makeState();
    state = state.apply(state.transaction.insertText('a').insertText('b'));
    state = state.apply(state.transaction.insertText('c', 1));
    expect(state.doc, equalsNode(doc(p('cab'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('ab'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p())));
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p('ab'))));
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p('cab'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('ab'))));
  });

  test('combines appended transactions in the event started by the base transaction', () {
    var state = makeState(document: doc(p('x')), plugins: [
      Plugin(PluginSpec(appendTransaction: (transactions, oldState, newState) {
        if (newState.doc.content.size == 4) return newState.transaction.insert(1, schema.text('A'));
        return null;
      })),
    ]);
    state = state.apply(state.transaction.insert(2, schema.text('I')));
    expect(state.doc, equalsNode(doc(p('AxI'))));
    expect(History.undoDepth(state), 1);
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('x'))));
  });

  Plugin addingPlugin() {
    return Plugin(PluginSpec(appendTransaction: (transactions, oldState, newState) {
      final add = transactions[0].getMeta('add');
      if (add is String) return newState.transaction.insert(1, schema.text(add));
      return null;
    }));
  }

  test('includes transactions appended to undo in the redo history', () {
    var state = makeState(document: doc(p('x')), plugins: [addingPlugin()]);
    state = state.apply(state.transaction.insert(2, schema.text('I')).setMeta('add', 'A'));
    expect(state.doc, equalsNode(doc(p('AxI'))));
    History.undo(state, (transaction) => state = state.apply(transaction.setMeta('add', 'B')), null);
    expect(state.doc, equalsNode(doc(p('Bx'))));
    History.redo(state, (transaction) => state = state.apply(transaction.setMeta('add', 'C')), null);
    expect(state.doc, equalsNode(doc(p('CAxI'))));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('Bx'))));
  });

  test("doesn't close the history on appended transactions", () {
    var state = makeState(document: doc(p('x')), plugins: [addingPlugin()]);
    state = state.apply(state.transaction.insert(2, schema.text('R')).setMeta('add', 'A'));
    state = state.apply(state.transaction.insert(3, schema.text('M')));
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('x'))));
  });

  test('supports rebasing', () {
    var state = makeState();
    state = type(state, 'base');
    state = state.apply(History.closeHistory(state.transaction));
    final baseDocument = state.doc;
    final rightStep = ReplaceStep(5, 5, Slice(Fragment.from(schema.text(' right')), 0, 0));
    state = state.apply(state.transaction.step(rightStep));
    expect(state.doc, equalsNode(doc(p('base right'))));
    expect(History.undoDepth(state), 2);
    final leftStep = ReplaceStep(1, 1, Slice(Fragment.from(schema.text('left ')), 0, 0));
    final transaction = state.transaction;
    transaction.step(rightStep.invert(baseDocument));
    transaction.step(leftStep);
    transaction.step(rightStep.map(transaction.mapping.slice(1))!);
    transaction.mapping.setMirror(0, transaction.steps.length - 1);
    transaction.setMeta('addToHistory', false);
    transaction.setMeta('rebased', 1);
    state = state.apply(transaction);
    expect(state.doc, equalsNode(doc(p('left base right'))));
    expect(History.undoDepth(state), 2);
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('left base'))));
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p('left base right'))));
  });

  test('properly maps selection when rebasing', () {
    var state = makeState(document: doc(p('123456789ABCD')));
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 6, 13)));
    state = state.apply(state.transaction.delete(6, 13));
    final rebase = state.transaction
        .insert(6, schema.text('6789ABC'))
        .insert(14, schema.text('E'))
        .delete(6, 13)
        .setMeta('rebased', 1)
        .setMeta('addToHistory', false);
    rebase.mapping.setMirror(0, 2);
    state = state.apply(rebase);
    state = command(state, History.undo);
    expect(state.doc, equalsNode(doc(p('123456789ABCDE'))));
  });

  test('marks undo transactions as history transactions', () {
    var state = makeState();
    state = type(state, 'a');
    Transaction? dispatched;
    History.undo(state, (transaction) => dispatched = transaction, null);
    expect(History.isHistoryTransaction(dispatched!), isTrue);
    expect(dispatched!.scrolledIntoView, isTrue);
    History.undoNoScroll(state, (transaction) => dispatched = transaction, null);
    expect(dispatched!.scrolledIntoView, isFalse);
    expect(History.isHistoryTransaction(state.transaction), isFalse);
  });

  test('stores a selection near a mark change for redo', () {
    var state = makeState(document: doc(p('hello world')));
    state = state.apply(state.transaction.addMark(1, 6, schema.marks['em']!.create()));
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 12)));
    state = command(state, History.undo);
    state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 1)));
    state = command(state, History.redo);
    expect(state.doc, equalsNode(doc(p(em('hello'), ' world'))));
    expect(state.selection.head, 6);
  });

  test('groups changes sharing a composition id', () {
    var state = makeState(document: doc(p('abc')), options: const HistoryOptions(newGroupDelay: 1000));
    state = state.apply(state.transaction.insertText('x', 1).setMeta('composition', 1));
    state = state.apply(state.transaction.insertText('y', 5).setMeta('composition', 1));
    expect(History.undoDepth(state), 1);
    state = state.apply(state.transaction.insertText('z', 1).setMeta('composition', 2));
    expect(History.undoDepth(state), 2);
  });
}
