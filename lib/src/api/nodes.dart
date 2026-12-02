import '../blocks/definition.dart';
import '../core/editor.dart';
import '../core/origin.dart';
import '../extensions/behavior.dart';
import '../model/model.dart';
import '../state/state.dart';

class FoundNode {
  final Node node;
  final int position;

  const FoundNode(this.node, this.position);
}

class EditOptions {
  final bool history;
  final Map<String, Object?> meta;
  final String attribute;

  const EditOptions({this.history = true, this.meta = const {}, this.attribute = 'id'});
}

class NodeApi {
  final EditorCore editor;

  const NodeApi(this.editor);

  Transaction prepare(Transaction transaction, EditOptions options) {
    transaction.setMeta(EditorMeta.allowLocked, true);
    if (!options.history) transaction.setMeta(EditorMeta.addToHistory, false);
    options.meta.forEach(transaction.setMeta);
    return transaction;
  }

  List<FoundNode> findNodes([String? type, bool Function(Node node)? predicate]) {
    final found = <FoundNode>[];
    editor.state.doc.descendants((node, position, parent, index) {
      if ((type == null || node.type.name == type) && (predicate == null || predicate(node))) found.add(FoundNode(node, position));
      return true;
    });
    return found;
  }

  static FoundNode? findIn(Node document, String id, String attribute) {
    if (id.isEmpty) return null;
    FoundNode? found;
    document.descendants((node, position, parent, index) {
      if (found != null) return false;
      if (node.attrs[attribute] == id) {
        found = FoundNode(node, position);
        return false;
      }
      return true;
    });
    return found;
  }

  FoundNode? findNodeById(String id, [String attribute = 'id']) => findIn(editor.state.doc, id, attribute);

  List<Node> contentToNodes(Object content) {
    final list = content is List ? content : [content];
    return [for (final item in list) item is Node ? item : editor.schema.nodeFromJson(item)];
  }

  bool updateNodeAttrsById(String id, Attrs attributes, [EditOptions options = const EditOptions()]) {
    final found = findNodeById(id, options.attribute);
    if (found == null) return false;
    final transaction = editor.state.transaction.setNodeMarkup(found.position, null, {...found.node.attrs, ...attributes});
    editor.dispatch(prepare(transaction, options));
    return true;
  }

  int updateNodesAttrs(List<({String id, Attrs attributes})> updates, [EditOptions options = const EditOptions()]) {
    final transaction = editor.state.transaction;
    var count = 0;
    for (final update in updates) {
      final found = findIn(transaction.doc, update.id, options.attribute);
      if (found == null) continue;
      transaction.setNodeMarkup(found.position, null, {...found.node.attrs, ...update.attributes});
      count++;
    }
    if (count > 0) editor.dispatch(prepare(transaction, options));
    return count;
  }

  bool deleteNodeById(String id, [EditOptions options = const EditOptions()]) {
    final found = findNodeById(id, options.attribute);
    if (found == null) return false;
    editor.dispatch(prepare(editor.state.transaction.delete(found.position, found.position + found.node.nodeSize), options));
    return true;
  }

  bool replaceNodeById(String id, Object content, [EditOptions options = const EditOptions()]) {
    final found = findNodeById(id, options.attribute);
    if (found == null) return false;
    final transaction = editor.state.transaction.replaceWith(found.position, found.position + found.node.nodeSize, contentToNodes(content));
    editor.dispatch(prepare(transaction, options));
    return true;
  }

  bool commitNodeById(String id, Object content, [EditOptions options = const EditOptions()]) {
    final found = findNodeById(id, options.attribute);
    if (found == null) return false;
    final removal = editor.state.transaction.delete(found.position, found.position + found.node.nodeSize);
    editor.dispatch(prepare(removal, EditOptions(history: false, meta: options.meta, attribute: options.attribute)));
    final size = editor.state.doc.content.size;
    final position = found.position < size ? found.position : size;
    final insertion = editor.state.transaction.insert(position, contentToNodes(content));
    editor.dispatch(prepare(insertion, EditOptions(meta: options.meta, attribute: options.attribute)));
    return true;
  }

  bool insertBefore(String id, Object content, [EditOptions options = const EditOptions()]) {
    final found = findNodeById(id, options.attribute);
    if (found == null) return false;
    editor.dispatch(prepare(editor.state.transaction.insert(found.position, contentToNodes(content)), options));
    return true;
  }

  bool insertAfter(String id, Object content, [EditOptions options = const EditOptions()]) {
    final found = findNodeById(id, options.attribute);
    if (found == null) return false;
    editor.dispatch(prepare(editor.state.transaction.insert(found.position + found.node.nodeSize, contentToNodes(content)), options));
    return true;
  }

  void insertAtEnd(Object content, {EditOptions options = const EditOptions(), bool beforePinned = true}) {
    final document = editor.state.doc;
    var position = document.content.size;
    if (beforePinned) {
      final last = document.lastChild;
      if (last != null && BehaviorStorage.of(editor)?.definition(last.type.name)?.placement == BlockPlacement.pinnedEnd) position -= last.nodeSize;
    }
    editor.dispatch(prepare(editor.state.transaction.insert(position, contentToNodes(content)), options));
  }

  bool focusNode(String id, {bool select = false, bool scroll = true, String attribute = 'id'}) {
    final found = findNodeById(id, attribute);
    if (found == null) return false;
    final transaction = editor.state.transaction;
    if ((select || !found.node.inlineContent) && NodeSelection.isSelectable(found.node)) {
      transaction.setSelection(NodeSelection.create(transaction.doc, found.position));
    } else {
      transaction.setSelection(Selection.near(transaction.doc.resolve(found.position + 1)));
    }
    if (scroll) transaction.scrollIntoView();
    editor.dispatch(transaction);
    editor.focus();
    return true;
  }
}
