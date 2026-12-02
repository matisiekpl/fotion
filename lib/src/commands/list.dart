import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';

class ListCommands {
  static const NodeSpec orderedList = NodeSpec(attrs: {'order': AttributeSpec(defaultValue: 1, validateType: 'number')});

  static const NodeSpec bulletList = NodeSpec();

  static const NodeSpec listItem = NodeSpec(defining: true);

  static Map<String, NodeSpec> addListNodes(Map<String, NodeSpec> nodes, String itemContent, [String? listGroup]) {
    return {
      ...nodes,
      'ordered_list': orderedList.copyWith(content: 'list_item+', group: listGroup),
      'bullet_list': bulletList.copyWith(content: 'list_item+', group: listGroup),
      'list_item': listItem.copyWith(content: itemContent),
    };
  }

  static Command wrapInList(NodeType listType, [Attrs? attrs]) {
    return (state, dispatch, view) {
      final range = state.selection.resolvedFrom.blockRange(state.selection.resolvedTo);
      if (range == null) return false;
      final transaction = dispatch != null ? state.transaction : null;
      if (!wrapRangeInList(transaction, range, listType, attrs)) return false;
      if (dispatch != null) dispatch(transaction!.scrollIntoView());
      return true;
    };
  }

  static bool wrapRangeInList(Transaction? transaction, NodeRange range, NodeType listType, [Attrs? attrs]) {
    var doJoin = false;
    var outerRange = range;
    var innerRange = range;
    final document = range.resolvedFrom.doc;
    if (range.depth >= 2 && range.resolvedFrom.node(range.depth - 1).type.compatibleContent(listType) && range.startIndex == 0) {
      if (range.resolvedFrom.index(range.depth - 1) == 0) return false;
      final insert = document.resolve(range.start - 2);
      outerRange = NodeRange(insert, insert, range.depth);
      if (range.endIndex < range.parent.childCount) {
        innerRange = NodeRange(range.resolvedFrom, document.resolve(range.resolvedTo.end(range.depth)), range.depth);
      }
      doJoin = true;
    }
    final wrap = Structure.findWrapping(outerRange, listType, attrs, innerRange);
    if (wrap == null) return false;
    if (transaction != null) doWrapInList(transaction, innerRange, wrap, doJoin, listType);
    return true;
  }

  static Transaction doWrapInList(Transaction transaction, NodeRange range, List<NodeTypeWithAttrs> wrappers, bool joinBefore, NodeType listType) {
    var content = Fragment.empty;
    for (var index = wrappers.length - 1; index >= 0; index--) {
      content = Fragment.from(wrappers[index].type.create(wrappers[index].attrs, content));
    }
    transaction.step(ReplaceAroundStep(
      range.start - (joinBefore ? 2 : 0),
      range.end,
      range.start,
      range.end,
      Slice(content, 0, 0),
      wrappers.length,
      true,
    ));
    var found = 0;
    for (var index = 0; index < wrappers.length; index++) {
      if (identical(wrappers[index].type, listType)) found = index + 1;
    }
    final splitDepth = wrappers.length - found;
    var splitPosition = range.start + wrappers.length - (joinBefore ? 2 : 0);
    final parent = range.parent;
    for (var index = range.startIndex, end = range.endIndex, first = true; index < end; index++, first = false) {
      if (!first && splitDepth > 0 && Structure.canSplit(transaction.doc, splitPosition, splitDepth)) {
        transaction.split(splitPosition, splitDepth);
        splitPosition += 2 * splitDepth;
      }
      splitPosition += parent.child(index).nodeSize;
    }
    return transaction;
  }

  static bool isItem(Object itemType, NodeType type) {
    if (itemType is NodeType) return identical(type, itemType);
    return (itemType as List<NodeType>).contains(type);
  }

  static Command splitListItem(Object itemType, [Attrs? itemAttrs]) {
    return (state, dispatch, view) {
      final selection = state.selection;
      final resolvedFrom = selection.resolvedFrom;
      final resolvedTo = selection.resolvedTo;
      if ((selection is NodeSelection && selection.node.isBlock) || resolvedFrom.depth < 2 || !resolvedFrom.sameParent(resolvedTo)) {
        return false;
      }
      final grandParent = resolvedFrom.node(-1);
      if (!isItem(itemType, grandParent.type)) return false;
      if (resolvedFrom.parent.content.size == 0 && resolvedFrom.node(-1).childCount == resolvedFrom.indexAfter(-1)) {
        if (resolvedFrom.depth == 3 ||
            !isItem(itemType, resolvedFrom.node(-3).type) ||
            resolvedFrom.index(-2) != resolvedFrom.node(-2).childCount - 1) {
          return false;
        }
        if (resolvedFrom.indexAfter(-3) < resolvedFrom.node(-3).childCount) {
          return liftListItem(itemType)(state, dispatch, view);
        }
        if (dispatch != null) {
          var wrap = Fragment.empty;
          final depthBefore = resolvedFrom.index(-1) > 0
              ? 1
              : resolvedFrom.index(-2) > 0
                  ? 2
                  : 3;
          for (var depth = resolvedFrom.depth - depthBefore; depth >= resolvedFrom.depth - 3; depth--) {
            wrap = Fragment.from(resolvedFrom.node(depth).copy(wrap));
          }
          final depthAfter = resolvedFrom.indexAfter(-1) < resolvedFrom.node(-2).childCount
              ? 1
              : resolvedFrom.indexAfter(-2) < resolvedFrom.node(-3).childCount
                  ? 2
                  : 3;
          wrap = wrap.append(Fragment.from(resolvedFrom.node(-3).type.createAndFill()));
          final start = resolvedFrom.before(resolvedFrom.depth - (depthBefore - 1));
          final transaction = state.transaction.replace(start, resolvedFrom.after(-depthAfter), Slice(wrap, 4 - depthBefore, 0));
          var selectionPosition = -1;
          transaction.doc.nodesBetween(start, transaction.doc.content.size, (node, position, parent, index) {
            if (selectionPosition > -1) return false;
            if (node.isTextblock && node.content.size == 0) selectionPosition = position + 1;
            return null;
          });
          if (selectionPosition > -1) transaction.setSelection(Selection.near(transaction.doc.resolve(selectionPosition)));
          dispatch(transaction.scrollIntoView());
        }
        return true;
      }
      final nextType = resolvedTo.pos == resolvedFrom.end() ? grandParent.contentMatchAt(0).defaultType : null;
      final transaction = state.transaction.delete(resolvedFrom.pos, resolvedTo.pos);
      final types = nextType != null || itemAttrs != null
          ? <NodeTypeWithAttrs?>[
              itemAttrs != null ? NodeTypeWithAttrs(grandParent.type, itemAttrs) : null,
              nextType != null ? NodeTypeWithAttrs(nextType) : null,
            ]
          : null;
      if (!Structure.canSplit(transaction.doc, resolvedFrom.pos, 2, types)) return false;
      if (dispatch != null) dispatch(transaction.split(resolvedFrom.pos, 2, types).scrollIntoView());
      return true;
    };
  }

  static Command splitListItemKeepMarks(Object itemType, [Attrs? itemAttrs]) {
    final split = splitListItem(itemType, itemAttrs);
    return (state, dispatch, view) {
      return split(
        state,
        dispatch == null
            ? null
            : (transaction) {
                final marks = state.storedMarks ??
                    (state.selection.resolvedTo.parentOffset > 0 ? state.selection.resolvedFrom.marks() : null);
                if (marks != null) transaction.ensureMarks(marks);
                dispatch(transaction);
              },
        view,
      );
    };
  }

  static Command liftListItem(Object itemType) {
    return (state, dispatch, view) {
      final range = state.selection.resolvedFrom.blockRange(
        state.selection.resolvedTo,
        (node) => node.childCount > 0 && isItem(itemType, node.firstChild!.type),
      );
      if (range == null) return false;
      if (dispatch == null) return true;
      if (isItem(itemType, state.selection.resolvedFrom.node(range.depth - 1).type)) {
        return liftToOuterList(state, dispatch, range);
      }
      return liftOutOfList(state, dispatch, range);
    };
  }

  static bool liftToOuterList(EditorState state, void Function(Transaction transaction) dispatch, NodeRange range) {
    final transaction = state.transaction;
    var currentRange = range;
    final end = range.end;
    final endOfList = range.resolvedTo.end(range.depth);
    final itemType = range.parent.child(range.endIndex - 1).type;
    if (end < endOfList) {
      transaction.step(ReplaceAroundStep(
        end - 1,
        endOfList,
        end,
        endOfList,
        Slice(Fragment.from(itemType.create(null, range.parent.copy())), 1, 0),
        1,
        true,
      ));
      currentRange = NodeRange(transaction.doc.resolve(range.resolvedFrom.pos), transaction.doc.resolve(endOfList), range.depth);
    }
    final target = Structure.liftTarget(currentRange);
    if (target == null) return false;
    transaction.lift(currentRange, target);
    final after = transaction.doc.resolve(transaction.mapping.map(end, -1) - 1);
    if (Structure.canJoin(transaction.doc, after.pos) && identical(after.nodeBefore!.type, after.nodeAfter!.type)) {
      transaction.join(after.pos);
    }
    dispatch(transaction.scrollIntoView());
    return true;
  }

  static bool liftOutOfList(EditorState state, void Function(Transaction transaction) dispatch, NodeRange range) {
    final transaction = state.transaction;
    final list = range.parent;
    for (var position = range.end, index = range.endIndex - 1, end = range.startIndex; index > end; index--) {
      position -= list.child(index).nodeSize;
      transaction.delete(position - 1, position + 1);
    }
    final resolvedStart = transaction.doc.resolve(range.start);
    final item = resolvedStart.nodeAfter!;
    if (transaction.mapping.map(range.end) != range.start + resolvedStart.nodeAfter!.nodeSize) return false;
    final atStart = range.startIndex == 0;
    final atEnd = range.endIndex == list.childCount;
    final parent = resolvedStart.node(-1);
    final indexBefore = resolvedStart.index(-1);
    if (!parent.canReplace(
      indexBefore + (atStart ? 0 : 1),
      indexBefore + 1,
      item.content.append(atEnd ? Fragment.empty : Fragment.from(list)),
    )) {
      return false;
    }
    final start = resolvedStart.pos;
    final end = start + item.nodeSize;
    transaction.step(ReplaceAroundStep(
      start - (atStart ? 1 : 0),
      end + (atEnd ? 1 : 0),
      start + 1,
      end - 1,
      Slice(
        (atStart ? Fragment.empty : Fragment.from(list.copy(Fragment.empty)))
            .append(atEnd ? Fragment.empty : Fragment.from(list.copy(Fragment.empty))),
        atStart ? 0 : 1,
        atEnd ? 0 : 1,
      ),
      atStart ? 0 : 1,
    ));
    dispatch(transaction.scrollIntoView());
    return true;
  }

  static Command sinkListItem(Object itemType) {
    return (state, dispatch, view) {
      final range = state.selection.resolvedFrom.blockRange(
        state.selection.resolvedTo,
        (node) => node.childCount > 0 && isItem(itemType, node.firstChild!.type),
      );
      if (range == null) return false;
      final startIndex = range.startIndex;
      if (startIndex == 0) return false;
      final parent = range.parent;
      final nodeBefore = parent.child(startIndex - 1);
      if (!isItem(itemType, nodeBefore.type)) return false;
      if (dispatch != null) {
        final nestedBefore = nodeBefore.lastChild != null && identical(nodeBefore.lastChild!.type, parent.type);
        final inner = Fragment.from(nestedBefore ? nodeBefore.lastChild!.lastChild!.type.create() : null);
        final slice = Slice(
          Fragment.from(nodeBefore.type.create(null, Fragment.from(parent.type.create(null, inner)))),
          nestedBefore ? 3 : 1,
          0,
        );
        final before = range.start;
        final after = range.end;
        dispatch(state.transaction
            .step(ReplaceAroundStep(before - (nestedBefore ? 3 : 1), after, before, after, slice, 1, true))
            .scrollIntoView());
      }
      return true;
    };
  }
}
