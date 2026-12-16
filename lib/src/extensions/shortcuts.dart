import '../commands/commands.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../input/rules.dart';
import '../model/model.dart';
import '../state/state.dart';
import 'rules.dart';

class TaskShortcut {
  static final RegExp pattern = RegExp(r'^\[([ xX]?)\]\s$');

  static Node? listCopy(Node list, int from, int to) {
    if (from >= to) return null;
    return list.type.create(list.attrs, [for (var index = from; index < to; index++) list.child(index)]);
  }

  static Transaction? handle(EditorState state, RegExpMatch match, int start, int end, String text) {
    final resolved = state.doc.resolve(start);
    final itemDepth = resolved.depth - 1;
    if (itemDepth < 1 || resolved.node(itemDepth).type.name != 'listItem') return null;
    final taskList = state.schema.nodes['taskList'];
    final taskItem = state.schema.nodes['taskItem'];
    if (taskList == null || taskItem == null) return null;
    final transaction = state.transaction.delete(start, end);
    final current = transaction.doc.resolve(start);
    final list = current.node(itemDepth - 1);
    final index = current.index(itemDepth - 1);
    final item = list.child(index);
    final listStart = current.before(itemDepth - 1);
    final offset = start - current.start(itemDepth);
    final checked = (match.group(1) ?? '').toLowerCase() == 'x';
    final replacement = [
      listCopy(list, 0, index),
      taskList.create(null, taskItem.create({'checked': checked}, item.content)),
      listCopy(list, index + 1, list.childCount),
    ].whereType<Node>().toList();
    transaction.replaceWith(listStart, listStart + list.nodeSize, Fragment.from(replacement));
    final before = !identical(replacement.first.type, taskList) ? replacement.first.nodeSize : 0;
    final cursor = listStart + before + 2 + offset;
    final size = transaction.doc.content.size;
    transaction.setSelection(Selection.near(transaction.doc.resolve(cursor < size ? cursor : size)));
    return transaction;
  }

  static final FotionExtension extension = FotionExtension(
    name: 'taskShortcut',
    priority: 200,
    inputRules: (editor) => [InputRule(pattern, handle, inCodeMark: false)],
  );
}

class QuoteShortcut {
  static final FotionExtension extension = FotionExtension(
    name: 'quoteShortcut',
    inputRules: (editor) {
      final blockquote = editor.schema.nodes['blockquote'];
      return blockquote == null ? const [] : [EditorRules.wrapping(RegExp(r'^\s*"\s$'), blockquote)];
    },
  );
}

class AutoReplace {
  static final FotionExtension extension = FotionExtension(
    name: 'autoReplace',
    inputRules: (editor) => [
      InputRule.text(RegExp(r'->$'), '→'),
      InputRule.text(RegExp(r'<-$'), '←'),
      InputRule.text(RegExp(r'--$'), '—'),
      InputRule.text(RegExp(r'=>$'), '⇒'),
      InputRule.text(RegExp(r'!=$'), '≠'),
    ],
  );
}

class ToggleShortcut {
  static bool toggle(EditorCore editor, EditorState state, Dispatch? dispatch) {
    final from = state.selection.resolvedFrom;
    if (from.parent.type.name == 'detailsSummary') {
      final toggleDetails = editor.toggleDetails;
      if (toggleDetails == null) return false;
      if (dispatch != null) toggleDetails(from.before(-1));
      return true;
    }
    for (var depth = from.depth; depth > 0; depth--) {
      final node = from.node(depth);
      if (node.type.name == 'taskItem') {
        if (dispatch != null) dispatch(state.transaction.setNodeMarkup(from.before(depth), null, {...node.attrs, 'checked': node.attrs['checked'] != true}));
        return true;
      }
    }
    return false;
  }

  static final FotionExtension extension = FotionExtension(
    name: 'toggleShortcut',
    priority: 200,
    keyboardShortcuts: (editor) => {'Mod-Enter': (state, dispatch, view) => toggle(editor, state, dispatch)},
  );
}
