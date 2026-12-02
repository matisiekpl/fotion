import '../core/editor.dart';
import '../core/chain.dart';
import '../input/rules.dart';
import '../model/model.dart';
import '../state/state.dart';

class EditorRules {
  static Plugin<InputRuleUndoable?> plugin(List<InputRule> rules) {
    late final Plugin<InputRuleUndoable?> plugin;
    plugin = Plugin<InputRuleUndoable?>(PluginSpec<InputRuleUndoable?>(
      state: StateField<InputRuleUndoable?>(
        init: (config, instance) => null,
        apply: (transaction, previous, oldState, newState) {
          final stored = transaction.getMeta(plugin);
          if (stored is InputRuleUndoable) return stored;
          final appended = transaction.getMeta('appendedTransaction');
          if (previous != null && appended is Transaction && appended.getMeta(plugin) != null) {
            final merged = EditorState.create(EditorStateConfig(doc: previous.transform.before)).transaction;
            for (final step in [...previous.transform.steps, ...transaction.steps]) {
              merged.step(step);
            }
            return InputRuleUndoable(merged, previous.from, previous.to, previous.text);
          }
          return transaction.selectionSet || transaction.docChanged ? null : previous;
        },
      ),
      props: PluginProps(handleTextInput: (view, from, to, text) => InputRules.run(view, from, to, text, rules, plugin)),
      extra: const {'isInputRules': true},
    ));
    return plugin;
  }

  static InputRule mark(RegExp find, MarkType type, [Attrs? attributes]) {
    return InputRule(
      find,
      (state, match, start, end, text) {
        final transaction = state.transaction;
        final capture = match.group(match.groupCount);
        final fullMatch = match.group(0)!;
        if (capture == null || capture.isEmpty) return null;
        final startSpaces = fullMatch.indexOf(RegExp(r'\S'));
        final textStart = start + fullMatch.indexOf(capture);
        final textEnd = textStart + capture.length;
        var excluded = false;
        state.doc.nodesBetween(start, end, (node, position, parent, index) {
          for (final mark in node.marks) {
            if (!identical(mark.type, type) && mark.type.excluded.contains(type) && position + node.nodeSize > textStart) excluded = true;
          }
          return null;
        });
        if (excluded) return null;
        if (textEnd < end) transaction.delete(textEnd, end);
        if (textStart > start) transaction.delete(start + startSpaces, textStart);
        final markEnd = start + startSpaces + capture.length;
        transaction.addMark(start + startSpaces, markEnd, type.create(attributes));
        transaction.removeStoredMark(type);
        return transaction.steps.isEmpty ? null : transaction;
      },
      inCodeMark: false,
    );
  }

  static InputRule node(RegExp find, NodeType type, [Attrs? attributes]) {
    return InputRule(
      find,
      (state, match, start, end, text) {
        final transaction = state.transaction;
        final insertionStart = type.isInline ? start : start - 1;
        transaction.insert(insertionStart, type.create(attributes));
        transaction.delete(transaction.mapping.map(start), transaction.mapping.map(end));
        transaction.scrollIntoView();
        return transaction;
      },
      inCodeMark: false,
    );
  }

  static InputRule textblock(RegExp find, NodeType type, Attrs? Function(RegExpMatch match) attributes) {
    return InputRule(
      find,
      (state, match, start, end, text) {
        final resolvedStart = state.doc.resolve(start);
        if (!resolvedStart.node(-1).canReplaceWith(resolvedStart.index(-1), resolvedStart.indexAfter(-1), type)) return null;
        return state.transaction.delete(start, end).setBlockType(start, start, type, attributes(match));
      },
      inCodeMark: false,
    );
  }

  static InputRule wrapping(RegExp find, NodeType type, {Attrs? Function(RegExpMatch match)? attributes, bool Function(RegExpMatch match, Node node)? joinPredicate}) {
    return InputRuleBuilders.wrappingInputRule(find, type, getAttrs: attributes, joinPredicate: joinPredicate, inCodeMark: false);
  }

  static Command chained(EditorCore editor, CommandChain Function(CommandChain chain) build) {
    return (state, dispatch, view) => build(dispatch == null ? editor.can() : editor.chain()).run();
  }
}
