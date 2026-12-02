import '../core/extension.dart';
import '../core/origin.dart';
import '../state/state.dart';
import '../transform/transform.dart';

class HistoryBoundary {
  static const String name = 'historyBoundary';

  static Object? editedBlock(EditorState state) {
    final head = state.selection.resolvedHead;
    for (var depth = head.depth; depth > 0; depth--) {
      final id = head.node(depth).attrs['id'];
      if (id != null && id != '') return id;
    }
    return head.before(head.depth > 1 ? head.depth : 1);
  }

  static bool isInlineEdit(Transaction transaction) {
    for (var index = 0; index < transaction.steps.length; index++) {
      final step = transaction.steps[index];
      if (step is AddMarkStep || step is RemoveMarkStep) continue;
      if (step is! ReplaceStep) return false;
      final document = transaction.docs[index];
      final from = document.resolve(step.from);
      final to = document.resolve(step.to);
      var inline = step.slice.openStart == 0 && step.slice.openEnd == 0;
      step.slice.content.forEach((node, offset, childIndex) => inline = inline && node.isInline);
      if (!(inline && from.parent.isTextblock && from.sameParent(to))) return false;
    }
    return true;
  }

  static bool tracked(Transaction transaction) {
    return transaction.docChanged && transaction.getMeta(EditorMeta.addToHistory) != false && !ChangeOrigin.isRemote(transaction);
  }

  static final FotionExtension extension = FotionExtension(
    name: name,
    storage: (editor) => <String, Object?>{'block': null},
    beforeDispatch: (editor, transaction) {
      final storage = editor.storageOf<Map<String, Object?>>(name)!;
      if (tracked(transaction) && (!isInlineEdit(transaction) || editedBlock(editor.state) != storage['block'])) {
        editor.history.closeGroup(editor, transaction);
      }
    },
    afterDispatch: (editor, transaction) {
      if (tracked(transaction)) editor.storageOf<Map<String, Object?>>(name)!['block'] = editedBlock(editor.state);
    },
  );
}
