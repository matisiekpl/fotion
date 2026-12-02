import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';

import '../support/schema.dart';
import '../support/state.dart';

void main() {
  final messageCountKey = PluginKey<int>('messageCount');
  final messageCountPlugin = Plugin<int>(PluginSpec(
    key: messageCountKey,
    state: StateField<int>(
      init: (config, instance) => 0,
      apply: (transaction, count, oldState, newState) => count + 1,
      toJson: (count) => count,
      fromJson: (config, value, state) => value as int,
    ),
  ));

  final transactionPlugin = Plugin(PluginSpec(
    filterTransaction: (transaction, state) => transaction.getMeta('filtered') != true,
    appendTransaction: (transactions, oldState, newState) {
      final last = transactions.isNotEmpty ? transactions[transactions.length - 1] : null;
      if (last != null && last.getMeta('append') == true) return newState.transaction.insertText('A');
      return null;
    },
  ));

  group('State', () {
    test('creates a default doc', () {
      final state = EditorState.create(EditorStateConfig(schema: schema));
      expect(state.doc, equalsNode(doc(p())));
    });

    test('creates a default selection', () {
      final state = EditorState.create(EditorStateConfig(doc: doc(p('foo'))));
      expect(state.selection.from, 1);
      expect(state.selection.to, 1);
    });

    test('applies transform transactions', () {
      final state = EditorState.create(EditorStateConfig(schema: schema));
      final newState = state.apply(state.transaction.insertText('hi'));
      expect(state.doc, equalsNode(doc(p())));
      expect(newState.doc, equalsNode(doc(p('hi'))));
      expect(newState.selection.from, 3);
    });

    test('supports plugin fields', () {
      final state = EditorState.create(EditorStateConfig(plugins: [messageCountPlugin], schema: schema));
      final newState = state.apply(state.transaction).apply(state.transaction);
      expect(messageCountPlugin.getState(state), 0);
      expect(messageCountPlugin.getState(newState), 2);
    });

    test('can be serialized to JSON', () {
      var state = EditorState.create(EditorStateConfig(plugins: [messageCountPlugin], doc: doc(p('ok'))));
      state = state.apply(state.transaction.setSelection(TextSelection.create(state.doc, 3)));
      final pluginProps = {'count': messageCountPlugin};
      final expected = {
        'doc': {
          'type': 'doc',
          'content': [
            {
              'type': 'paragraph',
              'content': [
                {'type': 'text', 'text': 'ok'},
              ],
            },
          ],
        },
        'selection': {'type': 'text', 'anchor': 3, 'head': 3},
        'count': 1,
      };
      final json = state.toJson(pluginProps);
      expect(jsonEncode(json), jsonEncode(expected));
      final copy = EditorState.fromJson(EditorStateConfig(plugins: [messageCountPlugin], schema: schema), json, pluginProps);
      expect(copy.doc, equalsNode(state.doc));
      expect(copy.selection.from, 3);
      expect(messageCountPlugin.getState(copy), 1);

      final limitedJson = state.toJson();
      expect(limitedJson['doc'], isNotNull);
      expect(limitedJson.containsKey(messageCountPlugin.key), isFalse);
      final deserialized = EditorState.fromJson(EditorStateConfig(plugins: [messageCountPlugin], schema: schema), limitedJson);
      expect(messageCountPlugin.getState(deserialized), 0);
    });

    test('supports specifying and persisting storedMarks', () {
      final state = EditorState.create(EditorStateConfig(doc: doc(p('ok')), storedMarks: [schema.mark('em')]));
      expect(state.storedMarks!.length, 1);
      final copy = EditorState.fromJson(EditorStateConfig(schema: schema), state.toJson());
      expect(copy.storedMarks!.length, 1);
    });

    test('supports reconfiguration', () {
      final state = EditorState.create(EditorStateConfig(plugins: [messageCountPlugin], schema: schema));
      expect(messageCountPlugin.getState(state), 0);
      final without = state.reconfigure();
      expect(messageCountPlugin.getState(without), isNull);
      expect(without.plugins.length, 0);
      expect(without.doc, equalsNode(doc(p())));
      final reAdd = without.reconfigure(plugins: [messageCountPlugin]);
      expect(messageCountPlugin.getState(reAdd), 0);
      expect(reAdd.plugins.length, 1);
    });

    test('allows plugins to filter transactions', () {
      final state = EditorState.create(EditorStateConfig(plugins: [transactionPlugin], schema: schema));
      var applied = state.applyTransaction(state.transaction.insertText('X'));
      expect(applied.state.doc, equalsNode(doc(p('X'))));
      expect(applied.transactions.length, 1);
      applied = state.applyTransaction(state.transaction.insertText('Y').setMeta('filtered', true));
      expect(identical(applied.state, state), isTrue);
      expect(applied.transactions.length, 0);
    });

    test('allows plugins to append transactions', () {
      final state = EditorState.create(EditorStateConfig(plugins: [transactionPlugin], schema: schema));
      final applied = state.applyTransaction(state.transaction.insertText('X').setMeta('append', true));
      expect(applied.state.doc, equalsNode(doc(p('XA'))));
      expect(applied.transactions.length, 2);
    });

    test('stores a reference to a root transaction for appended transactions', () {
      final state = EditorState.create(EditorStateConfig(schema: schema, plugins: [
        Plugin(PluginSpec(appendTransaction: (transactions, oldState, newState) => newState.transaction.insertText('Y'))),
      ]));
      final applied = state.applyTransaction(state.transaction.insertText('X'));
      expect(applied.transactions.length, 2);
      expect(identical(applied.transactions[1].getMeta('appendedTransaction'), applied.transactions[0]), isTrue);
    });

    test('never passes a plugin its own appended transaction', () {
      final seenCounts = <int>[];
      var appended = 0;
      final first = Plugin(PluginSpec(appendTransaction: (transactions, oldState, newState) {
        seenCounts.add(transactions.length);
        if (appended < 2) {
          appended++;
          return newState.transaction.insertText('!');
        }
        return null;
      }));
      final second = Plugin(PluginSpec(appendTransaction: (transactions, oldState, newState) {
        seenCounts.add(transactions.length);
        return null;
      }));
      final state = EditorState.create(EditorStateConfig(schema: schema, plugins: [first, second]));
      final applied = state.applyTransaction(state.transaction.insertText('X'));
      expect(applied.state.doc, equalsNode(doc(p('X!'))));
      expect(applied.transactions.length, 2);
      expect(seenCounts, [1, 2]);
    });

    test('rejects mismatched transactions', () {
      final state = EditorState.create(EditorStateConfig(doc: doc(p('a'))));
      final other = EditorState.create(EditorStateConfig(doc: doc(p('b'))));
      expect(() => state.apply(other.transaction.insertText('x')), throwsRangeError);
    });

    test('rejects duplicate keyed plugins', () {
      expect(
        () => EditorState.create(EditorStateConfig(schema: schema, plugins: [messageCountPlugin, Plugin(PluginSpec(key: messageCountKey))])),
        throwsRangeError,
      );
    });

    test('counts scroll requests', () {
      final state = EditorState.create(EditorStateConfig(schema: schema));
      final scrolled = state.apply(state.transaction.scrollIntoView());
      expect(state.scrollToSelection, 0);
      expect(scrolled.scrollToSelection, 1);
    });
  });

  group('Plugin', () {
    test('can be found by key', () {
      final state = EditorState.create(EditorStateConfig(plugins: [messageCountPlugin], schema: schema));
      expect(identical(messageCountKey.get(state), messageCountPlugin), isTrue);
      expect(messageCountKey.getState(state), 0);
    });

    test('generates new keys', () {
      final first = Plugin(const PluginSpec());
      final second = Plugin(const PluginSpec());
      expect(first.key != second.key, isTrue);
      final keyOne = PluginKey('foo');
      final keyTwo = PluginKey('foo');
      expect(keyOne.key != keyTwo.key, isTrue);
      expect(keyOne.key.startsWith(r'foo$'), isTrue);
    });
  });

  group('Transaction', () {
    test('uses the injectable clock', () {
      final previous = Transaction.clock;
      Transaction.clock = () => 1234;
      try {
        final state = EditorState.create(EditorStateConfig(schema: schema));
        expect(state.transaction.time, 1234);
        expect(state.transaction.setTime(99).time, 99);
      } finally {
        Transaction.clock = previous;
      }
    });

    test('stores meta under strings, plugins and plugin keys', () {
      final state = EditorState.create(EditorStateConfig(schema: schema, plugins: [messageCountPlugin]));
      final transaction = state.transaction;
      expect(transaction.isGeneric, isTrue);
      transaction.setMeta('addToHistory', false).setMeta(messageCountKey, 'key').setMeta(messageCountPlugin, 'plugin');
      expect(transaction.getMeta('addToHistory'), false);
      expect(transaction.getMeta(messageCountKey), 'plugin');
      expect(transaction.getMeta(messageCountPlugin.key), 'plugin');
      expect(transaction.isGeneric, isFalse);
    });

    test('tracks selection and stored mark updates', () {
      final state = TestState(document: doc(p('f<a>oo')));
      final transaction = state.transaction;
      expect(transaction.selectionSet, isFalse);
      transaction.addStoredMark(schema.mark('em'));
      expect(transaction.storedMarksSet, isTrue);
      expect(transaction.storedMarks!.single.type.name, 'em');
      transaction.setSelection(TextSelection.create(transaction.doc, 3));
      expect(transaction.selectionSet, isTrue);
      expect(transaction.storedMarks, isNull);
      expect(transaction.storedMarksSet, isFalse);
    });

    test('stored marks apply to typed text and are cleared by steps', () {
      final state = TestState(document: doc(p('f<a>oo')));
      state.apply(state.transaction.addStoredMark(schema.mark('strong')));
      expect(state.state.storedMarks!.length, 1);
      state.type('x');
      expect(state.doc, equalsNode(doc(p('f', strong('x'), 'oo'))));
      expect(state.state.storedMarks, isNull);
      state.apply(state.transaction.removeStoredMark(schema.marks['strong']!));
      state.type('y');
      expect(state.doc, equalsNode(doc(p('f', strong('x'), 'yoo'))));
    });

    test('stored marks are dropped for non-cursor selections', () {
      final state = TestState(document: doc(p('f<a>oo')));
      final transaction = state.transaction.addStoredMark(schema.mark('em'));
      transaction.currentSelection = TextSelection.create(transaction.doc, 1, 3);
      transaction.currentSelectionFor = transaction.steps.length;
      state.apply(transaction);
      expect(state.state.storedMarks, isNull);
    });

    test('ensureMarks does nothing when marks already match', () {
      final state = TestState(document: doc(p(em('f<a>oo'))));
      final transaction = state.transaction.ensureMarks([schema.mark('em')]);
      expect(transaction.storedMarksSet, isFalse);
      transaction.ensureMarks(Mark.none);
      expect(transaction.storedMarksSet, isTrue);
    });

    test('insertText with a range inherits marks and moves selection', () {
      final state = TestState(document: doc(p(em('ab<a>c'))));
      state.apply(state.transaction.insertText('XY', 2, 3));
      expect(state.doc, equalsNode(doc(p(em('aXYc')))));
      state.apply(state.transaction.insertText('', 2, 4));
      expect(state.doc, equalsNode(doc(p(em('ac')))));
    });

    test('replaceSelectionWith can skip mark inheritance', () {
      final state = TestState(document: doc(p(em('a<a>b'))));
      state.apply(state.transaction.replaceSelectionWith(schema.text('x'), false));
      expect(state.doc, equalsNode(doc(p(em('a'), 'x', em('b')))));
    });

    test('setSelection rejects selections from other documents', () {
      final state = TestState(document: doc(p('a')));
      final other = doc(p('b'));
      expect(() => state.transaction.setSelection(TextSelection.create(other, 1)), throwsRangeError);
    });

    test('changedRange reports the touched region', () {
      final state = TestState(document: doc(p('abc')));
      final transaction = state.transaction.insertText('x', 2).delete(1, 2);
      expect(transaction.changedRange(), (from: 1, to: 2));
      expect(state.transaction.changedRange(), isNull);
    });
  });
}
