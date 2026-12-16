import '../commands/commands.dart';
import '../commands/list.dart';
import '../input/rules.dart';
import '../model/model.dart';
import '../state/state.dart';
import '../theme/colors.dart';
import '../transform/transform.dart';
import '../extensions/block_move.dart';
import 'editor.dart';
import 'origin.dart';

class ParentNode {
  final Node node;
  final int position;
  final int start;
  final int depth;

  const ParentNode(this.node, this.position, this.start, this.depth);

  static ParentNode? closest(ResolvedPos resolved, bool Function(Node node) predicate) {
    for (var depth = resolved.depth; depth > 0; depth--) {
      final node = resolved.node(depth);
      if (predicate(node)) return ParentNode(node, resolved.before(depth), resolved.start(depth), depth);
    }
    return null;
  }
}

class MarkRange {
  static ({int from, int to})? find(ResolvedPos resolved, MarkType type, [Attrs? attributes]) {
    final parent = resolved.parent;
    var start = parent.childAfter(resolved.parentOffset);
    if (start.node == null || !start.node!.marks.any((mark) => identical(mark.type, type))) {
      start = parent.childBefore(resolved.parentOffset);
    }
    final startNode = start.node;
    if (startNode == null || !startNode.marks.any((mark) => identical(mark.type, type))) return null;
    final attrs = attributes ?? startNode.marks.firstWhere((mark) => identical(mark.type, type)).attrs;
    bool hasMark(Node node) => node.marks.any((mark) => identical(mark.type, type) && attrs.entries.every((entry) => mark.attrs[entry.key] == entry.value));
    if (!hasMark(startNode)) return null;
    var startIndex = start.index;
    var startPosition = resolved.start() + start.offset;
    var endIndex = startIndex + 1;
    var endPosition = startPosition + startNode.nodeSize;
    while (startIndex > 0 && hasMark(parent.child(startIndex - 1))) {
      startIndex -= 1;
      startPosition -= parent.child(startIndex).nodeSize;
    }
    while (endIndex < parent.childCount && hasMark(parent.child(endIndex))) {
      endPosition += parent.child(endIndex).nodeSize;
      endIndex += 1;
    }
    return (from: startPosition, to: endPosition);
  }
}

class CommandChain {
  final EditorCore editor;
  final bool dryRun;
  late final Transaction transaction;
  final List<bool> results = [];

  CommandChain(this.editor, {this.dryRun = false}) {
    transaction = editor.state.transaction;
  }

  Schema get schema => editor.schema;

  Node get doc => transaction.doc;

  Selection get selection => transaction.selection;

  CommandChain add(bool result) {
    results.add(result);
    return this;
  }

  bool run() {
    final success = results.every((result) => result);
    if (!dryRun && transaction.before.eq(editor.state.doc) && (success || transaction.docChanged || transaction.selectionSet)) editor.dispatch(transaction);
    return success;
  }

  CommandChain toggleNode(String name, String toggleName, [Attrs attributes = const {}]) {
    final active = editor.isActive(name, attributes);
    final current = selection;
    final copied = current.resolvedAnchor.sameParent(current.resolvedHead) ? current.resolvedAnchor.parent.attrs : const <String, Object?>{};
    if (active) return setNode(toggleName, copied);
    return setNode(name, {...copied, ...attributes});
  }

  CommandChain toggleWrap(String name, [Attrs? attributes]) {
    if (editor.isActive(name, attributes ?? const {})) return lift();
    return wrapIn(name, attributes);
  }

  CommandChain setHardBreak() {
    if (canApply(Commands.exitCode)) return pm(Commands.exitCode);
    final current = selection;
    if (current.resolvedFrom.parent.type.spec.isolating) return add(false);
    final marks = transaction.storedMarks ?? (current.resolvedTo.parentOffset > 0 ? current.resolvedFrom.marks() : null);
    insertContent({'type': 'hardBreak'});
    if (marks != null) transaction.ensureMarks(marks);
    transaction.scrollIntoView();
    return this;
  }

  CommandChain unsetDetails() {
    final details = ParentNode.closest(selection.resolvedFrom, (node) => node.type.name == 'details');
    if (details == null || details.node.childCount < 2) return add(false);
    final summary = details.node.child(0);
    final content = details.node.child(1);
    final from = details.position;
    final merged = <Node>[schema.nodeType('paragraph').create(null, summary.content), ...content.children];
    insertContentAt((from: from, to: from + details.node.nodeSize), merged);
    return setTextSelection(from + 1);
  }

  CommandChain focus() {
    if (!dryRun) editor.focused = true;
    transaction.scrollIntoView();
    return add(true);
  }

  CommandChain command(bool Function(Transaction transaction) callback) => add(callback(transaction));

  CommandChain setMeta(String key, Object? value) {
    transaction.setMeta(key, value);
    return add(true);
  }

  EditorState scratchState() {
    return EditorState.create(EditorStateConfig(doc: transaction.doc, selection: transaction.selection, storedMarks: transaction.storedMarks));
  }

  bool applyCommand(Command command, {bool useEditorState = false}) {
    final source = useEditorState && transaction.steps.isEmpty ? editor.state : scratchState();
    Transaction? produced;
    final result = command(source, (inner) => produced = inner, editor);
    final inner = produced;
    if (!result || inner == null) return result;
    for (final step in inner.steps) {
      transaction.step(step);
    }
    if (inner.selectionSet) transaction.setSelection(inner.selection.getBookmark().resolve(transaction.doc));
    if (inner.storedMarksSet) transaction.setStoredMarks(inner.storedMarks);
    inner.meta.forEach(transaction.setMeta);
    if (inner.scrolledIntoView) transaction.scrollIntoView();
    return true;
  }

  bool canApply(Command command) => command(scratchState(), null, editor);

  CommandChain pm(Command command, {bool useEditorState = false}) => add(applyCommand(command, useEditorState: useEditorState));

  CommandChain undo() => add(dryRun ? canApply(editor.history.undo) : applyCommand(editor.history.undo, useEditorState: true));

  CommandChain redo() => add(dryRun ? canApply(editor.history.redo) : applyCommand(editor.history.redo, useEditorState: true));

  CommandChain undoInputRule() => add(applyCommand(InputRules.undoInputRule, useEditorState: true));

  CommandChain selectAll() {
    transaction.setSelection(AllSelection(transaction.doc));
    return add(true);
  }

  CommandChain deleteSelection() {
    if (transaction.selection.empty) return add(false);
    transaction.deleteSelection();
    return add(true);
  }

  CommandChain clearNodes() {
    final startMapsLength = transaction.mapping.maps.length;
    for (final range in selection.ranges) {
      final from = range.resolvedFrom.pos;
      final to = range.resolvedTo.pos;
      final depthMapping = transaction.mapping.slice(startMapsLength);
      var maxSweeps = 1;
      transaction.doc.nodesBetween(depthMapping.map(from), depthMapping.map(to), (node, position, parent, index) {
        final depth = transaction.doc.resolve(position).depth + 1;
        if (depth > maxSweeps) maxSweeps = depth;
        return null;
      });
      for (var sweep = 0; sweep < maxSweeps; sweep++) {
        final documentBefore = transaction.doc;
        final sweepMapsLength = transaction.mapping.maps.length;
        final rangeMapping = transaction.mapping.slice(startMapsLength);
        var cachedMapsLength = sweepMapsLength;
        var sweepMapping = transaction.mapping.slice(sweepMapsLength);
        documentBefore.nodesBetween(rangeMapping.map(from), rangeMapping.map(to), (node, position, parent, index) {
          if (node.type.isText) return null;
          if (transaction.mapping.maps.length != cachedMapsLength) {
            cachedMapsLength = transaction.mapping.maps.length;
            sweepMapping = transaction.mapping.slice(sweepMapsLength);
          }
          final mappedFrom = transaction.doc.resolve(sweepMapping.map(position));
          final mappedTo = transaction.doc.resolve(sweepMapping.map(position + node.nodeSize));
          final nodeRange = mappedFrom.blockRange(mappedTo);
          if (nodeRange == null) return null;
          final target = Structure.liftTarget(nodeRange);
          if (node.type.isTextblock) {
            final defaultType = mappedFrom.parent.contentMatchAt(mappedFrom.index()).defaultType;
            final current = transaction.doc.nodeAt(nodeRange.start);
            if (defaultType != null && current != null && !current.hasMarkup(defaultType) && defaultType.validContent(current.content)) {
              transaction.setNodeMarkup(nodeRange.start, defaultType);
            }
          }
          if (target != null) transaction.lift(nodeRange, target);
          return null;
        });
        if (transaction.doc.eq(documentBefore)) break;
      }
    }
    return add(true);
  }

  CommandChain setNode(String name, [Attrs attributes = const {}]) {
    final type = schema.nodeType(name);
    if (!type.isTextblock) return add(false);
    final current = selection;
    final copied = current.resolvedAnchor.sameParent(current.resolvedHead) ? current.resolvedAnchor.parent.attrs : const <String, Object?>{};
    final attrs = {...copied, ...attributes};
    if (!canApply(Commands.setBlockType(type, attrs))) clearNodes();
    return add(applyCommand(Commands.setBlockType(type, attrs)));
  }

  CommandChain setParagraph() => setNode('paragraph');

  CommandChain setHeading(int level) => setNode('heading', {'level': level});

  CommandChain setCodeBlock([Attrs attributes = const {}]) => setNode('codeBlock', attributes);

  CommandChain wrapIn(String name, [Attrs? attributes]) => add(applyCommand(Commands.wrapIn(schema.nodeType(name), attributes)));

  CommandChain setBlockquote() => wrapIn('blockquote');

  CommandChain liftListItem(String item) => add(applyCommand(ListCommands.liftListItem(schema.nodeType(item))));

  CommandChain sinkListItem(String item) => add(applyCommand(ListCommands.sinkListItem(schema.nodeType(item))));

  CommandChain lift() => add(applyCommand(Commands.lift));

  bool isList(Node node) => node.type.isInGroup('list');

  void joinListBackwards(NodeType listType) {
    final list = ParentNode.closest(transaction.selection.resolvedFrom, (node) => identical(node.type, listType));
    if (list == null) return;
    final nodeBefore = transaction.doc.resolve(list.position).nodeBefore;
    if (nodeBefore == null || !identical(nodeBefore.type, list.node.type) || !Structure.canJoin(transaction.doc, list.position)) return;
    if (list.node.attrs['type'] != nodeBefore.attrs['type']) return;
    transaction.join(list.position);
  }

  void joinListForwards(NodeType listType) {
    final list = ParentNode.closest(transaction.selection.resolvedFrom, (node) => identical(node.type, listType));
    if (list == null) return;
    final after = list.position + list.node.nodeSize;
    final nodeAfter = transaction.doc.resolve(after).nodeAfter;
    if (nodeAfter == null || !identical(nodeAfter.type, list.node.type) || !Structure.canJoin(transaction.doc, after)) return;
    if (list.node.attrs['type'] != nodeAfter.attrs['type']) return;
    transaction.join(after);
  }

  CommandChain toggleList(String listName, String itemName) {
    final listType = schema.nodeType(listName);
    final itemType = schema.nodeType(itemName);
    final current = selection;
    final range = current.resolvedFrom.blockRange(current.resolvedTo);
    if (range == null) return add(false);
    final parentList = ParentNode.closest(current.resolvedFrom, isList);
    if (parentList != null && range.depth >= 1 && range.depth - parentList.depth <= 1) {
      if (identical(parentList.node.type, listType)) return liftListItem(itemName);
      if (listType.validContent(parentList.node.content)) {
        transaction.setNodeMarkup(parentList.position, listType);
        joinListBackwards(listType);
        joinListForwards(listType);
        return add(true);
      }
      final converted = [
        for (final item in parentList.node.children)
          itemType.createAndFill(identical(item.type, itemType) ? item.attrs : null, item.content) ?? itemType.createAndFill()!,
      ];
      final list = listType.createAndFill(null, converted);
      if (list == null) return add(false);
      final anchor = current.anchor;
      final head = current.head;
      transaction.replaceWith(parentList.position, parentList.position + parentList.node.nodeSize, list);
      final size = transaction.doc.content.size;
      transaction.setSelection(TextSelection.between(transaction.doc.resolve(anchor.clamp(0, size)), transaction.doc.resolve(head.clamp(0, size))));
      return add(true);
    }
    if (!canApply(ListCommands.wrapInList(listType))) clearNodes();
    final wrapped = applyCommand(ListCommands.wrapInList(listType));
    if (wrapped) {
      joinListBackwards(listType);
      joinListForwards(listType);
    }
    return add(wrapped);
  }

  CommandChain toggleBulletList() => toggleList('bulletList', 'listItem');

  CommandChain toggleOrderedList() => toggleList('orderedList', 'listItem');

  CommandChain toggleTaskList() => toggleList('taskList', 'taskItem');

  CommandChain setDetails() {
    final current = selection;
    final range = current.resolvedFrom.blockRange(current.resolvedTo);
    if (range == null) return add(false);
    final slice = transaction.doc.slice(range.start, range.end);
    final contentType = schema.nodes['detailsContent'];
    if (contentType == null || contentType.contentMatch.matchFragment(slice.content) == null) return add(false);
    final block = range.endIndex - range.startIndex == 1 ? range.parent.child(range.startIndex) : null;
    final summaryType = schema.nodeType('detailsSummary');
    final asTitle = block != null && block.isTextblock && block.content.size > 0 && summaryType.validContent(block.content);
    final details = schema.nodeType('details').create(null, [
      asTitle ? summaryType.create(null, block.content) : summaryType.create(),
      asTitle ? contentType.create(null, [schema.nodeType('paragraph').create()]) : contentType.create(null, slice.content),
    ]);
    insertContentAt((from: range.start, to: range.end), details);
    transaction.setMeta(EditorMeta.openToggle, true);
    return setTextSelection(range.start + 2 + (asTitle ? block.content.size : 0));
  }

  CommandChain setHorizontalRule() {
    final current = selection;
    if (current is NodeSelection) {
      insertContentAt((from: current.to, to: current.to), {'type': 'horizontalRule'});
    } else {
      insertContent({'type': 'horizontalRule'});
    }
    final resolvedTo = transaction.selection.resolvedTo;
    final after = resolvedTo.nodeAfter;
    if (after != null) {
      if (after.isTextblock) {
        transaction.setSelection(TextSelection.create(transaction.doc, resolvedTo.pos + 1));
      } else if (after.isBlock) {
        transaction.setSelection(NodeSelection.create(transaction.doc, resolvedTo.pos));
      } else {
        transaction.setSelection(TextSelection.create(transaction.doc, resolvedTo.pos));
      }
    } else {
      final positionAfter = resolvedTo.end();
      final node = resolvedTo.parent.type.contentMatch.defaultType?.create();
      if (node != null) {
        transaction.insert(positionAfter, node);
        transaction.setSelection(TextSelection.create(transaction.doc, positionAfter + 1));
      }
    }
    transaction.scrollIntoView();
    return add(true);
  }

  Fragment contentToFragment(Object content) {
    if (content is Node) return Fragment.from(content);
    if (content is Fragment) return content;
    if (content is List<Node>) return Fragment.from(content);
    if (content is Map) return Fragment.from(schema.nodeFromJson(content.cast<String, Object?>()));
    if (content is List) {
      return Fragment.fromArray([for (final item in content) item is Node ? item : schema.nodeFromJson((item as Map).cast<String, Object?>())]);
    }
    final text = content.toString();
    if (!text.contains('<')) return text.isEmpty ? Fragment.empty : Fragment.from(schema.text(text));
    final parsed = editor.htmlParser.parseFragment(text);
    if (parsed.childCount == 1 && parsed.firstChild!.type.name == 'paragraph' && !text.contains('<p')) return parsed.firstChild!.content;
    return parsed;
  }

  CommandChain insertContent(Object content, {bool updateSelection = true}) {
    return insertContentAt((from: selection.from, to: selection.to), content, updateSelection: updateSelection);
  }

  CommandChain insertContentAt(Object position, Object content, {bool updateSelection = true}) {
    final Fragment fragment;
    try {
      fragment = contentToFragment(content);
      for (final node in fragment.content) {
        node.check();
      }
    } catch (error) {
      editor.reportContentError(error);
      return add(false);
    }
    var from = position is int ? position : (position as ({int from, int to})).from;
    var to = position is int ? position : (position as ({int from, int to})).to;
    var onlyText = true;
    var onlyBlocks = true;
    for (final node in fragment.content) {
      onlyText = onlyText && node.isText && node.marks.isEmpty;
      onlyBlocks = onlyBlocks && node.isBlock;
    }
    if (fragment.childCount == 0) onlyBlocks = false;
    if (from == to && onlyBlocks) {
      final parent = transaction.doc.resolve(from).parent;
      if (parent.isTextblock && !parent.type.spec.code && parent.childCount == 0) {
        from -= 1;
        to += 1;
      }
    }
    if (onlyText) {
      transaction.insertText(fragment.content.map((node) => node.text ?? '').join(), from, to);
    } else {
      final resolvedFrom = transaction.doc.resolve(from);
      final fromNode = resolvedFrom.node();
      final atStart = resolvedFrom.parentOffset == 0;
      final textual = fromNode.isText || fromNode.isTextblock;
      if (atStart && textual && fromNode.content.size > 0 && onlyBlocks) from = from - 1 < 0 ? 0 : from - 1;
      transaction.replaceWith(from, to, fragment);
    }
    if (updateSelection) Selection.selectionToInsertionEnd(transaction, transaction.steps.length - 1, -1);
    return add(true);
  }

  CommandChain deleteRange(int from, int to) {
    transaction.delete(from, to);
    return add(true);
  }

  CommandChain setTextSelection(int from, [int? to]) {
    final document = transaction.doc;
    final minimum = Selection.atStart(document).from;
    final maximum = Selection.atEnd(document).to;
    final start = from.clamp(minimum, maximum);
    final end = (to ?? from).clamp(minimum, maximum);
    transaction.setSelection(TextSelection.create(document, start, end));
    return add(true);
  }

  CommandChain setNodeSelection(int position) {
    final document = transaction.doc;
    transaction.setSelection(NodeSelection.create(document, position.clamp(0, document.content.size)));
    return add(true);
  }

  CommandChain extendMarkRange(String name, [Attrs? attributes]) {
    final type = schema.marks[name];
    if (type == null) return add(false);
    final resolved = transaction.selection.resolvedFrom;
    final range = MarkRange.find(resolved, type, attributes);
    if (range != null) transaction.setSelection(TextSelection.create(transaction.doc, range.from, range.to));
    return add(true);
  }

  Attrs markAttributes(MarkType type) {
    final current = transaction.selection;
    final marks = <Mark>[...?transaction.storedMarks, ...current.resolvedHead.marks()];
    for (final mark in marks) {
      if (identical(mark.type, type)) return mark.attrs;
    }
    return const {};
  }

  CommandChain setMark(String name, [Attrs attributes = const {}]) {
    final type = schema.marks[name];
    if (type == null) return add(false);
    final current = transaction.selection;
    if (current.empty) {
      transaction.addStoredMark(type.create({...markAttributes(type), ...attributes}));
      return add(true);
    }
    final document = transaction.doc;
    for (final range in current.ranges) {
      final from = range.resolvedFrom.pos;
      final to = range.resolvedTo.pos;
      document.nodesBetween(from, to, (node, position, parent, index) {
        final trimmedFrom = position > from ? position : from;
        final trimmedTo = position + node.nodeSize < to ? position + node.nodeSize : to;
        final existing = node.marks.where((mark) => identical(mark.type, type)).toList();
        if (existing.isNotEmpty) {
          for (final mark in existing) {
            transaction.addMark(trimmedFrom, trimmedTo, type.create({...mark.attrs, ...attributes}));
          }
        } else {
          transaction.addMark(trimmedFrom, trimmedTo, type.create(attributes));
        }
        return null;
      });
    }
    return add(true);
  }

  CommandChain unsetMark(String name, {bool extendEmptyMarkRange = false}) {
    final type = schema.marks[name];
    if (type == null) return add(false);
    final current = transaction.selection;
    if (current.empty && extendEmptyMarkRange) {
      var from = current.from;
      var to = current.to;
      Attrs? attributes;
      for (final mark in current.resolvedFrom.marks()) {
        if (identical(mark.type, type)) attributes = mark.attrs;
      }
      final range = MarkRange.find(current.resolvedFrom, type, attributes);
      if (range != null) {
        from = range.from;
        to = range.to;
      }
      transaction.removeMark(from, to, type);
    } else {
      for (final range in current.ranges) {
        transaction.removeMark(range.resolvedFrom.pos, range.resolvedTo.pos, type);
      }
    }
    transaction.removeStoredMark(type);
    return add(true);
  }

  CommandChain toggleMark(String name, [Attrs attributes = const {}, bool extendEmptyMarkRange = false]) {
    final type = schema.marks[name];
    if (type == null) return add(false);
    final active = editor.isMarkActive(type, attributes);
    return active ? unsetMark(name, extendEmptyMarkRange: extendEmptyMarkRange) : setMark(name, attributes);
  }

  CommandChain setLink(String href, {String? title}) {
    if (href.trim().toLowerCase().startsWith('javascript:')) return add(false);
    setMark('link', {'href': href, 'title': title});
    transaction.setMeta('preventAutolink', true);
    return this;
  }

  CommandChain unsetLink() {
    unsetMark('link', extendEmptyMarkRange: true);
    transaction.setMeta('preventAutolink', true);
    return this;
  }

  CommandChain setTextColor(ColorToken color) => color == ColorToken.defaultColor ? unsetMark('textColor') : setMark('textColor', {'color': color.value});

  CommandChain unsetTextColor() => unsetMark('textColor');

  CommandChain setHighlight(ColorToken color) => color == ColorToken.defaultColor ? unsetMark('highlight') : setMark('highlight', {'color': color.value});

  CommandChain unsetHighlight() => unsetMark('highlight');

  CommandChain moveBlockUp() => add(BlockMove.move(editor, transaction, MoveDirection.up));

  CommandChain moveBlockDown() => add(BlockMove.move(editor, transaction, MoveDirection.down));

  CommandChain duplicateBlock() => add(BlockMove.duplicate(editor, transaction));

  CommandChain deleteBlock() => add(BlockMove.delete(editor, transaction));

  CommandChain setVideo(Attrs attributes) => insertContent({'type': 'video', 'attrs': attributes});
}
