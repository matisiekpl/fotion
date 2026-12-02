import '../collaboration/options.dart';
import '../collaboration/plugins.dart';
import '../core/editor.dart';
import '../state/state.dart';

class YjsHistoryAdapter implements HistoryAdapter {
  final CollaborationPlugins collaboration;

  YjsHistoryAdapter(this.collaboration);

  static YjsHistoryAdapter create(CollaborationOptions options, EditorCore? Function() editor) {
    final collaboration = CollaborationPlugins.create(
      options,
      onContentError: (error) => editor()?.reportContentError(error, collaboration: true),
      onSynced: () => editor()?.markSynced(),
      clock: () => Transaction.clock(),
    );
    collaboration.carets?.focused = false;
    return YjsHistoryAdapter(collaboration);
  }

  void attach(EditorCore editor) {
    final carets = collaboration.carets;
    if (carets != null) editor.onFocusChange.listen(carets.setFocused);
    final error = collaboration.binding.invalidContentError;
    if (error != null) editor.reportContentError(error, collaboration: true);
  }

  @override
  List<Plugin> get plugins => collaboration.plugins;

  @override
  Command get undo => collaboration.undo;

  @override
  Command get redo => collaboration.redo;

  @override
  void closeGroup(EditorCore editor, Transaction transaction) => collaboration.stopCapturing(editor.state);

  @override
  bool canUndo(EditorState state) => collaboration.canUndo(state);

  @override
  bool canRedo(EditorState state) => collaboration.canRedo(state);
}
