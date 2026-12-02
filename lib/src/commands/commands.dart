import '../input/platform.dart';
import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';

typedef Dispatch = void Function(Transaction transaction);

class Commands {
  static bool deleteSelection(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    if (state.selection.empty) return false;
    if (dispatch != null) dispatch(state.transaction.deleteSelection().scrollIntoView());
    return true;
  }

  static ResolvedPos? atBlockStart(EditorState state, EditorViewInterface? view) {
    final selection = state.selection;
    final cursor = selection is TextSelection ? selection.resolvedCursor : null;
    if (cursor == null || (view != null ? !view.endOfTextblock('backward') : cursor.parentOffset > 0)) return null;
    return cursor;
  }

  static bool joinBackward(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final cursor = atBlockStart(state, view);
    if (cursor == null) return false;
    final cut = findCutBefore(cursor);
    if (cut == null) {
      final range = cursor.blockRange();
      final target = range != null ? Structure.liftTarget(range) : null;
      if (target == null) return false;
      if (dispatch != null) dispatch(state.transaction.lift(range!, target).scrollIntoView());
      return true;
    }
    final before = cut.nodeBefore!;
    if (deleteBarrier(state, cut, dispatch, -1)) return true;
    if (cursor.parent.content.size == 0 && (textblockAt(before, 'end') || NodeSelection.isSelectable(before))) {
      for (var depth = cursor.depth;; depth--) {
        final deleteStep = ReplaceOperations.replaceStep(state.doc, cursor.before(depth), cursor.after(depth), Slice.empty);
        if (deleteStep is ReplaceStep && deleteStep.slice.size < deleteStep.to - deleteStep.from) {
          if (dispatch != null) {
            final transaction = state.transaction.step(deleteStep);
            transaction.setSelection(textblockAt(before, 'end')
                ? Selection.findFrom(transaction.doc.resolve(transaction.mapping.map(cut.pos, -1)), -1)!
                : NodeSelection.create(transaction.doc, cut.pos - before.nodeSize));
            dispatch(transaction.scrollIntoView());
          }
          return true;
        }
        if (depth == 1 || cursor.node(depth - 1).childCount > 1) break;
      }
    }
    if (before.isAtom && cut.depth == cursor.depth - 1) {
      if (dispatch != null) dispatch(state.transaction.delete(cut.pos - before.nodeSize, cut.pos).scrollIntoView());
      return true;
    }
    return false;
  }

  static bool joinTextblockBackward(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final cursor = atBlockStart(state, view);
    if (cursor == null) return false;
    final cut = findCutBefore(cursor);
    return cut != null ? joinTextblocksAround(state, cut, dispatch) : false;
  }

  static bool joinTextblockForward(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final cursor = atBlockEnd(state, view);
    if (cursor == null) return false;
    final cut = findCutAfter(cursor);
    return cut != null ? joinTextblocksAround(state, cut, dispatch) : false;
  }

  static bool joinTextblocksAround(EditorState state, ResolvedPos cut, Dispatch? dispatch) {
    var beforeText = cut.nodeBefore!;
    var beforePosition = cut.pos - 1;
    for (; !beforeText.isTextblock; beforePosition--) {
      if (beforeText.type.spec.isolating) return false;
      final child = beforeText.lastChild;
      if (child == null) return false;
      beforeText = child;
    }
    var afterText = cut.nodeAfter!;
    var afterPosition = cut.pos + 1;
    for (; !afterText.isTextblock; afterPosition++) {
      if (afterText.type.spec.isolating) return false;
      final child = afterText.firstChild;
      if (child == null) return false;
      afterText = child;
    }
    final step = ReplaceOperations.replaceStep(state.doc, beforePosition, afterPosition, Slice.empty);
    if (step == null) return false;
    final stepFrom = step is ReplaceStep ? step.from : (step as ReplaceAroundStep).from;
    if (stepFrom != beforePosition || (step is ReplaceStep && step.slice.size >= afterPosition - beforePosition)) return false;
    if (dispatch != null) {
      final transaction = state.transaction.step(step);
      transaction.setSelection(TextSelection.create(transaction.doc, beforePosition));
      dispatch(transaction.scrollIntoView());
    }
    return true;
  }

  static bool textblockAt(Node node, String side, [bool only = false]) {
    for (Node? scan = node; scan != null; scan = side == 'start' ? scan.firstChild : scan.lastChild) {
      if (scan.isTextblock) return true;
      if (only && scan.childCount != 1) return false;
    }
    return false;
  }

  static bool selectNodeBackward(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final head = state.selection.resolvedHead;
    ResolvedPos? cut = head;
    if (!state.selection.empty) return false;
    if (head.parent.isTextblock) {
      if (view != null ? !view.endOfTextblock('backward') : head.parentOffset > 0) return false;
      cut = findCutBefore(head);
    }
    final node = cut?.nodeBefore;
    if (node == null || !NodeSelection.isSelectable(node)) return false;
    if (dispatch != null) {
      dispatch(state.transaction.setSelection(NodeSelection.create(state.doc, cut!.pos - node.nodeSize)).scrollIntoView());
    }
    return true;
  }

  static ResolvedPos? findCutBefore(ResolvedPos position) {
    if (!position.parent.type.spec.isolating) {
      for (var depth = position.depth - 1; depth >= 0; depth--) {
        if (position.index(depth) > 0) return position.doc.resolve(position.before(depth + 1));
        if (position.node(depth).type.spec.isolating) break;
      }
    }
    return null;
  }

  static ResolvedPos? atBlockEnd(EditorState state, EditorViewInterface? view) {
    final selection = state.selection;
    final cursor = selection is TextSelection ? selection.resolvedCursor : null;
    if (cursor == null ||
        (view != null ? !view.endOfTextblock('forward') : cursor.parentOffset < cursor.parent.content.size)) {
      return null;
    }
    return cursor;
  }

  static bool joinForward(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final cursor = atBlockEnd(state, view);
    if (cursor == null) return false;
    final cut = findCutAfter(cursor);
    if (cut == null) return false;
    final after = cut.nodeAfter!;
    if (deleteBarrier(state, cut, dispatch, 1)) return true;
    if (cursor.parent.content.size == 0 && (textblockAt(after, 'start') || NodeSelection.isSelectable(after))) {
      final deleteStep = ReplaceOperations.replaceStep(state.doc, cursor.before(), cursor.after(), Slice.empty);
      if (deleteStep is ReplaceStep && deleteStep.slice.size < deleteStep.to - deleteStep.from) {
        if (dispatch != null) {
          final transaction = state.transaction.step(deleteStep);
          transaction.setSelection(textblockAt(after, 'start')
              ? Selection.findFrom(transaction.doc.resolve(transaction.mapping.map(cut.pos)), 1)!
              : NodeSelection.create(transaction.doc, transaction.mapping.map(cut.pos)));
          dispatch(transaction.scrollIntoView());
        }
        return true;
      }
    }
    if (after.isAtom && cut.depth == cursor.depth - 1) {
      if (dispatch != null) dispatch(state.transaction.delete(cut.pos, cut.pos + after.nodeSize).scrollIntoView());
      return true;
    }
    return false;
  }

  static bool selectNodeForward(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final head = state.selection.resolvedHead;
    ResolvedPos? cut = head;
    if (!state.selection.empty) return false;
    if (head.parent.isTextblock) {
      if (view != null ? !view.endOfTextblock('forward') : head.parentOffset < head.parent.content.size) return false;
      cut = findCutAfter(head);
    }
    final node = cut?.nodeAfter;
    if (node == null || !NodeSelection.isSelectable(node)) return false;
    if (dispatch != null) dispatch(state.transaction.setSelection(NodeSelection.create(state.doc, cut!.pos)).scrollIntoView());
    return true;
  }

  static ResolvedPos? findCutAfter(ResolvedPos position) {
    if (!position.parent.type.spec.isolating) {
      for (var depth = position.depth - 1; depth >= 0; depth--) {
        final parent = position.node(depth);
        if (position.index(depth) + 1 < parent.childCount) return position.doc.resolve(position.after(depth + 1));
        if (parent.type.spec.isolating) break;
      }
    }
    return null;
  }

  static bool joinUp(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final selection = state.selection;
    final nodeSelection = selection is NodeSelection;
    int point;
    if (selection is NodeSelection) {
      if (selection.node.isTextblock || !Structure.canJoin(state.doc, selection.from)) return false;
      point = selection.from;
    } else {
      final found = Structure.joinPoint(state.doc, selection.from, -1);
      if (found == null) return false;
      point = found;
    }
    if (dispatch != null) {
      final transaction = state.transaction.join(point);
      if (nodeSelection) {
        transaction.setSelection(NodeSelection.create(transaction.doc, point - state.doc.resolve(point).nodeBefore!.nodeSize));
      }
      dispatch(transaction.scrollIntoView());
    }
    return true;
  }

  static bool joinDown(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final selection = state.selection;
    int point;
    if (selection is NodeSelection) {
      if (selection.node.isTextblock || !Structure.canJoin(state.doc, selection.to)) return false;
      point = selection.to;
    } else {
      final found = Structure.joinPoint(state.doc, selection.to, 1);
      if (found == null) return false;
      point = found;
    }
    if (dispatch != null) dispatch(state.transaction.join(point).scrollIntoView());
    return true;
  }

  static bool lift(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final range = state.selection.resolvedFrom.blockRange(state.selection.resolvedTo);
    final target = range != null ? Structure.liftTarget(range) : null;
    if (target == null) return false;
    if (dispatch != null) dispatch(state.transaction.lift(range!, target).scrollIntoView());
    return true;
  }

  static bool newlineInCode(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final head = state.selection.resolvedHead;
    final anchor = state.selection.resolvedAnchor;
    if (!head.parent.type.spec.code || !head.sameParent(anchor)) return false;
    if (dispatch != null) dispatch(state.transaction.insertText('\n').scrollIntoView());
    return true;
  }

  static NodeType? defaultBlockAt(ContentMatch match) {
    for (var index = 0; index < match.edgeCount; index++) {
      final type = match.edge(index).type;
      if (type.isTextblock && !type.hasRequiredAttrs()) return type;
    }
    return null;
  }

  static bool exitCode(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final head = state.selection.resolvedHead;
    final anchor = state.selection.resolvedAnchor;
    if (!head.parent.type.spec.code || !head.sameParent(anchor)) return false;
    final above = head.node(-1);
    final after = head.indexAfter(-1);
    final type = defaultBlockAt(above.contentMatchAt(after));
    if (type == null || !above.canReplaceWith(after, after, type)) return false;
    if (dispatch != null) {
      final position = head.after();
      final transaction = state.transaction.replaceWith(position, position, type.createAndFill()!);
      transaction.setSelection(Selection.near(transaction.doc.resolve(position), 1));
      dispatch(transaction.scrollIntoView());
    }
    return true;
  }

  static bool createParagraphNear(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final selection = state.selection;
    final resolvedFrom = selection.resolvedFrom;
    final resolvedTo = selection.resolvedTo;
    if (selection is AllSelection || resolvedFrom.parent.inlineContent || resolvedTo.parent.inlineContent) return false;
    final type = defaultBlockAt(resolvedTo.parent.contentMatchAt(resolvedTo.indexAfter()));
    if (type == null || !type.isTextblock) return false;
    if (dispatch != null) {
      final side = (resolvedFrom.parentOffset == 0 && resolvedTo.index() < resolvedTo.parent.childCount ? resolvedFrom : resolvedTo).pos;
      final transaction = state.transaction.insert(side, type.createAndFill()!);
      transaction.setSelection(TextSelection.create(transaction.doc, side + 1));
      dispatch(transaction.scrollIntoView());
    }
    return true;
  }

  static bool liftEmptyBlock(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final selection = state.selection;
    final cursor = selection is TextSelection ? selection.resolvedCursor : null;
    if (cursor == null || cursor.parent.content.size > 0) return false;
    if (cursor.depth > 1 && cursor.after() != cursor.end(-1)) {
      final before = cursor.before();
      if (Structure.canSplit(state.doc, before)) {
        if (dispatch != null) dispatch(state.transaction.split(before).scrollIntoView());
        return true;
      }
    }
    final range = cursor.blockRange();
    final target = range != null ? Structure.liftTarget(range) : null;
    if (target == null) return false;
    if (dispatch != null) dispatch(state.transaction.lift(range!, target).scrollIntoView());
    return true;
  }

  static Command splitBlockAs([NodeTypeWithAttrs? Function(Node node, bool atEnd, ResolvedPos resolvedFrom)? splitNode]) {
    return (state, dispatch, view) {
      final selection = state.selection;
      if (selection is NodeSelection && selection.node.isBlock) {
        final resolvedFrom = selection.resolvedFrom;
        if (resolvedFrom.parentOffset == 0 || !Structure.canSplit(state.doc, resolvedFrom.pos)) return false;
        if (dispatch != null) dispatch(state.transaction.split(resolvedFrom.pos).scrollIntoView());
        return true;
      }
      if (selection.resolvedFrom.depth == 0) return false;
      final transaction = state.transaction;
      if (!selection.empty && (selection is TextSelection || selection is AllSelection)) transaction.deleteSelection();
      final resolvedFrom = transaction.selection.resolvedFrom;
      final mapFrom = transaction.steps.length;
      final types = <NodeTypeWithAttrs?>[];
      var splitDepth = 0;
      NodeType? defaultType;
      var atEnd = false;
      var atStart = false;
      for (var depth = resolvedFrom.depth;; depth--) {
        final node = resolvedFrom.node(depth);
        if (node.isBlock) {
          atEnd = resolvedFrom.end(depth) == resolvedFrom.pos + (resolvedFrom.depth - depth);
          atStart = resolvedFrom.start(depth) == resolvedFrom.pos - (resolvedFrom.depth - depth);
          defaultType = defaultBlockAt(resolvedFrom.node(depth - 1).contentMatchAt(resolvedFrom.indexAfter(depth - 1)));
          final splitType = splitNode?.call(resolvedFrom.parent, atEnd, resolvedFrom);
          types.insert(0, splitType ?? (atEnd && defaultType != null ? NodeTypeWithAttrs(defaultType) : null));
          splitDepth = depth;
          break;
        } else {
          if (depth == 1) return false;
          types.insert(0, null);
        }
      }
      final splitPosition = resolvedFrom.pos;
      var can = Structure.canSplit(transaction.doc, splitPosition, types.length, types);
      if (!can) {
        types[0] = defaultType != null ? NodeTypeWithAttrs(defaultType) : null;
        can = Structure.canSplit(transaction.doc, splitPosition, types.length, types);
      }
      if (!can) return false;
      transaction.split(splitPosition, types.length, types);
      if (!atEnd && atStart && !identical(resolvedFrom.node(splitDepth).type, defaultType)) {
        final mapping = transaction.mapping.slice(mapFrom);
        final first = mapping.map(resolvedFrom.before(splitDepth));
        final resolvedFirst = transaction.doc.resolve(first);
        if (defaultType != null &&
            resolvedFrom.node(splitDepth - 1).canReplaceWith(resolvedFirst.index(), resolvedFirst.index() + 1, defaultType)) {
          transaction.setNodeMarkup(mapping.map(resolvedFrom.before(splitDepth)), defaultType);
        }
      }
      if (dispatch != null) dispatch(transaction.scrollIntoView());
      return true;
    };
  }

  static final Command splitBlock = splitBlockAs();

  static bool splitBlockKeepMarks(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    return splitBlock(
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
  }

  static bool selectParentNode(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    final resolvedFrom = state.selection.resolvedFrom;
    final same = resolvedFrom.sharedDepth(state.selection.to);
    if (same == 0) return false;
    final position = resolvedFrom.before(same);
    if (dispatch != null) dispatch(state.transaction.setSelection(NodeSelection.create(state.doc, position)));
    return true;
  }

  static bool selectAll(EditorState state, Dispatch? dispatch, EditorViewInterface? view) {
    if (dispatch != null) dispatch(state.transaction.setSelection(AllSelection(state.doc)));
    return true;
  }

  static bool joinMaybeClear(EditorState state, ResolvedPos position, Dispatch? dispatch) {
    final before = position.nodeBefore;
    final after = position.nodeAfter;
    final index = position.index();
    if (before == null || after == null || !before.type.compatibleContent(after.type)) return false;
    if (before.content.size == 0 && position.parent.canReplace(index - 1, index)) {
      if (dispatch != null) dispatch(state.transaction.delete(position.pos - before.nodeSize, position.pos).scrollIntoView());
      return true;
    }
    if (!position.parent.canReplace(index, index + 1) || !(after.isTextblock || Structure.canJoin(state.doc, position.pos))) {
      return false;
    }
    if (dispatch != null) dispatch(state.transaction.join(position.pos).scrollIntoView());
    return true;
  }

  static bool deleteBarrier(EditorState state, ResolvedPos cut, Dispatch? dispatch, int direction) {
    final before = cut.nodeBefore!;
    final after = cut.nodeAfter!;
    final isolated = before.type.spec.isolating || after.type.spec.isolating;
    if (!isolated && joinMaybeClear(state, cut, dispatch)) return true;
    final canDeleteAfter = !isolated && cut.parent.canReplace(cut.index(), cut.index() + 1);
    if (canDeleteAfter) {
      final match = before.contentMatchAt(before.childCount);
      final connection = match.findWrapping(after.type);
      if (connection != null && match.matchType(connection.isNotEmpty ? connection[0] : after.type)!.validEnd) {
        if (dispatch != null) {
          final end = cut.pos + after.nodeSize;
          var wrap = Fragment.empty;
          for (var index = connection.length - 1; index >= 0; index--) {
            wrap = Fragment.from(connection[index].create(null, wrap));
          }
          wrap = Fragment.from(before.copy(wrap));
          final transaction = state.transaction.step(
            ReplaceAroundStep(cut.pos - 1, end, cut.pos, end, Slice(wrap, 1, 0), connection.length, true),
          );
          final joinAt = transaction.doc.resolve(end + 2 * connection.length);
          if (joinAt.nodeAfter != null &&
              identical(joinAt.nodeAfter!.type, before.type) &&
              Structure.canJoin(transaction.doc, joinAt.pos)) {
            transaction.join(joinAt.pos);
          }
          dispatch(transaction.scrollIntoView());
        }
        return true;
      }
    }
    final selectionAfter = after.type.spec.isolating || (direction > 0 && isolated) ? null : Selection.findFrom(cut, 1);
    final range = selectionAfter?.resolvedFrom.blockRange(selectionAfter.resolvedTo);
    final target = range != null ? Structure.liftTarget(range) : null;
    if (target != null && target >= cut.depth) {
      if (dispatch != null) dispatch(state.transaction.lift(range!, target).scrollIntoView());
      return true;
    }
    if (canDeleteAfter && textblockAt(after, 'start', true) && textblockAt(before, 'end')) {
      var at = before;
      final wrap = <Node>[];
      for (;;) {
        wrap.add(at);
        if (at.isTextblock) break;
        at = at.lastChild!;
      }
      var afterText = after;
      var afterDepth = 1;
      for (; !afterText.isTextblock; afterText = afterText.firstChild!) {
        afterDepth++;
      }
      if (at.canReplace(at.childCount, at.childCount, afterText.content)) {
        if (dispatch != null) {
          var end = Fragment.empty;
          for (var index = wrap.length - 1; index >= 0; index--) {
            end = Fragment.from(wrap[index].copy(end));
          }
          final transaction = state.transaction.step(ReplaceAroundStep(
            cut.pos - wrap.length,
            cut.pos + after.nodeSize,
            cut.pos + afterDepth,
            cut.pos + after.nodeSize - afterDepth,
            Slice(end, wrap.length, 0),
            0,
            true,
          ));
          dispatch(transaction.scrollIntoView());
        }
        return true;
      }
    }
    return false;
  }

  static Command selectTextblockSide(int side) {
    return (state, dispatch, view) {
      final selection = state.selection;
      final position = side < 0 ? selection.resolvedFrom : selection.resolvedTo;
      var depth = position.depth;
      while (position.node(depth).isInline) {
        if (depth == 0) return false;
        depth--;
      }
      if (!position.node(depth).isTextblock) return false;
      if (dispatch != null) {
        dispatch(state.transaction.setSelection(TextSelection.create(state.doc, side < 0 ? position.start(depth) : position.end(depth))));
      }
      return true;
    };
  }

  static final Command selectTextblockStart = selectTextblockSide(-1);

  static final Command selectTextblockEnd = selectTextblockSide(1);

  static Command wrapIn(NodeType nodeType, [Attrs? attrs]) {
    return (state, dispatch, view) {
      final range = state.selection.resolvedFrom.blockRange(state.selection.resolvedTo);
      final wrapping = range != null ? Structure.findWrapping(range, nodeType, attrs) : null;
      if (wrapping == null) return false;
      if (dispatch != null) dispatch(state.transaction.wrap(range!, wrapping).scrollIntoView());
      return true;
    };
  }

  static Command setBlockType(NodeType nodeType, [Attrs? attrs]) {
    return (state, dispatch, view) {
      var applicable = false;
      for (var index = 0; index < state.selection.ranges.length && !applicable; index++) {
        final range = state.selection.ranges[index];
        state.doc.nodesBetween(range.resolvedFrom.pos, range.resolvedTo.pos, (node, position, parent, childIndex) {
          if (applicable) return false;
          if (!node.isTextblock || node.hasMarkup(nodeType, attrs)) return null;
          if (identical(node.type, nodeType)) {
            applicable = true;
          } else {
            final resolved = state.doc.resolve(position);
            final nodeIndex = resolved.index();
            applicable = resolved.parent.canReplaceWith(nodeIndex, nodeIndex + 1, nodeType);
          }
          return null;
        });
      }
      if (!applicable) return false;
      if (dispatch != null) {
        final transaction = state.transaction;
        for (final range in state.selection.ranges) {
          transaction.setBlockType(range.resolvedFrom.pos, range.resolvedTo.pos, nodeType, attrs);
        }
        dispatch(transaction.scrollIntoView());
      }
      return true;
    };
  }

  static bool markApplies(Node document, List<SelectionRange> ranges, MarkType type, bool enterAtoms) {
    for (final range in ranges) {
      final resolvedFrom = range.resolvedFrom;
      final resolvedTo = range.resolvedTo;
      var can = resolvedFrom.depth == 0 ? document.inlineContent && document.type.allowsMarkType(type) : false;
      document.nodesBetween(resolvedFrom.pos, resolvedTo.pos, (node, position, parent, index) {
        if (can ||
            (!enterAtoms &&
                node.isAtom &&
                node.isInline &&
                position >= resolvedFrom.pos &&
                position + node.nodeSize <= resolvedTo.pos)) {
          return false;
        }
        can = node.inlineContent && node.type.allowsMarkType(type);
        return null;
      });
      if (can) return true;
    }
    return false;
  }

  static List<SelectionRange> removeInlineAtoms(List<SelectionRange> ranges) {
    final result = <SelectionRange>[];
    for (final range in ranges) {
      var resolvedFrom = range.resolvedFrom;
      final resolvedTo = range.resolvedTo;
      resolvedFrom.doc.nodesBetween(resolvedFrom.pos, resolvedTo.pos, (node, position, parent, index) {
        if (node.isAtom &&
            node.content.size > 0 &&
            node.isInline &&
            position >= resolvedFrom.pos &&
            position + node.nodeSize <= resolvedTo.pos) {
          if (position + 1 > resolvedFrom.pos) result.add(SelectionRange(resolvedFrom, resolvedFrom.doc.resolve(position + 1)));
          resolvedFrom = resolvedFrom.doc.resolve(position + 1 + node.content.size);
          return false;
        }
        return null;
      });
      if (resolvedFrom.pos < resolvedTo.pos) result.add(SelectionRange(resolvedFrom, resolvedTo));
    }
    return result;
  }

  static final RegExp whitespaceOnly = RegExp(r'^\s*$');
  static final RegExp leadingWhitespace = RegExp(r'^\s*');
  static final RegExp trailingWhitespace = RegExp(r'\s*$');

  static Command toggleMark(
    MarkType markType, {
    Attrs? attrs,
    bool removeWhenPresent = true,
    bool enterInlineAtoms = true,
    bool includeWhitespace = false,
  }) {
    final dropSpace = !includeWhitespace;
    return (state, dispatch, view) {
      final selection = state.selection;
      final cursor = selection is TextSelection ? selection.resolvedCursor : null;
      var ranges = selection.ranges;
      if ((selection.empty && cursor == null) || !markApplies(state.doc, ranges, markType, enterInlineAtoms)) return false;
      if (dispatch != null) {
        if (cursor != null) {
          if (markType.isInSet(state.storedMarks ?? cursor.marks()) != null) {
            dispatch(state.transaction.removeStoredMark(markType));
          } else {
            dispatch(state.transaction.addStoredMark(markType.create(attrs)));
          }
        } else {
          final transaction = state.transaction;
          bool add;
          if (!enterInlineAtoms) ranges = removeInlineAtoms(ranges);
          if (removeWhenPresent) {
            add = !ranges.any((range) => state.doc.rangeHasMark(range.resolvedFrom.pos, range.resolvedTo.pos, markType));
          } else {
            add = !ranges.every((range) {
              var missing = false;
              transaction.doc.nodesBetween(range.resolvedFrom.pos, range.resolvedTo.pos, (node, position, parent, index) {
                if (missing) return false;
                missing = markType.isInSet(node.marks) == null &&
                    parent != null &&
                    parent.type.allowsMarkType(markType) &&
                    !(node.isText &&
                        whitespaceOnly.hasMatch(node.textBetween(
                          range.resolvedFrom.pos - position > 0 ? range.resolvedFrom.pos - position : 0,
                          node.nodeSize < range.resolvedTo.pos - position ? node.nodeSize : range.resolvedTo.pos - position,
                        )));
                return null;
              });
              return !missing;
            });
          }
          for (final range in ranges) {
            if (!add) {
              transaction.removeMark(range.resolvedFrom.pos, range.resolvedTo.pos, markType);
            } else {
              var from = range.resolvedFrom.pos;
              var to = range.resolvedTo.pos;
              final start = range.resolvedFrom.nodeAfter;
              final end = range.resolvedTo.nodeBefore;
              final spaceStart = dropSpace && start != null && start.isText ? leadingWhitespace.firstMatch(start.text!)![0]!.length : 0;
              final spaceEnd = dropSpace && end != null && end.isText ? trailingWhitespace.firstMatch(end.text!)![0]!.length : 0;
              if (from + spaceStart < to) {
                from += spaceStart;
                to -= spaceEnd;
              }
              transaction.addMark(from, to, markType.create(attrs));
            }
          }
          dispatch(transaction.scrollIntoView());
        }
      }
      return true;
    };
  }

  static Dispatch wrapDispatchForJoin(Dispatch dispatch, bool Function(Node before, Node after) isJoinable) {
    return (transaction) {
      if (!transaction.isGeneric) {
        dispatch(transaction);
        return;
      }
      final ranges = <int>[];
      for (final map in transaction.mapping.maps) {
        for (var index = 0; index < ranges.length; index++) {
          ranges[index] = map.map(ranges[index]);
        }
        map.forEach((oldStart, oldEnd, newStart, newEnd) => ranges.addAll([newStart, newEnd]));
      }
      final joinable = <int>[];
      for (var index = 0; index < ranges.length; index += 2) {
        final from = ranges[index];
        final to = ranges[index + 1];
        final resolvedFrom = transaction.doc.resolve(from);
        final depth = resolvedFrom.sharedDepth(to);
        final parent = resolvedFrom.node(depth);
        for (var childIndex = resolvedFrom.indexAfter(depth), position = resolvedFrom.after(depth + 1);
            position <= to;
            ++childIndex) {
          final after = parent.maybeChild(childIndex);
          if (after == null) break;
          if (childIndex > 0 && !joinable.contains(position)) {
            final before = parent.child(childIndex - 1);
            if (identical(before.type, after.type) && isJoinable(before, after)) joinable.add(position);
          }
          position += after.nodeSize;
        }
      }
      joinable.sort();
      for (var index = joinable.length - 1; index >= 0; index--) {
        if (Structure.canJoin(transaction.doc, joinable[index])) transaction.join(joinable[index]);
      }
      dispatch(transaction);
    };
  }

  static Command autoJoin(Command command, Object isJoinable) {
    final bool Function(Node before, Node after) canJoin = isJoinable is List<String>
        ? (before, after) => isJoinable.contains(before.type.name)
        : isJoinable as bool Function(Node before, Node after);
    return (state, dispatch, view) => command(state, dispatch != null ? wrapDispatchForJoin(dispatch, canJoin) : null, view);
  }

  static Command chainCommands(List<Command> commands) {
    return (state, dispatch, view) {
      for (final command in commands) {
        if (command(state, dispatch, view)) return true;
      }
      return false;
    };
  }

  static final Command backspace = chainCommands([deleteSelection, joinBackward, selectNodeBackward]);

  static final Command deleteForward = chainCommands([deleteSelection, joinForward, selectNodeForward]);

  static final Map<String, Command> pcBaseKeymap = {
    'Enter': chainCommands([newlineInCode, createParagraphNear, liftEmptyBlock, splitBlock]),
    'Mod-Enter': exitCode,
    'Backspace': backspace,
    'Mod-Backspace': backspace,
    'Shift-Backspace': backspace,
    'Delete': deleteForward,
    'Mod-Delete': deleteForward,
    'Mod-a': selectAll,
  };

  static final Map<String, Command> macBaseKeymap = {
    'Ctrl-h': pcBaseKeymap['Backspace']!,
    'Alt-Backspace': pcBaseKeymap['Mod-Backspace']!,
    'Ctrl-d': pcBaseKeymap['Delete']!,
    'Ctrl-Alt-Backspace': pcBaseKeymap['Mod-Delete']!,
    'Alt-Delete': pcBaseKeymap['Mod-Delete']!,
    'Alt-d': pcBaseKeymap['Mod-Delete']!,
    'Ctrl-a': selectTextblockStart,
    'Ctrl-e': selectTextblockEnd,
    ...pcBaseKeymap,
  };

  static Map<String, Command> get baseKeymap => KeyboardPlatformSettings.isApple ? macBaseKeymap : pcBaseKeymap;
}
