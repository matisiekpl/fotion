import '../state/state.dart';
import 'binding.dart';
import 'cursor.dart';
import 'options.dart';
import 'sync.dart';
import 'undo.dart';

class CollaborationPlugins {
  static final PluginKey<void> boundaryKey = PluginKey<void>('collaborationBoundary');

  final List<Plugin> plugins;
  final ProsemirrorBinding binding;
  final CollaborationCarets? carets;

  const CollaborationPlugins(this.plugins, this.binding, this.carets);

  static CollaborationPlugins create(
    CollaborationOptions options, {
    void Function(Object error)? onContentError,
    void Function()? onFirstRender,
    void Function()? onSynced,
    int captureTimeout = 500,
    int Function()? clock,
  }) {
    final binding = ProsemirrorBinding(options.fragment, onInvalidContent: onContentError ?? (error) {});
    final awareness = options.awareness;
    final carets = awareness == null ? null : CollaborationCarets(awareness, user: options.user);
    return CollaborationPlugins(
      [
        SyncPlugin.create(binding, onFirstRender: onFirstRender),
        UndoPlugin.create(captureTimeout: captureTimeout, clock: clock),
        Plugin<void>(
          PluginSpec<void>(
            key: boundaryKey,
            filterTransaction: (transaction, state) {
              if (transaction.getMeta('inputRule') != null) UndoPlugin.stopCapturing(state);
              return true;
            },
            view: (view) {
              final listener = onSynced ?? () {};
              options.synced.listen(listener);
              return PluginView(destroy: () => options.synced.unlisten(listener));
            },
          ),
        ),
        ?carets?.plugin(),
      ],
      binding,
      carets,
    );
  }

  Command get undo => UndoPlugin.undo;

  Command get redo => UndoPlugin.redo;

  bool canUndo(EditorState state) => UndoPlugin.canUndo(state);

  bool canRedo(EditorState state) => UndoPlugin.canRedo(state);

  void stopCapturing(EditorState state) => UndoPlugin.stopCapturing(state);

  bool get editable => binding.invalidContentError == null;

  List<RemoteCaret> remoteCarets(EditorState state) => carets?.carets(state) ?? const [];
}
