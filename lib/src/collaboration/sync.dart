import '../state/state.dart';
import 'binding.dart';
import 'undo.dart';
import 'yjs/yjs.dart' hide Transaction;

class SyncMeta {
  final bool isChangeOrigin;
  final bool isUndoRedoOperation;

  const SyncMeta({this.isChangeOrigin = false, this.isUndoRedoOperation = false});
}

class SyncState {
  final ProsemirrorBinding binding;
  final bool isChangeOrigin;
  final bool isUndoRedoOperation;
  final bool addToHistory;

  const SyncState(this.binding, {this.isChangeOrigin = false, this.isUndoRedoOperation = false, this.addToHistory = true});

  YXmlFragment get fragment => binding.fragment;

  Doc get document => binding.document;
}

class SyncPlugin {
  static final PluginKey<SyncState> key = PluginKey<SyncState>('y-sync');

  static bool isChangeOrigin(Transaction transaction) => transaction.getMeta(key) != null;

  static Plugin<SyncState> create(ProsemirrorBinding binding, {void Function()? onFirstRender}) {
    return Plugin<SyncState>(
      PluginSpec<SyncState>(
        key: key,
        filterTransaction: (transaction, state) =>
            binding.invalidContentError == null || !transaction.docChanged || transaction.getMeta(key) != null,
        props: PluginProps(editable: (state) => binding.invalidContentError == null),
        state: StateField<SyncState>(
          init: (config, instance) => SyncState(binding),
          apply: (transaction, value, oldState, newState) {
            final change = transaction.getMeta(key);
            return SyncState(
              binding,
              isChangeOrigin: change is SyncMeta && change.isChangeOrigin,
              isUndoRedoOperation: change is SyncMeta && change.isChangeOrigin && change.isUndoRedoOperation,
              addToHistory: transaction.docChanged ? transaction.getMeta('addToHistory') != false : value.addToHistory,
            );
          },
        ),
        view: (view) {
          binding.initView(view);
          binding.forceRerender();
          onFirstRender?.call();
          return PluginView(update: (view, previousState) => updateView(binding, view), destroy: binding.destroy);
        },
      ),
    );
  }

  static void updateView(ProsemirrorBinding binding, EditorViewInterface view) {
    final state = key.getState(view.state)!;
    final emptyDocument = view.state.doc.type.createAndFill();
    if (emptyDocument == null) throw StateError('The schema cannot create an empty document');
    if (!binding.initialContentChanged && view.state.doc.content.findDiffStart(emptyDocument.content) == null) return;
    binding.initialContentChanged = true;
    if (!state.addToHistory && !state.isChangeOrigin) UndoPlugin.key.getState(view.state)?.manager.stopCapturing();
    binding.exclusive(() {
      binding.document.transact((transaction) {
        transaction.meta['addToHistory'] = state.addToHistory;
        binding.prosemirrorChanged(view.state.doc);
      }, key);
    });
  }
}
