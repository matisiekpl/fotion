import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';
import 'convert.dart';
import 'position.dart';
import 'reconcile.dart';
import 'sync.dart';
import 'yjs/transaction.dart' as yjs show Transaction;
import 'yjs/yjs.dart' hide Transaction;

class ProsemirrorBinding extends BindingMeta {
  final YXmlFragment fragment;
  final Doc document;
  final void Function(Object error)? onInvalidContent;
  EditorViewInterface? view;
  RelativeSelection? beforeTransactionSelection;
  Object? invalidContentError;
  Object? projectionError;
  bool hasSharedContent = false;
  bool initialContentChanged = false;
  bool locked = false;
  List<YXmlText> pendingTextMerges = [];

  ProsemirrorBinding(this.fragment, {this.onInvalidContent})
    : document = fragment.document ?? (throw StateError('The Yjs fragment must belong to a document')) {
    if (onInvalidContent != null) {
      reportInvalidContent = (error) => projectionError ??= error;
      deferTextMerge = (text) => pendingTextMerges.add(text);
    }
  }

  void exclusive(void Function() body) {
    if (locked) return;
    locked = true;
    try {
      body();
    } finally {
      locked = false;
    }
  }

  Transaction get transaction => view!.state.transaction..setMeta('addToHistory', false);

  void beforeAllTransactions(Doc document) {
    final view = this.view;
    if (invalidContentError == null && beforeTransactionSelection == null && view != null) {
      beforeTransactionSelection = relativeSelection(view.state);
    }
  }

  void afterAllTransactions(List<yjs.Transaction> transactions) {
    beforeTransactionSelection = null;
  }

  Fragment createDocumentContent() {
    projectionError = null;
    pendingTextMerges = [];
    final schema = view!.state.schema;
    final content = Fragment.fromArray([
      for (final type in fragment.toArray())
        ?createNode(type is YXmlElement ? type : throw UnsupportedError('Method unimplemented'), schema),
    ]);
    hasSharedContent = hasSharedContent || fragment.length > 0;
    final isPlaceholder = content.childCount == 0 && !hasSharedContent;
    if (reportInvalidContent != null && !isPlaceholder && !schema.topNodeType.validContent(content)) {
      reportInvalidContent!(RangeError('Shared content does not fit the document schema'));
    }
    if (projectionError == null) pendingTextMerges.forEach(YConvert.mergeNextText);
    return content;
  }

  Object? updateInvalidContentError() {
    final error = projectionError;
    final isNewError = error != null && invalidContentError == null;
    invalidContentError = error;
    return isNewError ? error : null;
  }

  void notifyInvalidContent(Object? error) {
    if (error != null) onInvalidContent?.call(error);
  }

  void forceRerender() {
    clearMapping();
    Object? newError;
    exclusive(() {
      final view = this.view!;
      final selection = beforeTransactionSelection != null ? null : view.state.selection;
      final transaction = this.transaction..replace(0, view.state.doc.content.size, Slice(createDocumentContent(), 0, 0));
      newError = updateInvalidContentError();
      if (selection != null) {
        final size = transaction.doc.content.size;
        transaction.setSelection(TextSelection.create(transaction.doc, selection.anchor.clamp(0, size), selection.head.clamp(0, size)));
      }
      view.dispatch(transaction..setMeta(SyncPlugin.key, const SyncMeta(isChangeOrigin: true)));
    });
    notifyInvalidContent(newError);
  }

  void typeChanged(List<YEvent> events, yjs.Transaction sharedTransaction) {
    final view = this.view;
    if (view == null || events.isEmpty) return;
    final origin = sharedTransaction.origin;
    final isUndoRedoOperation = origin is UndoManager;
    final undoSelection = isUndoRedoOperation ? origin.currentStackItem?.meta[this] as RelativeSelection? : null;
    final selection = undoSelection ?? beforeTransactionSelection;
    final oldDocument = undoSelection != null ? null : view.state.doc;
    Object? newError;
    exclusive(() {
      sharedTransaction.deleteSet.iterateDeletedStructs(sharedTransaction, (struct) {
        if (struct is Item && struct.content is ContentType) deleteMapping((struct.content as ContentType).type);
      });
      sharedTransaction.changed.keys.forEach(deleteMapping);
      sharedTransaction.changedParentTypes.keys.forEach(deleteMapping);
      final transaction = replaceChangedChildren(this.transaction, createDocumentContent());
      newError = updateInvalidContentError();
      if (invalidContentError == null) restoreSelection(transaction, selection, oldDocument);
      view.dispatch(transaction..setMeta(SyncPlugin.key, SyncMeta(isChangeOrigin: true, isUndoRedoOperation: isUndoRedoOperation)));
    });
    notifyInvalidContent(newError);
  }

  void prosemirrorChanged(Node node) {
    if (invalidContentError != null) return;
    document.transact((transaction) {
      updateFragment(document, fragment, node);
      hasSharedContent = hasSharedContent || fragment.length > 0;
      beforeTransactionSelection = relativeSelection(view!.state);
    }, SyncPlugin.key);
  }

  void initView(EditorViewInterface view) {
    if (this.view != null) destroy();
    this.view = view;
    document.onBeforeAllTransactions.add(beforeAllTransactions);
    document.onAfterAllTransactions.add(afterAllTransactions);
    fragment.observeDeep(typeChanged);
  }

  void destroy() {
    if (view == null) return;
    view = null;
    fragment.unobserveDeep(typeChanged);
    document.onBeforeAllTransactions.remove(beforeAllTransactions);
    document.onAfterAllTransactions.remove(afterAllTransactions);
  }

  static Transaction replaceChangedChildren(Transaction transaction, Fragment content) {
    final oldContent = transaction.doc.content;
    var start = 0;
    var from = 0;
    while (start < oldContent.childCount && start < content.childCount && identical(oldContent.child(start), content.child(start))) {
      from += oldContent.child(start).nodeSize;
      start++;
    }
    var oldEnd = oldContent.childCount;
    var newEnd = content.childCount;
    var suffixSize = 0;
    while (oldEnd > start && newEnd > start && identical(oldContent.child(oldEnd - 1), content.child(newEnd - 1))) {
      suffixSize += oldContent.child(oldEnd - 1).nodeSize;
      oldEnd--;
      newEnd--;
    }
    if (start == oldEnd && start == newEnd) return transaction;
    final slice = Slice(content.cut(from, content.size - suffixSize), 0, 0);
    final step = ReplaceOperations.replaceStep(transaction.doc, from, oldContent.size - suffixSize, slice);
    if (step != null && (step.apply(transaction.doc).doc?.content.eq(content) ?? false)) return transaction..step(step);
    return transaction..replace(0, oldContent.size, Slice(content, 0, 0));
  }
}
