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

  static bool pullListItem(EditorState state, Dispatch? dispatch) {
    final selection = state.selection;
    final from = selection.resolvedFrom;
    if (!selection.empty || !from.parent.isTextblock || from.parentOffset != from.parent.content.size) return false;
    final after = from.after();
    final list = state.doc.nodeAt(after);
    final item = list?.firstChild;
    if (list == null || !listTypes.contains(list.type.name) || item == null || item.childCount != 1 || !item.firstChild!.isTextblock) return false;
    if (dispatch != null) {
      final transaction = list.childCount == 1 ? state.transaction.delete(after, after + list.nodeSize) : state.transaction.delete(after + 1, after + 1 + item.nodeSize);
      transaction.insert(from.pos, item.firstChild!.content);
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
      keyboardShortcuts: (editor) => {'Mod-a': (state, dispatch, view) => selectAll(editor), 'Delete': (state, dispatch, view) => pullListItem(state, dispatch)},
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
