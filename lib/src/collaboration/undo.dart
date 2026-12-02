import '../state/state.dart';
import 'position.dart';
import 'sync.dart';
import 'yjs/yjs.dart' hide Transaction;

class UndoState {
  final UndoManager manager;
  final RelativeSelection? previousSelection;
  final bool hasUndoOperations;
  final bool hasRedoOperations;

  const UndoState(this.manager, this.previousSelection, this.hasUndoOperations, this.hasRedoOperations);
}

class UndoPlugin {
  static final PluginKey<UndoState> key = PluginKey<UndoState>('y-undo');
  static const Set<String> defaultProtectedNodes = {'paragraph'};

  static bool deleteFilter(Item item, Set<String> protectedNodes) {
    final content = item.content;
    if (content is! ContentType) return true;
    final type = content.type;
    return !(type is YText || (type is YXmlElement && protectedNodes.contains(type.nodeName))) || type.typeLength == 0;
  }

  static Plugin<UndoState> create({
    Set<String> protectedNodes = defaultProtectedNodes,
    Set<Object?> trackedOrigins = const {},
    int captureTimeout = 500,
    int Function()? clock,
  }) {
    return Plugin<UndoState>(
      PluginSpec<UndoState>(
        key: key,
        state: StateField<UndoState>(
          init: (config, instance) {
            final manager = UndoManager(
              SyncPlugin.key.getState(instance)!.fragment,
              trackedOrigins: {SyncPlugin.key, ...trackedOrigins},
              deleteFilter: (item) => deleteFilter(item, protectedNodes),
              captureTransaction: (transaction) => transaction.meta['addToHistory'] != false,
              captureTimeout: captureTimeout,
              clock: clock,
            );
            return UndoState(manager, null, manager.canUndo(), manager.canRedo());
          },
          apply: (transaction, value, oldState, newState) {
            final binding = SyncPlugin.key.getState(newState)?.binding;
            final canMapSelection = binding != null && binding.invalidContentError == null;
            return UndoState(
              value.manager,
              canMapSelection ? binding.relativeSelection(oldState) : value.previousSelection,
              value.manager.canUndo(),
              value.manager.canRedo(),
            );
          },
        ),
        view: (view) {
          final binding = SyncPlugin.key.getState(view.state)!.binding;
          final manager = key.getState(view.state)!.manager;
          if (!manager.trackedOrigins.contains(manager)) {
            manager.trackedOrigins.add(manager);
            manager.document.onAfterTransaction.add(manager.afterTransactionHandler);
            manager.document.onDestroy.add(manager.destroyHandler);
          }
          void stackItemAdded(StackItemEvent event) {
            event.stackItem.meta[binding] = manager.undoing || manager.redoing
                ? binding.beforeTransactionSelection
                : key.getState(view.state)?.previousSelection;
          }

          manager.onStackItemAdded.add(stackItemAdded);
          return PluginView(
            destroy: () {
              manager.onStackItemAdded.remove(stackItemAdded);
              manager.destroy();
            },
          );
        },
      ),
    );
  }

  static bool restoreHistory(EditorState state, bool redo) {
    final binding = SyncPlugin.key.getState(state)?.binding;
    final manager = key.getState(state)?.manager;
    if (binding == null || manager == null || binding.invalidContentError != null) return false;
    if (redo) {
      manager.redo();
    } else {
      manager.undo();
    }
    return true;
  }

  static Command buildCommand(bool redo) => (state, dispatch, view) {
    final manager = key.getState(state)?.manager;
    if (manager == null || (redo ? manager.redoStack : manager.undoStack).isEmpty) return false;
    if (dispatch == null) return true;
    return restoreHistory(state, redo);
  };

  static final Command undo = buildCommand(false);

  static final Command redo = buildCommand(true);

  static bool canUndo(EditorState state) => key.getState(state)?.manager.canUndo() ?? false;

  static bool canRedo(EditorState state) => key.getState(state)?.manager.canRedo() ?? false;

  static void stopCapturing(EditorState state) => key.getState(state)?.manager.stopCapturing();
}
