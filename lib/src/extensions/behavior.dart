import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../blocks/definition.dart';
import '../commands/commands.dart';
import '../core/decoration.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../model/model.dart';
import '../state/gap_cursor.dart';
import '../state/state.dart';
import '../transform/transform.dart';
import 'block_move.dart';
import 'block_selection.dart';

class BehaviorStorage {
  final List<FotionBlock> blocks;
  final Set<String> lockedNodes;
  final bool withTitle;
  final bool trailingParagraph;

  BehaviorStorage({required this.blocks, required List<String> lockedNodes, required this.withTitle, required this.trailingParagraph})
      : lockedNodes = {...lockedNodes, for (final block in blocks) if (block.locked) block.name};

  static const String name = 'behavior';

  static BehaviorStorage? of(EditorCore editor) => editor.storageOf<BehaviorStorage>(name);

  Set<String> get pinnedNames => {for (final block in blocks) if (block.isPinned) block.name};

  Set<String> get neighbours => {for (final block in blocks) if (block.pinnedNeighbour) block.name};

  FotionBlock? definition(String type) {
    for (final block in blocks) {
      if (block.name == type) return block;
    }
    return null;
  }
}

class Behavior {
  static Map<String, int> lockedCounts(Node document, Set<String> locked) {
    final counts = <String, int>{};
    if (locked.isEmpty) return counts;
    document.descendants((node, position, parent, index) {
      if (locked.contains(node.type.name)) counts[node.type.name] = (counts[node.type.name] ?? 0) + 1;
      return !node.isTextblock;
    });
    return counts;
  }

  static bool removesLockedNode(Node before, Node after, Set<String> locked) {
    final previous = lockedCounts(before, locked);
    if (previous.isEmpty) return false;
    final next = lockedCounts(after, locked);
    return previous.entries.any((entry) => (next[entry.key] ?? 0) < entry.value);
  }

  static List<int> topLevelPositions(Node document, String name) {
    final positions = <int>[];
    document.forEach((node, offset, index) {
      if (node.type.name == name) positions.add(offset);
    });
    return positions;
  }

  static List<int> nestedPositions(Node document, String name) {
    final positions = <int>[];
    document.descendants((node, position, parent, index) {
      if (node.type.name == name && !identical(parent, document)) positions.add(position);
      return !node.isTextblock;
    });
    return positions;
  }

  static bool isEditableNeighbour(Node? node, Set<String> neighbours) => node != null && (node.isTextblock || neighbours.contains(node.type.name));

  static int? topLevelIndex(Node document, String name) {
    for (var index = 0; index < document.childCount; index++) {
      if (document.child(index).type.name == name) return index;
    }
    return null;
  }

  static int positionOfIndex(Node document, int index) {
    var position = 0;
    for (var current = 0; current < index; current++) {
      position += document.child(current).nodeSize;
    }
    return position;
  }

  static bool enforcePinned(Transaction transaction, Schema schema, FotionBlock definition, bool withTitle, Set<String> neighbours) {
    final type = schema.nodes[definition.name];
    final paragraph = schema.nodes['paragraph'];
    if (type == null || paragraph == null) return false;
    var changed = false;
    for (final position in nestedPositions(transaction.doc, definition.name).reversed) {
      final node = transaction.doc.nodeAt(position);
      if (node != null) {
        transaction.delete(position, position + node.nodeSize);
        changed = true;
      }
    }
    final positions = topLevelPositions(transaction.doc, definition.name);
    final end = definition.placement == BlockPlacement.pinnedEnd;
    final keep = positions.isEmpty ? null : (end ? positions.last : positions.first);
    for (final position in positions.reversed) {
      if (position == keep) continue;
      final node = transaction.doc.nodeAt(position);
      if (node != null) {
        transaction.delete(position, position + node.nodeSize);
        changed = true;
      }
    }
    final remaining = topLevelPositions(transaction.doc, definition.name);
    Node? pinned = remaining.isEmpty ? null : transaction.doc.nodeAt(remaining.first);
    if (remaining.isNotEmpty && pinned != null) {
      final startIndex = withTitle ? 1 : 0;
      final index = transaction.doc.resolve(remaining.first).index(0);
      final targetIndex = end ? transaction.doc.childCount - 1 : startIndex;
      if (index != targetIndex) {
        transaction.delete(remaining.first, remaining.first + pinned.nodeSize);
        changed = true;
      } else {
        pinned = null;
      }
    } else {
      pinned = type.createAndFill();
    }
    if (pinned != null) {
      final document = transaction.doc;
      if (end) {
        transaction.insert(document.content.size, pinned);
      } else {
        transaction.insert(withTitle && document.firstChild != null ? document.firstChild!.nodeSize : 0, pinned);
      }
      changed = true;
    }
    final document = transaction.doc;
    final index = topLevelIndex(document, definition.name);
    if (index == null) return changed;
    if (end) {
      final previous = index > 0 ? document.child(index - 1) : null;
      final previousIsTitle = withTitle && index - 1 == 0;
      if (!isEditableNeighbour(previous, neighbours) || previousIsTitle) {
        transaction.insert(positionOfIndex(document, index), paragraph.create());
        changed = true;
      }
    } else {
      final next = index + 1 < document.childCount ? document.child(index + 1) : null;
      if (!isEditableNeighbour(next, neighbours)) {
        transaction.insert(positionOfIndex(document, index + 1), paragraph.create());
        changed = true;
      }
    }
    return changed;
  }

  static Transaction? applyPinnedBlocks(EditorState state, List<FotionBlock> blocks, bool withTitle, [List<Transaction> transactions = const []]) {
    final pinned = [for (final block in blocks) if (block.isPinned) block];
    if (pinned.isEmpty) return null;
    final neighbours = {for (final block in blocks) if (block.pinnedNeighbour) block.name};
    final transaction = state.transaction;
    var changed = false;
    for (final definition in pinned) {
      changed = enforcePinned(transaction, state.schema, definition, withTitle, neighbours) || changed;
    }
    if (!changed) return null;
    transaction.setMeta(EditorMeta.allowLocked, true).setMeta(EditorMeta.pinned, true);
    final userEdit = transactions.any((item) => item.docChanged && item.getMeta(EditorMeta.addToHistory) != false && !ChangeOrigin.isRemote(item));
    return userEdit ? transaction : transaction.setMeta(EditorMeta.addToHistory, false);
  }

  static int? emptyDocumentParagraph(Node document, bool withTitle, Set<String> pinned) {
    int? first;
    var empty = true;
    document.forEach((node, offset, index) {
      if ((withTitle && index == 0) || pinned.contains(node.type.name)) return;
      empty = empty && node.type.name == 'paragraph' && node.content.size == 0;
      first ??= offset;
    });
    return empty ? first : null;
  }

  static bool deleteAroundLocked(EditorCore editor) {
    final state = editor.state;
    final selection = state.selection;
    final locked = BehaviorStorage.of(editor)?.lockedNodes ?? const <String>{};
    if (selection.empty || locked.isEmpty) return false;
    final kept = <(int, int)>[];
    state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
      if (locked.contains(node.type.name)) {
        kept.add((position, position + node.nodeSize));
        return false;
      }
      return !node.isTextblock;
    });
    if (kept.isEmpty) return false;
    final transaction = state.transaction;
    var end = selection.to;
    for (final (from, to) in kept.reversed) {
      if (to < end) transaction.delete(to, end);
      end = end < from ? end : from;
    }
    if (selection.from < end) transaction.delete(selection.from, end);
    if (!transaction.docChanged) return true;
    transaction.setSelection(Selection.near(transaction.doc.resolve(transaction.mapping.map(selection.from))));
    editor.dispatch(transaction.scrollIntoView());
    return true;
  }

  static int titleSize(EditorCore editor) {
    final storage = BehaviorStorage.of(editor);
    return storage != null && storage.withTitle ? editor.state.doc.firstChild?.nodeSize ?? 0 : 0;
  }

  static bool canSelectParagraph(Selection selection) {
    final from = selection.resolvedFrom;
    return selection is TextSelection && from.sameParent(selection.resolvedTo) && from.parent.isTextblock && from.parent.content.size > 0;
  }

  static bool selectParagraph(EditorCore editor) {
    final selection = editor.state.selection;
    final from = selection.resolvedFrom;
    if (!canSelectParagraph(selection) || (selection.from == from.start() && selection.to == from.end())) return false;
    return editor.chain().setTextSelection(from.start(), from.end()).run();
  }

  static bool selectBlocks(EditorCore editor) {
    final document = editor.state.doc;
    final title = titleSize(editor);
    if (title == 0) return editor.chain().selectAll().run();
    if (title < document.content.size) {
      editor.dispatch(editor.state.transaction.setSelection(TextSelection.between(document.resolve(title), document.resolve(document.content.size))).setMeta(EditorMeta.selectBlock, true));
    }
    return true;
  }

  static bool selectAll(EditorCore editor) {
    final title = titleSize(editor);
    if (title > 0 && editor.state.selection.resolvedHead.pos < title) return editor.chain().setTextSelection(1, title - 1).run();
    return selectParagraph(editor) || selectBlocks(editor);
  }

  static const Set<String> listTypes = {'bulletList', 'orderedList', 'taskList'};

  static bool mergeIntoPrevious(EditorState state, Dispatch? dispatch, bool withTitle) {
    final selection = state.selection;
    final from = selection.resolvedFrom;
    final previous = selection.empty && from.parent.isTextblock && from.parentOffset == 0 ? Selection.findFrom(state.doc.resolve(from.before()), -1, true) : null;
    if (previous == null || previous.resolvedFrom.parent.type.spec.code || from.parent.type.spec.code || (withTitle && previous.resolvedFrom.depth == 1 && previous.resolvedFrom.index(0) == 0)) return false;
    var depth = from.depth;
    while (depth > 1 && from.node(depth - 1).childCount == 1) {
      depth -= 1;
    }
    if (!from.node(depth - 1).canReplace(from.index(depth - 1), from.index(depth - 1) + 1)) return false;
    if (dispatch != null) {
      final transaction = state.transaction.delete(from.before(depth), from.after(depth)).insert(previous.from, from.parent.content);
      dispatch(transaction.setSelection(TextSelection.create(transaction.doc, previous.from)).scrollIntoView());
    }
    return true;
  }

  static bool splitLikeNotion(EditorState state, Dispatch? dispatch, bool withTitle) {
    final selection = state.selection;
    final from = selection.resolvedFrom;
    final to = selection.resolvedTo;
    final line = from.parent.type.spec.code ? from.parent.textBetween(0, from.parentOffset).split('\n').last : '';
    final indent = RegExp(r'^[ \t]*').stringMatch(line)!;
    if (indent.isNotEmpty && from.sameParent(to)) {
      if (dispatch != null) dispatch(state.transaction.insertText('\n$indent', selection.from, selection.to).scrollIntoView());
      return true;
    }
    if (selection.empty && from.parent.type.name == 'heading' && from.parent.content.size == 0) {
      if (dispatch != null) dispatch(state.transaction.setNodeMarkup(from.before(), state.schema.nodes['paragraph']).scrollIntoView());
      return true;
    }
    if (selection.empty &&
        from.parent.type.name == 'paragraph' &&
        from.parent.content.size == 0 &&
        from.depth > 3 &&
        const {'listItem', 'taskItem'}.contains(from.node(from.depth - 1).type.name) &&
        from.node(from.depth - 1).childCount == 1 &&
        from.index(from.depth - 2) == from.node(from.depth - 2).childCount - 1 &&
        BlockMove.containerTypes.contains(from.node(from.depth - 3).type.name) &&
        from.index(from.depth - 3) == from.node(from.depth - 3).childCount - 1) {
      if (dispatch != null) {
        final list = from.node(from.depth - 2);
        final container = from.node(from.depth - 3);
        final transaction = state.transaction;
        if (list.childCount > 1) {
          transaction.delete(from.before(from.depth - 1), from.after(from.depth - 1));
        } else if (container.childCount > 1) {
          transaction.delete(from.before(from.depth - 2), from.after(from.depth - 2));
        } else {
          transaction.replaceWith(from.before(from.depth - 2), from.after(from.depth - 2), state.schema.nodes['paragraph']!.create());
        }
        final position = transaction.mapping.map(from.after(container.type.name == 'detailsContent' ? from.depth - 4 : from.depth - 3));
        transaction.insert(position, list.type.create(null, [from.node(from.depth - 1).type.createAndFill()!]));
        dispatch(transaction.setSelection(TextSelection.create(transaction.doc, position + 3)).scrollIntoView());
      }
      return true;
    }
    if (selection.empty && from.parent.type.name == 'paragraph' && from.parent.content.size == 0 && from.depth > 1) {
      final callout = from.node(from.depth - 1);
      if (callout.type.name == 'callout' && from.index(from.depth - 1) == callout.childCount - 1) {
        if (dispatch != null) {
          final transaction = state.transaction;
          if (callout.childCount > 1) transaction.delete(from.before(), from.after());
          final position = transaction.mapping.map(from.after(from.depth - 1));
          transaction.insert(position, state.schema.nodes['paragraph']!.create());
          dispatch(transaction.setSelection(TextSelection.create(transaction.doc, position + 1)).scrollIntoView());
        }
        return true;
      }
    }
    final wrapper = from.depth > 1 ? from.node(from.depth - 1).type.name : '';
    if (selection.empty && from.parentOffset == 0 && from.parent.content.size > 0 && from.index(from.depth - 1) == 0 && ((wrapper == 'blockquote' && from.parent.type.name == 'paragraph') || from.parent.type.name == 'detailsSummary' || (wrapper == 'taskItem' && from.node(-1).attrs['checked'] == true))) {
      final empty = wrapper == 'blockquote' ? state.schema.nodes['paragraph']!.create() : from.node(from.depth - 1).type.createAndFill(wrapper == 'taskItem' ? {'checked': true} : null);
      if (empty == null) return false;
      if (dispatch != null) {
        final transaction = state.transaction.insert(from.before(from.depth - 1), empty);
        dispatch(transaction.setSelection(TextSelection.create(transaction.doc, from.pos + empty.nodeSize)).scrollIntoView());
      }
      return true;
    }
    if (selection is! TextSelection || !from.sameParent(to) || from.parentOffset == 0 || (withTitle && from.depth == 1 && from.index(0) == 0)) return false;
    final heading = from.parent.type.name == 'heading';
    final quote = from.depth > 1 && from.parent.type.name == 'paragraph' && from.node(from.depth - 1).type.name == 'blockquote';
    if (!quote && !(heading && to.parentOffset < to.parent.content.size)) return false;
    if (dispatch != null) {
      final transaction = state.transaction.deleteSelection();
      final position = transaction.selection.from;
      transaction.split(position, 1, [NodeTypeWithAttrs(state.schema.nodes['paragraph']!)]);
      var caret = position + 2;
      if (quote) {
        final start = transaction.doc.resolve(caret);
        final range = start.blockRange(transaction.doc.resolve(start.end(start.depth - 1)));
        final target = range == null ? null : Structure.liftTarget(range);
        if (range != null && target != null) {
          final steps = transaction.steps.length;
          transaction.lift(range, target);
          caret = transaction.mapping.slice(steps).map(caret);
        }
      }
      dispatch(transaction.setSelection(TextSelection.create(transaction.doc, caret)).scrollIntoView());
    }
    return true;
  }

  static bool removeEmptyBlock(EditorState state, Dispatch? dispatch) {
    final selection = state.selection;
    final from = selection.resolvedFrom;
    final item = from.depth > 1 && const {'listItem', 'taskItem'}.contains(from.node(from.depth - 1).type.name);
    final depth = item ? from.depth - 1 : from.depth;
    final next = from.index(depth - 1) < from.node(depth - 1).childCount - 1 ? from.node(depth - 1).child(from.index(depth - 1) + 1) : null;
    if (!selection.empty || from.parent.type.name != 'paragraph' || from.parent.content.size > 0 || (item && from.node(from.depth - 1).childCount > 1) || next == null || next.isAtom) return false;
    if (dispatch == null) return true;
    final transaction = state.transaction.delete(from.before(depth), from.after(depth));
    dispatch(transaction.setSelection(Selection.near(transaction.doc.resolve(from.before(depth)))).scrollIntoView());
    return true;
  }

  static List<int> adjacentListJoins(Node node, int start, List<int> joins) {
    Node? previous;
    node.forEach((child, offset, index) {
      if (previous?.type == child.type && listTypes.contains(child.type.name) && (child.type.name != 'orderedList' || child.attrs['start'] == 1)) joins.add(start + offset);
      if (!child.isTextblock && !child.isAtom) adjacentListJoins(child, start + offset + 1, joins);
      previous = child;
    });
    return joins;
  }

  static bool joinOutOfContainer(EditorCore editor, EditorState state, Dispatch? dispatch) {
    final selection = state.selection;
    final from = selection.resolvedFrom;
    if (!selection.empty || !from.parent.isTextblock || from.parent.type.spec.code || from.parentOffset != 0) return false;
    final range = from.depth > 2 && listTypes.contains(from.node(from.depth - 2).type.name) && (from.index(from.depth - 1) > 0 || (from.depth > 4 && listTypes.contains(from.node(from.depth - 4).type.name))) ? from.blockRange(state.doc.resolve(from.end(-1))) : null;
    final liftDepth = range == null ? null : Structure.liftTarget(range);
    if (range != null && liftDepth != null) {
      if (dispatch != null) dispatch(state.transaction.lift(range, liftDepth).scrollIntoView());
      return true;
    }
    final container = from.node(from.depth - 1);
    final index = from.index(from.depth - 1);
    final first = index == 0 && BlockMove.containerTypes.contains(container.type.name);
    final sibling = index > 0 ? container.child(index - 1) : null;
    final siblingPosition = from.before() - (sibling?.nodeSize ?? 0);
    if (!first && sibling?.type.name != 'callout' && sibling?.type.name != 'details' && sibling?.type.name != 'horizontalRule' && !listTypes.contains(sibling?.type.name)) return false;
    final filler = sibling?.type.name == 'details' && sibling!.lastChild!.childCount == 1 && sibling.lastChild!.firstChild!.isTextblock && sibling.lastChild!.firstChild!.content.size == 0;
    final previous = !first && sibling!.type.name == 'details' && (filler || !BlockMove.isOpenContainer(editor, sibling, siblingPosition)) ? TextSelection.create(state.doc, siblingPosition + sibling.firstChild!.nodeSize) : Selection.findFrom(state.doc.resolve(from.before()), -1, true);
    if (previous == null) return false;
    final target = previous.resolvedFrom.parent;
    if (!target.canReplace(target.childCount, target.childCount, from.parent.content)) return false;
    if (dispatch != null) {
      final transaction = state.transaction;
      if (!first || container.childCount > 1) {
        transaction.delete(from.before(), from.after());
      } else if (container.type.name == 'callout') {
        transaction.delete(from.before(from.depth - 1), from.after(from.depth - 1));
      } else {
        transaction.replaceWith(from.before(), from.after(), [state.schema.nodes['paragraph']!.create()]);
      }
      transaction.insert(previous.from, from.parent.content);
      dispatch(transaction.setSelection(TextSelection.create(transaction.doc, previous.from)).scrollIntoView());
    }
    return true;
  }

  static bool nestUnderPreviousList(EditorCore editor, EditorState state, Dispatch? dispatch) {
    final from = state.selection.resolvedFrom;
    final range = BlockMove.selectedRange(editor, state.selection) ?? (from.parent.type.name == 'detailsSummary' ? state.doc.resolve(from.before(-1)).blockRange(state.doc.resolve(from.after(-1))) : from.blockRange());
    final sibling = range != null && range.startIndex > 0 && !listTypes.contains(range.parent.type.name) && from.parent.type.spec.code != true ? range.parent.child(range.startIndex - 1) : null;
    if (range != null && sibling != null && (sibling.type.name == 'details' || listTypes.contains(sibling.type.name))) {
      if (dispatch == null) return true;
      final siblingPosition = range.start - sibling.nodeSize;
      if (sibling.type.name == 'details' && !editor.isToggleOpen(siblingPosition)) editor.toggleDetails?.call(siblingPosition);
      final last = sibling.lastChild!;
      final filler = sibling.type.name == 'details' && last.childCount == 1 && last.firstChild!.isTextblock && last.firstChild!.content.size == 0 ? last.firstChild!.nodeSize : 0;
      final transaction = state.transaction.delete(range.start, range.end).replaceWith(range.start - 2 - filler, range.start - 2, state.doc.slice(range.start, range.end).content);
      BlockMove.setMovedSelection(transaction, state.selection, -2 - filler);
      dispatch(BlockSelection.spansBlocks(state) ? transaction.setMeta(EditorMeta.selectBlock, true) : transaction);
      return true;
    }
    if (from.depth < 3 || !const {'listItem', 'taskItem'}.contains(from.node(-1).type.name) || from.index(-2) != 0 || from.index(-3) == 0) return false;
    final list = from.node(-2);
    final previous = from.node(-3).child(from.index(-3) - 1);
    final toggle = previous.type.name == 'details';
    if (!listTypes.contains(previous.type.name) && !toggle) return false;
    if (dispatch == null) return true;
    final item = from.node(-1);
    final last = previous.lastChild!;
    final lastPosition = from.before(-2) - 1 - last.nodeSize;
    final togglePosition = from.before(-2) - previous.nodeSize;
    if (toggle && !editor.isToggleOpen(togglePosition)) editor.toggleDetails?.call(togglePosition);
    final empty = toggle && last.childCount == 1 && last.firstChild!.isTextblock && last.firstChild!.content.size == 0;
    final moved = empty
        ? last.copy(Fragment.from(list.type.create(list.attrs, [item])))
        : last.lastChild!.type == list.type
        ? last.copy(last.content.replaceChild(last.childCount - 1, last.lastChild!.copy(last.lastChild!.content.addToEnd(item))))
        : last.copy(last.content.addToEnd(list.type.create(list.attrs, [item])));
    final transaction = list.childCount == 1 ? state.transaction.delete(from.before(-2), from.after(-2)) : state.transaction.delete(from.before(-1), from.after(-1));
    transaction.replaceWith(lastPosition, lastPosition + last.nodeSize, moved);
    final start = lastPosition + moved.nodeSize - 2 - item.nodeSize;
    dispatch(transaction.setSelection(TextSelection.create(transaction.doc, start + (from.pos - from.before(-1)))).scrollIntoView());
    return true;
  }

  static bool pullNextBlock(EditorCore editor, EditorState state, Dispatch? dispatch) {
    if (removeEmptyBlock(state, dispatch)) return true;
    final selection = state.selection;
    final from = selection.resolvedFrom;
    if (!selection.empty || !from.parent.isTextblock || from.parentOffset != from.parent.content.size) return false;
    var depth = from.depth;
    while (depth > 2 && const {'listItem', 'taskItem'}.contains(from.node(depth - 1).type.name) && from.index(depth - 1) == from.node(depth - 1).childCount - 1 && from.index(depth - 2) == from.node(depth - 2).childCount - 1) {
      depth -= 2;
    }
    final container = from.node(depth - 1);
    final leaving = depth > 1 && BlockMove.containerTypes.contains(container.type.name) && from.index(depth - 1) == container.childCount - 1;
    final summary = from.parent.type.name == 'detailsSummary';
    final open = summary && editor.isToggleOpen(from.before(-1));
    var after = open
        ? from.after() + 1
        : summary
            ? from.after(-1)
            : leaving
                ? from.after(container.type.name == 'callout' ? depth - 1 : depth - 2)
                : from.after(depth);
    final divider = !leaving && state.doc.nodeAt(after)?.type.name == 'horizontalRule';
    if (divider) after += state.doc.nodeAt(after)!.nodeSize;
    final next = state.doc.nodeAt(after);
    final transaction = state.transaction;
    final Node source;
    if (next != null && listTypes.contains(next.type.name) && next.firstChild!.firstChild!.isTextblock) {
      final item = next.firstChild!;
      source = item.firstChild!;
      final blocks = <Node>[];
      item.content.cut(source.nodeSize).addToEnd(next.copy(next.content.cut(item.nodeSize))).forEach((node, offset, index) {
        final last = blocks.isEmpty ? null : blocks.last;
        if (last?.type == node.type && listTypes.contains(node.type.name)) {
          blocks.last = last!.copy(last.content.append(node.content));
        } else if (node.childCount > 0 || !listTypes.contains(node.type.name)) {
          blocks.add(node);
        }
      });
      transaction.replaceWith(after, after + next.nodeSize, blocks);
    } else if ((next?.type.name == 'callout' || next?.type.name == 'blockquote') && next!.firstChild!.isTextblock && !next.firstChild!.type.spec.code) {
      source = next.firstChild!;
      transaction.delete(next.childCount == 1 ? after : after + 1, next.childCount == 1 ? after + next.nodeSize : after + 1 + source.nodeSize);
    } else if (next?.type.name == 'details') {
      source = next!.firstChild!;
      transaction.replaceWith(after, after + next.nodeSize, next.lastChild!.content);
    } else if ((leaving || divider || summary || depth < from.depth) && next != null && next.isTextblock && (!next.type.spec.code || (summary && !open))) {
      source = next;
      if (open && from.node(-1).lastChild!.childCount == 1) {
        transaction.replaceWith(after, after + next.nodeSize, state.schema.nodes['paragraph']!.create());
      } else {
        transaction.delete(after, after + next.nodeSize);
      }
    } else {
      return false;
    }
    if (dispatch != null) {
      final text = source.textBetween(0, source.content.size, null, '\n');
      transaction.insert(from.pos, !from.parent.type.spec.code ? source.content : text.isNotEmpty ? state.schema.text(text) : Fragment.empty);
      dispatch(transaction.setSelection(TextSelection.create(transaction.doc, from.pos)).scrollIntoView());
    }
    return true;
  }

  static String flattenTables(String html) {
    if (!html.toLowerCase().contains('<table')) return html;
    final document = html_parser.parse(html);
    for (final table in document.querySelectorAll('table')) {
      table.replaceWith(dom.DocumentFragment()
        ..nodes.addAll([
          for (final row in table.querySelectorAll('tr'))
            dom.Element.tag('p')..text = row.querySelectorAll('th, td').map((cell) => cell.text.trim()).join(' | '),
        ]));
    }
    return document.body?.innerHtml ?? html;
  }

  static final RegExp markdownPattern = RegExp(r'^(#{1,6} |[-*+] |\d+[.)] |> |```)|\*\*[^*\n]+\*\*|\[[^\]\n]+\]\([^)\s]+\)', multiLine: true);

  static bool pasteMarkdown(EditorCore editor, PasteEvent event, Slice slice) {
    final resolved = editor.state.selection.resolvedFrom;
    if (event.html.trim().isNotEmpty || !markdownPattern.hasMatch(event.text) || resolved.parent.type.spec.code || resolved.pos < titleSize(editor)) return false;
    final document = editor.createDocument(event.text, ContentFormat.markdown);
    if (document == null) return false;
    editor.dispatch(editor.state.transaction.replaceSelection(Slice.maxOpen(document.content)).scrollIntoView().setMeta(EditorMeta.paste, true).setMeta(EditorMeta.uiEvent, 'paste'));
    return true;
  }

  static final PluginKey behaviorKey = PluginKey('fotionBehavior');

  static FotionExtension extension({required List<FotionBlock> blocks, List<String> lockedNodes = const [], bool withTitle = false, bool trailingParagraph = true}) {
    return FotionExtension(
      name: BehaviorStorage.name,
      storage: (editor) => BehaviorStorage(blocks: blocks, lockedNodes: lockedNodes, withTitle: withTitle, trailingParagraph: trailingParagraph),
      keyboardShortcuts: (editor) => {'Mod-a': (state, dispatch, view) => selectAll(editor), 'Delete': (state, dispatch, view) => pullNextBlock(editor, state, dispatch), 'Backspace': (state, dispatch, view) => joinOutOfContainer(editor, state, dispatch), 'Mod-Backspace': (state, dispatch, view) => mergeIntoPrevious(state, dispatch, withTitle), 'Enter': (state, dispatch, view) => splitLikeNotion(state, dispatch, withTitle), 'Tab': (state, dispatch, view) => nestUnderPreviousList(editor, state, dispatch)},
      handlePaste: pasteMarkdown,
      transformPastedHtml: flattenTables,
      plugins: (editor) {
        final storage = BehaviorStorage.of(editor)!;
        final pinnedNames = storage.pinnedNames;
        return [
          Plugin(PluginSpec(
            key: behaviorKey,
            props: PluginProps(
              decorations: (state) {
                final position = emptyDocumentParagraph(state.doc, withTitle, pinnedNames);
                if (position == null) return DecorationSet.empty;
                final node = state.doc.nodeAt(position)!;
                return DecorationSet.create(state.doc, [
                  Decoration.node(position, position + node.nodeSize, key: 'empty-document', attributes: const {'class': 'votion-placeholder-visible'}),
                ]);
              },
            ),
            filterTransaction: (transaction, state) {
              if (!transaction.docChanged || transaction.getMeta(EditorMeta.allowLocked) == true || ChangeOrigin.isRemote(transaction)) return true;
              return !removesLockedNode(state.doc, transaction.doc, storage.lockedNodes);
            },
            appendTransaction: (transactions, oldState, newState) {
              if (!transactions.any((transaction) => transaction.docChanged) &&
                  !transactions.any((transaction) => transaction.getMeta(EditorMeta.init) == true)) {
                return null;
              }
              if (transactions.every((transaction) => transaction.getMeta(EditorMeta.pinned) == true)) return null;
              return applyPinnedBlocks(newState, blocks, withTitle, transactions);
            },
          )),
          Plugin(PluginSpec(
            appendTransaction: (transactions, oldState, newState) {
              if (!transactions.any((transaction) => transaction.docChanged && !ChangeOrigin.isRemote(transaction))) return null;
              final joins = adjacentListJoins(newState.doc, 0, []);
              if (joins.isEmpty) return null;
              final transaction = newState.transaction;
              for (final position in joins.reversed) {
                transaction.join(position);
              }
              return EditorMeta.inheritHistory(transaction, transactions);
            },
          )),
          Plugin(PluginSpec(
            appendTransaction: (transactions, oldState, newState) {
              final selection = newState.selection;
              if (!transactions.any((transaction) => transaction.selectionSet) || selection is! GapCursor) return null;
              final from = selection.resolvedFrom;
              if (from.nodeBefore?.type.spec.selectable != false && from.nodeAfter?.type.spec.selectable != false) return null;
              final target = Selection.findFrom(from, -1, true) ?? Selection.findFrom(from, 1, true);
              return target == null ? null : newState.transaction.setSelection(target);
            },
          )),
          Plugin(PluginSpec(
            appendTransaction: (transactions, oldState, newState) {
              if (!trailingParagraph ||
                  !transactions.any((transaction) => transaction.docChanged || transaction.getMeta(EditorMeta.init) == true)) {
                return null;
              }
              final last = newState.doc.lastChild;
              final paragraph = newState.schema.nodes['paragraph'];
              if (paragraph == null || (last != null && identical(last.type, paragraph))) return null;
              final count = newState.doc.childCount;
              if (!newState.doc.canReplaceWith(count, count, paragraph)) return null;
              return EditorMeta.inheritHistory(newState.transaction.insert(newState.doc.content.size, paragraph.create()), transactions);
            },
          )),
        ];
      },
    );
  }

  static final FotionExtension lockedDelete = FotionExtension(
    name: 'lockedDelete',
    priority: 1000,
    keyboardShortcuts: (editor) => {
      'Backspace': (state, dispatch, view) => deleteAroundLocked(editor),
      'Delete': (state, dispatch, view) => deleteAroundLocked(editor),
    },
  );
}
