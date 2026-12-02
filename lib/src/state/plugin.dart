import '../model/model.dart';
import 'state.dart';

class StateField<T> {
  final T Function(EditorStateConfig config, EditorState instance) initCallback;
  final T Function(Transaction transaction, T value, EditorState oldState, EditorState newState) applyCallback;
  final Object? Function(T value)? toJsonCallback;
  final T Function(EditorStateConfig config, Object? value, EditorState state)? fromJsonCallback;

  StateField({
    required T Function(EditorStateConfig config, EditorState instance) init,
    required T Function(Transaction transaction, T value, EditorState oldState, EditorState newState) apply,
    Object? Function(T value)? toJson,
    T Function(EditorStateConfig config, Object? value, EditorState state)? fromJson,
  })  : initCallback = init,
        applyCallback = apply,
        toJsonCallback = toJson,
        fromJsonCallback = fromJson;

  T init(EditorStateConfig config, EditorState instance) => initCallback(config, instance);

  T apply(Transaction transaction, T value, EditorState oldState, EditorState newState) {
    return applyCallback(transaction, value, oldState, newState);
  }

  bool get serializable => toJsonCallback != null;

  bool get deserializable => fromJsonCallback != null;

  Object? toJson(T value) => toJsonCallback!(value);

  T fromJson(EditorStateConfig config, Object? value, EditorState state) => fromJsonCallback!(config, value, state);
}

class PluginView {
  final void Function(EditorViewInterface view, EditorState previousState)? update;
  final void Function()? destroy;

  const PluginView({this.update, this.destroy});
}

class PluginProps {
  final bool Function(EditorViewInterface view, EditorKeyEvent event)? handleKeyDown;
  final bool Function(EditorViewInterface view, EditorKeyEvent event)? handleKeyPress;
  final bool Function(EditorViewInterface view, int from, int to, String text)? handleTextInput;
  final bool Function(EditorViewInterface view, int position, Node node, int nodePosition, bool direct)? handleClickOn;
  final bool Function(EditorViewInterface view, int position)? handleClick;
  final bool Function(EditorViewInterface view, int position, Node node, int nodePosition, bool direct)? handleDoubleClickOn;
  final bool Function(EditorViewInterface view, int position)? handleDoubleClick;
  final bool Function(EditorViewInterface view, int position, Node node, int nodePosition, bool direct)? handleTripleClickOn;
  final bool Function(EditorViewInterface view, int position)? handleTripleClick;
  final bool Function(EditorViewInterface view, Slice slice)? handlePaste;
  final bool Function(EditorViewInterface view, Slice slice, bool moved)? handleDrop;
  final bool Function(EditorViewInterface view)? handleScrollToSelection;
  final Selection? Function(EditorViewInterface view, ResolvedPos resolvedAnchor, ResolvedPos resolvedHead)? createSelectionBetween;
  final Slice Function(Slice slice, EditorViewInterface view)? transformPasted;
  final Slice Function(Slice slice, EditorViewInterface view)? transformCopied;
  final String Function(String text, bool plain, EditorViewInterface view)? transformPastedText;
  final Object? Function(EditorState state)? decorations;
  final bool Function(EditorState state)? editable;
  final Map<String, String> Function(EditorState state)? attributes;
  final Map<String, Object?> extra;

  const PluginProps({
    this.handleKeyDown,
    this.handleKeyPress,
    this.handleTextInput,
    this.handleClickOn,
    this.handleClick,
    this.handleDoubleClickOn,
    this.handleDoubleClick,
    this.handleTripleClickOn,
    this.handleTripleClick,
    this.handlePaste,
    this.handleDrop,
    this.handleScrollToSelection,
    this.createSelectionBetween,
    this.transformPasted,
    this.transformCopied,
    this.transformPastedText,
    this.decorations,
    this.editable,
    this.attributes,
    this.extra = const {},
  });
}

class PluginSpec<T> {
  final PluginProps props;
  final StateField<T>? state;
  final PluginKey<T>? key;
  final PluginView Function(EditorViewInterface view)? view;
  final bool Function(Transaction transaction, EditorState state)? filterTransaction;
  final Transaction? Function(List<Transaction> transactions, EditorState oldState, EditorState newState)? appendTransaction;
  final bool historyPreserveItems;
  final Map<String, Object?> extra;

  const PluginSpec({
    this.props = const PluginProps(),
    this.state,
    this.key,
    this.view,
    this.filterTransaction,
    this.appendTransaction,
    this.historyPreserveItems = false,
    this.extra = const {},
  });
}

class PluginKeys {
  static final Map<String, int> keys = {};

  static String create(String name) {
    if (keys.containsKey(name)) {
      keys[name] = keys[name]! + 1;
      return '$name\$${keys[name]}';
    }
    keys[name] = 0;
    return '$name\$';
  }
}

class Plugin<T> {
  final PluginSpec<T> spec;
  final String key;

  Plugin(this.spec) : key = spec.key != null ? spec.key!.key : PluginKeys.create('plugin');

  PluginProps get props => spec.props;

  T? getState(EditorState state) => state.fieldValue(key) as T?;
}

class PluginKey<T> {
  final String key;

  PluginKey([String name = 'key']) : key = PluginKeys.create(name);

  Plugin? get(EditorState state) => state.config.pluginsByKey[key];

  T? getState(EditorState state) => state.fieldValue(key) as T?;
}
