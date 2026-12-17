import 'dart:math';

import '../commands/commands.dart';
import '../core/chain.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../input/rules.dart';
import '../model/model.dart';
import '../state/state.dart';
import 'behavior.dart';
import 'block_selection.dart';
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
      return blockquote == null ? const [] : [EditorRules.wrapping(RegExp(r'^\s*["|]\s$'), blockquote)];
    },
  );
}

class TurnIntoShortcut {
  static Command turnInto(EditorCore editor, String name, CommandChain Function(CommandChain chain) build, [Attrs attributes = const {}]) {
    return (state, dispatch, view) {
      final blocks = BlockSelection.selectedBlocks(state);
      if (blocks.isNotEmpty) {
        if (dispatch == null) return true;
        var chain = editor.chain();
        for (final block in blocks.reversed) {
          if (block.node.isTextblock || block.node.firstChild?.isTextblock == true) {
            chain = chain.setTextSelection(block.node.isTextblock ? block.position + 1 : block.position + 2);
            chain = build((block.node.type.name == 'details' ? chain.unsetDetails() : chain).clearNodes());
          }
        }
        chain.command((transaction) {
          final start = transaction.mapping.map(blocks.first.position, -1);
          final end = transaction.mapping.map(blocks.last.position + blocks.last.node.nodeSize, 1);
          final single = state.selection is NodeSelection ? start + (Behavior.listTypes.contains(transaction.doc.nodeAt(start)!.type.name) ? 1 : 0) : null;
          transaction.setSelection(single == null ? TextSelection.between(transaction.doc.resolve(start), transaction.doc.resolve(end)) : NodeSelection.create(transaction.doc, single)).setMeta(EditorMeta.selectBlock, true);
          return true;
        }).run();
        return true;
      }
      if (name.isNotEmpty && editor.isActive(name, attributes)) return true;
      final from = state.selection.resolvedFrom;
      final chain = dispatch == null ? editor.can() : editor.chain();
      build((from.parent.type.name == 'detailsSummary' ? chain.unsetDetails() : chain).clearNodes()).command((transaction) {
        final resolved = transaction.selection.resolvedFrom;
        transaction.setSelection(TextSelection.create(transaction.doc, min(resolved.start() + from.parentOffset, resolved.end())));
        return true;
      }).run();
      return true;
    };
  }

  static Command toggleToList(EditorCore editor, String type, Command fallback) {
    return (state, dispatch, view) {
      final from = state.selection.resolvedFrom;
      if (from.parent.type.name != 'detailsSummary' || BlockSelection.spansBlocks(state)) return fallback(state, dispatch, view);
      final schema = state.schema;
      final body = from.node(from.depth - 1).lastChild!;
      final children = body.childCount > 1 || !body.firstChild!.isTextblock || body.firstChild!.content.size > 0 ? body.content : Fragment.empty;
      final item = schema.nodes[type == 'taskList' ? 'taskItem' : 'listItem']!.create(null, Fragment.from(schema.nodes['paragraph']!.create(null, from.parent.content)).append(children));
      if (dispatch != null) {
        final transaction = state.transaction.replaceWith(from.before(from.depth - 1), from.after(from.depth - 1), schema.nodes[type]!.create(null, [item]));
        dispatch(transaction.setSelection(TextSelection.create(transaction.doc, from.pos + 1)).scrollIntoView());
      }
      return true;
    };
  }

  static Transaction? turnListItem(EditorCore editor, EditorState state, RegExpMatch match, int start, int end) {
    final from = state.doc.resolve(start);
    final marker = match.group(1) ?? match.group(2)!;
    final list = from.depth > 2 && from.index(from.depth - 1) == 0 ? from.node(from.depth - 2).type.name : '';
    final target = marker.startsWith('#')
        ? 'heading'
        : RegExp(r'^[-+*]$').hasMatch(marker)
            ? 'bulletList'
            : RegExp(r'^\d').hasMatch(marker)
                ? 'orderedList'
                : marker == '```'
                    ? 'codeBlock'
                    : const ['---', '—-'].contains(marker)
                        ? 'horizontalRule'
                        : marker == '>'
                        ? 'details'
                        : 'blockquote';
    final toggle = target == 'details' && from.parent.type.name == 'paragraph';
    if (!toggle && (!const {'bulletList', 'orderedList', 'taskList'}.contains(list) || list == target)) return null;
    final chain = CommandChain(editor, dryRun: true);
    chain.transaction.delete(start, end);
    chain.clearNodes();
    if (target == 'heading') {
      chain.setNode('heading', {'level': marker.length});
    } else if (target == 'bulletList') {
      chain.toggleBulletList();
    } else if (target == 'orderedList') {
      chain.toggleOrderedList();
      final ordered = ParentNode.closest(chain.selection.resolvedFrom, (node) => node.type.name == 'orderedList');
      if (ordered != null) chain.transaction.setNodeMarkup(ordered.position, null, {...ordered.node.attrs, 'start': int.parse(RegExp(r'\d+').stringMatch(marker)!)});
    } else if (target == 'codeBlock') {
      chain.setCodeBlock();
    } else if (target == 'horizontalRule') {
      final position = chain.selection.resolvedFrom.before();
      chain.transaction.replaceWith(position, chain.selection.resolvedFrom.after(), [state.schema.nodes['horizontalRule']!.create(), state.schema.nodes['paragraph']!.create()]);
      chain.transaction.setSelection(TextSelection.create(chain.transaction.doc, position + 2));
    } else if (target == 'details') {
      chain.setDetails();
      chain.transaction.setSelection(TextSelection.create(chain.transaction.doc, chain.selection.resolvedFrom.start()));
    } else {
      chain.wrapIn('blockquote');
    }
    return chain.results.every((result) => result) ? chain.transaction : null;
  }

  static final FotionExtension extension = FotionExtension(
    name: 'turnIntoShortcut',
    priority: 200,
    inputRules: (editor) => [
      EditorRules.textblock(RegExp(r'^```$'), editor.schema.nodes['codeBlock']!, (match) => {}),
      InputRule(RegExp(r'^(?:(#{1,3}|[-+*]|\d+[.)]|>|"|\|)\s|(```|---|—-))$'), (state, match, start, end, text) => turnListItem(editor, state, match, start, end), inCodeMark: false),
    ],
    keyboardShortcuts: (editor) => {
      'Mod-Alt-0': turnInto(editor, '', (chain) => chain.setParagraph()),
      for (var level = 1; level <= 3; level++) 'Mod-Alt-$level': turnInto(editor, 'heading', (chain) => chain.setHeading(level), {'level': level}),
      'Mod-Alt-4': toggleToList(editor, 'taskList', turnInto(editor, 'taskList', (chain) => chain.toggleTaskList())),
      'Mod-Alt-5': toggleToList(editor, 'bulletList', turnInto(editor, 'bulletList', (chain) => chain.toggleBulletList())),
      'Mod-Alt-6': toggleToList(editor, 'orderedList', turnInto(editor, 'orderedList', (chain) => chain.toggleOrderedList())),
      'Mod-Alt-7': turnInto(editor, 'details', (chain) => chain.setDetails()),
      'Mod-Alt-8': turnInto(editor, 'codeBlock', (chain) => chain.setCodeBlock()),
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
      InputRule.text(RegExp(r'>=$'), '≥'),
      InputRule.text(RegExp(r'<=$'), '≤'),
      InputRule.text(RegExp(r'←>$'), '↔'),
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
    final selection = state.selection;
    final items = <(Node, int)>[];
    state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
      if (node.type.name == 'taskItem' && position + node.firstChild!.nodeSize >= selection.from) items.add((node, position));
      return true;
    });
    if (items.length > 1 || (items.length == 1 && !selection.empty)) {
      final checked = items.first.$1.attrs['checked'] != true;
      final transaction = state.transaction;
      for (final (node, position) in items) {
        transaction.setNodeMarkup(position, null, {...node.attrs, 'checked': checked});
      }
      if (selection is NodeSelection) transaction.setSelection(NodeSelection.create(transaction.doc, selection.from));
      if (dispatch != null) dispatch(transaction);
      return true;
    }
    for (var depth = from.depth; depth > 0; depth--) {
      final node = from.node(depth);
      if (node.type.name == 'taskItem') {
        if (dispatch != null) dispatch(state.transaction.setNodeMarkup(from.before(depth), null, {...node.attrs, 'checked': node.attrs['checked'] != true}));
        return true;
      }
    }
    return true;
  }

  static bool toggleAll(EditorCore editor, EditorState state, Dispatch? dispatch) {
    final toggleDetails = editor.toggleDetails;
    final positions = <int>[];
    state.doc.descendants((node, position, parent, index) {
      if (node.type.name == 'details') positions.add(position);
      return true;
    });
    if (toggleDetails == null || positions.isEmpty) return false;
    final open = positions.any((position) => !editor.isToggleOpen(position));
    if (dispatch != null) {
      for (final position in positions.where((position) => editor.isToggleOpen(position) != open)) {
        toggleDetails(position);
      }
    }
    return true;
  }

  static final FotionExtension extension = FotionExtension(
    name: 'toggleShortcut',
    priority: 200,
    keyboardShortcuts: (editor) => {
      'Mod-Enter': (state, dispatch, view) => toggle(editor, state, dispatch),
      'Mod-Alt-t': (state, dispatch, view) => toggleAll(editor, state, dispatch),
    },
  );
}
