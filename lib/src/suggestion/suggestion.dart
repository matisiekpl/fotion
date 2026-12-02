import 'dart:async';

import '../core/cancellation.dart';
import '../core/decoration.dart';
import '../core/editor.dart';
import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';

typedef SuggestionRange = ({int from, int to});

class SuggestionMatch {
  final SuggestionRange range;
  final String query;
  final String text;

  const SuggestionMatch(this.range, this.query, this.text);
}

class SuggestionState {
  final bool active;
  final SuggestionRange range;
  final String? query;
  final String? text;
  final bool composing;
  final SuggestionRange? dismissedRange;

  const SuggestionState({
    this.active = false,
    this.range = (from: 0, to: 0),
    this.query,
    this.text,
    this.composing = false,
    this.dismissedRange,
  });

  static const SuggestionState inactive = SuggestionState();

  SuggestionState copyWith({bool? composing, SuggestionRange? dismissedRange, bool clearDismissed = false}) {
    return SuggestionState(
      active: active,
      range: range,
      query: query,
      text: text,
      composing: composing ?? this.composing,
      dismissedRange: clearDismissed ? null : (dismissedRange ?? this.dismissedRange),
    );
  }
}

class SuggestionConfig {
  final String char;
  final bool allowSpaces;
  final bool allowToIncludeChar;
  final List<String>? allowedPrefixes;
  final bool startOfLine;
  final bool Function(EditorCore editor, EditorState state, SuggestionRange range)? allow;
  final SuggestionMatch? Function(ResolvedPos position)? findMatch;
  final String decorationClass;
  final String decorationEmptyClass;
  final String decorationContent;

  const SuggestionConfig({
    this.char = '@',
    this.allowSpaces = false,
    this.allowToIncludeChar = false,
    this.allowedPrefixes = const [' '],
    this.startOfLine = false,
    this.allow,
    this.findMatch,
    this.decorationClass = 'suggestion',
    this.decorationEmptyClass = 'is-empty',
    this.decorationContent = '',
  });
}

class Suggestion {
  static String escape(String value) => RegExp.escape(value);

  static SuggestionMatch? findMatch(SuggestionConfig config, ResolvedPos position) {
    final allowSpaces = config.allowSpaces && !config.allowToIncludeChar;
    final escapedChar = escape(config.char);
    final suffix = RegExp('\\s$escapedChar\$');
    final prefix = config.startOfLine ? '^' : '';
    final finalChar = config.allowToIncludeChar ? '' : escapedChar;
    final pattern = allowSpaces
        ? RegExp('$prefix$escapedChar.*?(?=\\s$finalChar|\$)', multiLine: true)
        : RegExp('$prefix(?:^)?$escapedChar[^\\s$finalChar]*', multiLine: true);
    final before = position.nodeBefore;
    final text = before != null && before.isText ? before.text! : null;
    if (text == null || text.isEmpty) return null;
    final textFrom = position.pos - text.length;
    final matches = pattern.allMatches(text).toList();
    if (matches.isEmpty) return null;
    final match = matches.last;
    final matchPrefix = text.substring(match.start - 1 < 0 ? 0 : match.start - 1, match.start);
    if (config.allowedPrefixes != null) {
      final allowed = RegExp('^[${config.allowedPrefixes!.map(escape).join()}\u0000]?\$');
      if (!allowed.hasMatch(matchPrefix)) return null;
    }
    final from = textFrom + match.start;
    var matched = match.group(0)!;
    var to = from + matched.length;
    if (allowSpaces) {
      final sliceStart = (to - 1).clamp(0, text.length);
      final sliceEnd = (to + 1).clamp(sliceStart, text.length);
      if (suffix.hasMatch(text.substring(sliceStart, sliceEnd))) {
        matched += ' ';
        to += 1;
      }
    }
    if (from < position.pos && to >= position.pos) return SuggestionMatch((from: from, to: to), matched.substring(config.char.length), matched);
    return null;
  }

  static SuggestionState apply(EditorCore editor, SuggestionConfig config, PluginKey key, Transaction transaction, SuggestionState previous, EditorState state) {
    final meta = transaction.getMeta(key);
    if (meta is Map && meta['exit'] == true) {
      return SuggestionState(dismissedRange: previous.active ? previous.range : previous.dismissedRange);
    }
    var next = previous.copyWith(composing: editor.composing);
    if (transaction.docChanged && next.dismissedRange != null) {
      next = next.copyWith(dismissedRange: (from: transaction.mapping.map(next.dismissedRange!.from), to: transaction.mapping.map(next.dismissedRange!.to)));
    }
    final selection = transaction.selection;
    if (editor.editable && (selection.empty || editor.composing)) {
      final match = config.findMatch != null ? config.findMatch!(selection.resolvedFrom) : findMatch(config, selection.resolvedFrom);
      if (match != null && (config.allow == null || config.allow!(editor, state, match.range))) {
        if (next.dismissedRange != null) {
          final keep = config.allowSpaces
              ? match.range.from == next.dismissedRange!.from
              : match.range.from == next.dismissedRange!.from && !insertedWhitespace(transaction);
          if (!keep) next = next.copyWith(clearDismissed: true);
        }
        if (next.dismissedRange == null) {
          return SuggestionState(active: true, range: match.range, query: match.query, text: match.text, composing: next.composing);
        }
      } else if (match == null) {
        next = next.copyWith(clearDismissed: true);
      }
    }
    return SuggestionState(composing: next.composing, dismissedRange: next.dismissedRange);
  }

  static bool insertedWhitespace(Transaction transaction) {
    if (!transaction.docChanged) return false;
    for (var index = 0; index < transaction.steps.length; index++) {
      final step = transaction.steps[index];
      final slice = step is ReplaceStep ? step.slice : (step is ReplaceAroundStep ? step.slice : null);
      if (slice != null && RegExp(r'\s').hasMatch(slice.content.textBetween(0, slice.content.size, '\n'))) return true;
    }
    return false;
  }

  static Plugin<SuggestionState> plugin(EditorCore editor, PluginKey<SuggestionState> key, SuggestionConfig config, {bool Function(EditorKeyEvent event, SuggestionState state)? onKeyDown}) {
    return Plugin<SuggestionState>(PluginSpec<SuggestionState>(
      key: key,
      state: StateField<SuggestionState>(
        init: (stateConfig, instance) => SuggestionState.inactive,
        apply: (transaction, previous, oldState, newState) => apply(editor, config, key, transaction, previous, newState),
      ),
      props: PluginProps(
        handleKeyDown: (view, event) {
          final current = key.getState(view.state);
          if (current == null || !current.active) return false;
          if (event.key == 'Escape' || event.key == 'Esc') {
            onKeyDown?.call(event, current);
            exit(editor, key);
            return true;
          }
          return onKeyDown?.call(event, current) ?? false;
        },
        decorations: (state) {
          final current = key.getState(state);
          if (current == null || !current.active) return DecorationSet.empty;
          final empty = current.query == null || current.query!.isEmpty;
          return DecorationSet.create(state.doc, [
            Decoration.inline(current.range.from, current.range.to, key: key.key, attributes: {
              'class': empty ? '${config.decorationClass} ${config.decorationEmptyClass}' : config.decorationClass,
              'data-decoration-content': config.decorationContent,
            }),
          ]);
        },
      ),
    ));
  }

  static void exit(EditorCore editor, PluginKey key) {
    editor.dispatch(editor.state.transaction.setMeta(key, const {'exit': true}));
  }
}

class SuggestionController<T> {
  final EditorCore editor;
  final PluginKey<SuggestionState> key;
  final FutureOr<List<T>> Function(String query, CancellationToken token) items;
  final void Function(EditorCore editor, SuggestionRange range, T item) command;
  final Duration debounce;
  CancellationToken? pending;

  SuggestionController({required this.editor, required this.key, required this.items, required this.command, this.debounce = Duration.zero});

  SuggestionState get state => key.getState(editor.state) ?? SuggestionState.inactive;

  bool get active => state.active;

  String get query => state.query ?? '';

  Future<List<T>?> fetch() async {
    pending?.cancel();
    final token = CancellationToken();
    pending = token;
    if (debounce > Duration.zero) await Future<void>.delayed(debounce);
    if (token.cancelled) return null;
    final result = await items(query, token);
    return token.cancelled ? null : result;
  }

  void select(T item) {
    final current = state;
    if (!current.active) return;
    command(editor, current.range, item);
  }

  void exit() => Suggestion.exit(editor, key);
}
