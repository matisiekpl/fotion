import '../state/state.dart';
import '../transform/transform.dart';
import 'branch.dart';

export 'branch.dart';

class HistoryOptions {
  final int depth;
  final int newGroupDelay;

  const HistoryOptions({this.depth = 100, this.newGroupDelay = 500});
}

class HistoryState {
  Branch done;
  Branch undone;
  final List<int>? previousRanges;
  final int previousTime;
  final Object? previousComposition;

  HistoryState(this.done, this.undone, this.previousRanges, this.previousTime, this.previousComposition);
}

class HistoryMeta {
  final bool redo;
  final HistoryState historyState;

  HistoryMeta(this.redo, this.historyState);
}

class History {
  static final PluginKey<HistoryState> key = PluginKey<HistoryState>('history');
  static final PluginKey<bool> closeHistoryKey = PluginKey<bool>('closeHistory');

  static Plugin<HistoryState> plugin([HistoryOptions options = const HistoryOptions()]) {
    final config = HistoryOptions(
      depth: options.depth > 0 ? options.depth : 100,
      newGroupDelay: options.newGroupDelay > 0 ? options.newGroupDelay : 500,
    );
    return Plugin<HistoryState>(PluginSpec<HistoryState>(
      key: key,
      state: StateField<HistoryState>(
        init: (stateConfig, instance) => HistoryState(Branch.empty, Branch.empty, null, 0, -1),
        apply: (transaction, history, oldState, newState) => History.applyTransaction(history, oldState, transaction, config),
      ),
      extra: {'config': config},
    ));
  }

  static HistoryState applyTransaction(HistoryState history, EditorState state, Transaction transaction, HistoryOptions options) {
    final historyMeta = transaction.getMeta(key);
    if (historyMeta is HistoryMeta) return historyMeta.historyState;
    var current = history;
    if (transaction.getMeta(closeHistoryKey) == true) {
      current = HistoryState(current.done, current.undone, null, 0, -1);
    }
    final appended = transaction.getMeta('appendedTransaction') as Transaction?;
    final appendedMeta = appended?.getMeta(key);
    if (transaction.steps.isEmpty) {
      return current;
    } else if (appendedMeta is HistoryMeta) {
      if (appendedMeta.redo) {
        return HistoryState(
          current.done.addTransform(transaction, null, options, mustPreserveItems(state)),
          current.undone,
          rangesFor(transaction.mapping.maps),
          current.previousTime,
          current.previousComposition,
        );
      }
      return HistoryState(
        current.done,
        current.undone.addTransform(transaction, null, options, mustPreserveItems(state)),
        null,
        current.previousTime,
        current.previousComposition,
      );
    } else if (transaction.getMeta('addToHistory') != false && !(appended != null && appended.getMeta('addToHistory') == false)) {
      final composition = transaction.getMeta('composition');
      final newGroup = current.previousTime == 0 ||
          (appended == null &&
              current.previousComposition != composition &&
              (current.previousTime < transaction.time - options.newGroupDelay || !isAdjacentTo(transaction, current.previousRanges)));
      final previousRanges = appended != null ? mapRanges(current.previousRanges, transaction.mapping) : rangesFor(transaction.mapping.maps);
      return HistoryState(
        current.done.addTransform(transaction, newGroup ? state.selection.getBookmark() : null, options, mustPreserveItems(state)),
        Branch.empty,
        previousRanges,
        transaction.time,
        composition ?? current.previousComposition,
      );
    }
    final rebased = transaction.getMeta('rebased');
    if (rebased is int && rebased != 0) {
      return HistoryState(
        current.done.rebased(transaction, rebased),
        current.undone.rebased(transaction, rebased),
        mapRanges(current.previousRanges, transaction.mapping),
        current.previousTime,
        current.previousComposition,
      );
    }
    return HistoryState(
      current.done.addMaps(transaction.mapping.maps),
      current.undone.addMaps(transaction.mapping.maps),
      mapRanges(current.previousRanges, transaction.mapping),
      current.previousTime,
      current.previousComposition,
    );
  }

  static bool isAdjacentTo(Transform transform, List<int>? previousRanges) {
    if (previousRanges == null) return false;
    if (!transform.docChanged) return true;
    var adjacent = false;
    transform.mapping.maps[0].forEach((start, end, newStart, newEnd) {
      for (var index = 0; index < previousRanges.length; index += 2) {
        if (start <= previousRanges[index + 1] && end >= previousRanges[index]) adjacent = true;
      }
    });
    return adjacent;
  }

  static List<int> rangesFor(List<StepMap> maps) {
    final result = <int>[];
    for (var index = maps.length - 1; index >= 0 && result.isEmpty; index--) {
      maps[index].forEach((oldStart, oldEnd, from, to) => result.addAll([from, to]));
    }
    return result;
  }

  static List<int>? mapRanges(List<int>? ranges, Mapping mapping) {
    if (ranges == null) return null;
    final result = <int>[];
    for (var index = 0; index < ranges.length; index += 2) {
      final from = mapping.map(ranges[index], 1);
      final to = mapping.map(ranges[index + 1], -1);
      if (from <= to) result.addAll([from, to]);
    }
    return result;
  }

  static Selection selectionFromChanges(EditorState state, Transaction transaction) {
    for (var index = 0; index < transaction.steps.length; index++) {
      final map = transaction.mapping.maps[index];
      var position = -1;
      map.forEach((start, end, newStart, newEnd) => position = end);
      if (position < 0) {
        final step = transaction.steps[index];
        if (step is AddMarkStep) position = step.to;
        if (step is RemoveMarkStep) position = step.to;
      }
      if (position > -1) return Selection.near(state.doc.resolve(position));
    }
    return state.selection;
  }

  static Transaction? historyTransaction(HistoryState history, EditorState state, bool redo) {
    final preserveItems = mustPreserveItems(state);
    final options = key.get(state)!.spec.extra['config'] as HistoryOptions;
    final popped = (redo ? history.undone : history.done).popEvent(state, preserveItems);
    if (popped == null) return null;
    final selection = popped.selection.resolve(popped.transform.doc);
    final added = (redo ? history.done : history.undone).addTransform(
      popped.transform,
      selectionFromChanges(state, popped.transform).getBookmark(),
      options,
      preserveItems,
    );
    final newHistory = HistoryState(redo ? added : popped.remaining, redo ? popped.remaining : added, null, 0, -1);
    return popped.transform.setSelection(selection).setMeta(key, HistoryMeta(redo, newHistory));
  }

  static bool cachedPreserveItems = false;
  static List<Plugin>? cachedPreserveItemsPlugins;

  static bool mustPreserveItems(EditorState state) {
    final plugins = state.plugins;
    if (!identical(cachedPreserveItemsPlugins, plugins)) {
      cachedPreserveItems = false;
      cachedPreserveItemsPlugins = plugins;
      for (final plugin in plugins) {
        if (plugin.spec.historyPreserveItems) {
          cachedPreserveItems = true;
          break;
        }
      }
    }
    return cachedPreserveItems;
  }

  static Transaction closeHistory(Transaction transaction) => transaction.setMeta(closeHistoryKey, true);

  static Command buildCommand(bool redo, bool scroll) {
    return (state, dispatch, view) {
      final history = key.getState(state);
      if (history == null || (redo ? history.undone : history.done).eventCount == 0) return false;
      if (dispatch != null) {
        final transaction = historyTransaction(history, state, redo);
        if (transaction != null) dispatch(scroll ? transaction.scrollIntoView() : transaction);
      }
      return true;
    };
  }

  static final Command undo = buildCommand(false, true);

  static final Command redo = buildCommand(true, true);

  static final Command undoNoScroll = buildCommand(false, false);

  static final Command redoNoScroll = buildCommand(true, false);

  static int undoDepth(EditorState state) => key.getState(state)?.done.eventCount ?? 0;

  static int redoDepth(EditorState state) => key.getState(state)?.undone.eventCount ?? 0;

  static bool isHistoryTransaction(Transaction transaction) => transaction.getMeta(key) != null;
}
