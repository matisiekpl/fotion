import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';

typedef InputRuleHandler = Transaction? Function(EditorState state, RegExpMatch match, int start, int end, String text);

enum InputRuleCodeMode { never, allowed, only }

class InputRule {
  final RegExp match;
  final InputRuleHandler handler;
  final bool undoable;
  final InputRuleCodeMode inCode;
  final bool inCodeMark;

  InputRule(
    this.match,
    this.handler, {
    this.undoable = true,
    this.inCode = InputRuleCodeMode.never,
    this.inCodeMark = true,
  });

  InputRule.text(
    RegExp match,
    String replacement, {
    bool undoable = true,
    InputRuleCodeMode inCode = InputRuleCodeMode.never,
    bool inCodeMark = true,
  }) : this(match, InputRule.stringHandler(replacement), undoable: undoable, inCode: inCode, inCodeMark: inCodeMark);

  static InputRuleHandler stringHandler(String string) {
    return (state, match, start, end, text) {
      var insert = string;
      var insertStart = start;
      final group = match.groupCount >= 1 ? match.group(1) : null;
      if (group != null && group.isNotEmpty) {
        final whole = match.group(0)!;
        final offset = whole.lastIndexOf(group);
        insert += whole.substring(offset + group.length);
        insertStart += offset;
        final cutOff = insertStart - end;
        if (cutOff > 0) {
          insert = whole.substring(offset - cutOff, offset) + insert;
          insertStart = end;
        }
      }
      return state.transaction.insertText(insert, insertStart, end);
    };
  }
}

class InputRuleUndoable {
  final Transaction transform;
  final int from;
  final int to;
  final String text;

  InputRuleUndoable(this.transform, this.from, this.to, this.text);
}

class InputRules {
  static const int maxMatch = 500;

  static Plugin<InputRuleUndoable?> plugin(List<InputRule> rules) {
    late final Plugin<InputRuleUndoable?> plugin;
    plugin = Plugin<InputRuleUndoable?>(PluginSpec<InputRuleUndoable?>(
      state: StateField<InputRuleUndoable?>(
        init: (config, instance) => null,
        apply: (transaction, previous, oldState, newState) {
          final stored = transaction.getMeta(plugin);
          if (stored is InputRuleUndoable) return stored;
          return transaction.selectionSet || transaction.docChanged ? null : previous;
        },
      ),
      props: PluginProps(
        handleTextInput: (view, from, to, text) => run(view, from, to, text, rules, plugin),
        extra: {
          'handleCompositionEnd': (EditorViewInterface view) => runOnCompositionEnd(view, rules, plugin),
        },
      ),
      extra: const {'isInputRules': true},
    ));
    return plugin;
  }

  static bool runOnCompositionEnd(EditorViewInterface view, List<InputRule> rules, Plugin plugin) {
    final selection = view.state.selection;
    if (selection is! TextSelection) return false;
    final cursor = selection.resolvedCursor;
    if (cursor == null) return false;
    return run(view, cursor.pos, cursor.pos, '', rules, plugin);
  }

  static bool run(EditorViewInterface view, int from, int to, String text, List<InputRule> rules, Plugin plugin) {
    if (view.composing) return false;
    final state = view.state;
    final resolvedFrom = state.doc.resolve(from);
    final selection = state.selection;
    final textStart = resolvedFrom.parentOffset - maxMatch < 0 ? 0 : resolvedFrom.parentOffset - maxMatch;
    final textBefore = resolvedFrom.parent.textBetween(textStart, resolvedFrom.parentOffset, null, '￼') + text;
    final storedMarks = from == selection.from && to == selection.to ? state.storedMarks : null;
    final marks = storedMarks ??
        (from == to ? resolvedFrom.marks() : (resolvedFrom.marksAcross(state.doc.resolve(to)) ?? Mark.none));
    for (final rule in rules) {
      if (!rule.inCodeMark && marks.any((mark) => mark.type.spec.code)) continue;
      if (resolvedFrom.parent.type.spec.code) {
        if (rule.inCode == InputRuleCodeMode.never) continue;
      } else if (rule.inCode == InputRuleCodeMode.only) {
        continue;
      }
      final match = rule.match.firstMatch(textBefore);
      if (match == null || match.group(0)!.length < text.length) continue;
      final startPosition = from - (match.group(0)!.length - text.length);
      if (!rule.inCodeMark) {
        var hasMark = false;
        state.doc.nodesBetween(startPosition, resolvedFrom.pos, (node, position, parent, index) {
          if (node.isInline && node.marks.any((mark) => mark.type.spec.code)) hasMark = true;
          return null;
        });
        if (hasMark) continue;
      }
      final transaction = rule.handler(state, match, startPosition, to, text);
      if (transaction == null) continue;
      if (rule.undoable) transaction.setMeta(plugin, InputRuleUndoable(transaction, from, to, text));
      view.dispatch(transaction);
      return true;
    }
    return false;
  }

  static final Command undoInputRule = undoLastInputRule;

  static bool undoLastInputRule(EditorState state, void Function(Transaction transaction)? dispatch, EditorViewInterface? view) {
    for (final plugin in state.plugins) {
      if (plugin.spec.extra['isInputRules'] != true) continue;
      final undoable = plugin.getState(state);
      if (undoable is! InputRuleUndoable) continue;
      if (dispatch != null) {
        final transaction = state.transaction;
        final toUndo = undoable.transform;
        for (var index = toUndo.steps.length - 1; index >= 0; index--) {
          transaction.step(toUndo.steps[index].invert(toUndo.docs[index]));
        }
        if (undoable.text.isNotEmpty) {
          final marks = transaction.doc.resolve(undoable.from).marks();
          transaction.replaceWith(undoable.from, undoable.to, state.schema.text(undoable.text, marks));
        } else {
          transaction.delete(undoable.from, undoable.to);
        }
        dispatch(transaction);
      }
      return true;
    }
    return false;
  }
}

class InputRuleBuilders {
  static Attrs? resolveAttrs(Object? getAttrs, RegExpMatch match) {
    if (getAttrs is Attrs? Function(RegExpMatch)) return getAttrs(match);
    if (getAttrs is Map) return getAttrs.cast<String, Object?>();
    return null;
  }

  static InputRule wrappingInputRule(
    RegExp regexp,
    NodeType nodeType, {
    Object? getAttrs,
    bool Function(RegExpMatch match, Node node)? joinPredicate,
    bool undoable = true,
    InputRuleCodeMode inCode = InputRuleCodeMode.never,
    bool inCodeMark = true,
  }) {
    return InputRule(
      regexp,
      (state, match, start, end, text) {
        final attrs = resolveAttrs(getAttrs, match);
        final transaction = state.transaction.delete(start, end);
        final resolvedStart = transaction.doc.resolve(start);
        final range = resolvedStart.blockRange();
        final wrapping = range == null ? null : Structure.findWrapping(range, nodeType, attrs);
        if (wrapping == null) return null;
        transaction.wrap(range!, wrapping);
        final before = transaction.doc.resolve(start - 1).nodeBefore;
        if (before != null &&
            identical(before.type, nodeType) &&
            Structure.canJoin(transaction.doc, start - 1) &&
            (joinPredicate == null || joinPredicate(match, before))) {
          transaction.join(start - 1);
        }
        return transaction;
      },
      undoable: undoable,
      inCode: inCode,
      inCodeMark: inCodeMark,
    );
  }

  static InputRule textblockTypeInputRule(
    RegExp regexp,
    NodeType nodeType, {
    Object? getAttrs,
    bool undoable = true,
    InputRuleCodeMode inCode = InputRuleCodeMode.never,
    bool inCodeMark = true,
  }) {
    return InputRule(
      regexp,
      (state, match, start, end, text) {
        final resolvedStart = state.doc.resolve(start);
        final attrs = resolveAttrs(getAttrs, match);
        if (!resolvedStart.node(-1).canReplaceWith(resolvedStart.index(-1), resolvedStart.indexAfter(-1), nodeType)) return null;
        return state.transaction.delete(start, end).setBlockType(start, start, nodeType, attrs);
      },
      undoable: undoable,
      inCode: inCode,
      inCodeMark: inCodeMark,
    );
  }

  static InputRule textInputRule(
    RegExp regexp,
    String replacement, {
    bool undoable = true,
    InputRuleCodeMode inCode = InputRuleCodeMode.never,
    bool inCodeMark = true,
  }) {
    return InputRule.text(regexp, replacement, undoable: undoable, inCode: inCode, inCodeMark: inCodeMark);
  }

  static final InputRule emDash = InputRule.text(RegExp(r'--$'), '—', inCodeMark: false);
  static final InputRule ellipsis = InputRule.text(RegExp(r'\.\.\.$'), '…', inCodeMark: false);
  static final InputRule openDoubleQuote =
      InputRule.text(RegExp(r'''(?:^|[\s\{\[\(\<'"‘“])(")$'''), '“', inCodeMark: false);
  static final InputRule closeDoubleQuote = InputRule.text(RegExp(r'"$'), '”', inCodeMark: false);
  static final InputRule openSingleQuote =
      InputRule.text(RegExp(r'''(?:^|[\s\{\[\(\<'"‘“])(')$'''), '‘', inCodeMark: false);
  static final InputRule closeSingleQuote = InputRule.text(RegExp(r"'$"), '’', inCodeMark: false);
  static final List<InputRule> smartQuotes = [openDoubleQuote, closeDoubleQuote, openSingleQuote, closeSingleQuote];
}
