import '../input/keymap.dart';
import '../model/model.dart';
import '../transform/transform.dart';
import 'state.dart';

class GapCursor extends Selection {
  GapCursor(ResolvedPos position) : super(position, position);

  @override
  bool get visible => false;

  @override
  Selection map(Node document, Mappable mapping) {
    final position = document.resolve(mapping.map(head));
    return GapCursor.valid(position) ? GapCursor(position) : Selection.near(position);
  }

  @override
  Slice content() => Slice.empty;

  @override
  bool eq(Selection other) => other is GapCursor && other.head == head;

  @override
  Map<String, Object?> toJson() => {'type': 'gapcursor', 'pos': head};

  static GapCursor fromJson(Node document, Map<String, Object?> json) {
    final position = json['pos'];
    if (position is! num) throw RangeError('Invalid input for GapCursor.fromJSON');
    return GapCursor(document.resolve(position.toInt()));
  }

  static void register() {
    if (!Selection.classesById.containsKey('gapcursor')) Selection.jsonID('gapcursor', GapCursor.fromJson);
  }

  @override
  SelectionBookmark getBookmark() => GapBookmark(anchor);

  static bool valid(ResolvedPos position) {
    final parent = position.parent;
    if (parent.inlineContent || !closedBefore(position) || !closedAfter(position)) return false;
    final override = parent.type.spec.allowGapCursor;
    if (override != null) return override;
    final defaultType = parent.contentMatchAt(position.index()).defaultType;
    return defaultType != null && defaultType.isTextblock;
  }

  static ResolvedPos? findGapCursorFrom(ResolvedPos start, int direction, [bool mustMove = false]) {
    var resolved = start;
    var mustMoveNow = mustMove;
    search:
    for (;;) {
      if (!mustMoveNow && valid(resolved)) return resolved;
      var position = resolved.pos;
      Node? next;
      for (var depth = resolved.depth;; depth--) {
        final parent = resolved.node(depth);
        if (direction > 0 ? resolved.indexAfter(depth) < parent.childCount : resolved.index(depth) > 0) {
          next = parent.child(direction > 0 ? resolved.indexAfter(depth) : resolved.index(depth) - 1);
          break;
        } else if (depth == 0) {
          return null;
        }
        position += direction;
        final current = resolved.doc.resolve(position);
        if (valid(current)) return current;
      }
      for (;;) {
        final Node current = next!;
        final inside = direction > 0 ? current.firstChild : current.lastChild;
        if (inside == null) {
          if (current.isAtom && !current.isText && !NodeSelection.isSelectable(current)) {
            resolved = resolved.doc.resolve(position + current.nodeSize * direction);
            mustMoveNow = false;
            continue search;
          }
          break;
        }
        next = inside;
        position += direction;
        final candidate = resolved.doc.resolve(position);
        if (valid(candidate)) return candidate;
      }
      return null;
    }
  }

  static bool needsGap(NodeType type) {
    return type.isAtom || type.spec.isolating || type.spec.createGapCursor;
  }

  static bool closedBefore(ResolvedPos position) {
    for (var depth = position.depth; depth >= 0; depth--) {
      final index = position.index(depth);
      final parent = position.node(depth);
      if (index == 0) {
        if (parent.type.spec.isolating) return true;
        continue;
      }
      for (var before = parent.child(index - 1);; before = before.lastChild!) {
        if ((before.childCount == 0 && !before.inlineContent) || needsGap(before.type)) return true;
        if (before.inlineContent) return false;
      }
    }
    return true;
  }

  static bool closedAfter(ResolvedPos position) {
    for (var depth = position.depth; depth >= 0; depth--) {
      final index = position.indexAfter(depth);
      final parent = position.node(depth);
      if (index == parent.childCount) {
        if (parent.type.spec.isolating) return true;
        continue;
      }
      for (var after = parent.child(index);; after = after.firstChild!) {
        if ((after.childCount == 0 && !after.inlineContent) || needsGap(after.type)) return true;
        if (after.inlineContent) return false;
      }
    }
    return true;
  }
}

class GapBookmark implements SelectionBookmark {
  final int pos;

  GapBookmark(this.pos);

  @override
  SelectionBookmark map(Mappable mapping) => GapBookmark(mapping.map(pos));

  @override
  Selection resolve(Node document) {
    final position = document.resolve(pos);
    return GapCursor.valid(position) ? GapCursor(position) : Selection.near(position);
  }
}

class GapCursorPlugin {
  static Plugin plugin() {
    GapCursor.register();
    return Plugin(PluginSpec(
      props: PluginProps(
        decorations: (state) {
          final selection = state.selection;
          return selection is GapCursor ? selection.head : null;
        },
        createSelectionBetween: (view, resolvedAnchor, resolvedHead) {
          return resolvedAnchor.pos == resolvedHead.pos && GapCursor.valid(resolvedHead) ? GapCursor(resolvedHead) : null;
        },
        handleClick: handleClick,
        handleKeyDown: handleKeyDown,
        extra: {'handleBeforeInputComposition': insertCompositionContext},
      ),
    ));
  }

  static final KeyDownHandler handleKeyDown = Keymap.keydownHandler({
    'ArrowLeft': arrow('horiz', -1),
    'ArrowRight': arrow('horiz', 1),
    'ArrowUp': arrow('vert', -1),
    'ArrowDown': arrow('vert', 1),
  });

  static Command arrow(String axis, int direction) {
    final directionName = axis == 'vert' ? (direction > 0 ? 'down' : 'up') : (direction > 0 ? 'right' : 'left');
    return (state, dispatch, view) {
      final selection = state.selection;
      var start = direction > 0 ? selection.resolvedTo : selection.resolvedFrom;
      var mustMove = selection.empty;
      if (selection is TextSelection) {
        if (view == null || !view.endOfTextblock(directionName) || start.depth == 0) return false;
        mustMove = false;
        start = state.doc.resolve(direction > 0 ? start.after() : start.before());
      }
      final found = GapCursor.findGapCursorFrom(start, direction, mustMove);
      if (found == null) return false;
      if (dispatch != null) dispatch(state.transaction.setSelection(GapCursor(found)));
      return true;
    };
  }

  static bool handleClick(EditorViewInterface view, int position) {
    if (!view.editable) return false;
    final resolved = view.state.doc.resolve(position);
    if (!GapCursor.valid(resolved)) return false;
    view.dispatch(view.state.transaction.setSelection(GapCursor(resolved)));
    return true;
  }

  static bool insertCompositionContext(EditorViewInterface view) {
    final selection = view.state.selection;
    if (selection is! GapCursor) return false;
    final resolvedFrom = selection.resolvedFrom;
    final insert = resolvedFrom.parent.contentMatchAt(resolvedFrom.index()).findWrapping(view.state.schema.nodes['text']!);
    if (insert == null) return false;
    var fragment = Fragment.empty;
    for (var index = insert.length - 1; index >= 0; index--) {
      fragment = Fragment.from(insert[index].createAndFill(null, fragment));
    }
    final transaction = view.state.transaction.replace(resolvedFrom.pos, resolvedFrom.pos, Slice(fragment, 0, 0));
    transaction.setSelection(Selection.near(transaction.doc.resolve(resolvedFrom.pos + 1)));
    view.dispatch(transaction);
    return false;
  }
}
