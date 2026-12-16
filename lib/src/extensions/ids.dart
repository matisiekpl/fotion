import 'package:uuid/uuid.dart';

import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';

class BlockIds {
  static const Uuid generator = Uuid();

  static const List<String> coreTypes = [
    'paragraph',
    'heading',
    'blockquote',
    'bulletList',
    'orderedList',
    'listItem',
    'taskList',
    'taskItem',
    'codeBlock',
    'horizontalRule',
    'image',
    'youtube',
    'video',
    'details',
  ];

  static String generate() => generator.v4();

  static List<({int from, int to})> changedRanges(Node oldDocument, List<Transaction> transactions) {
    final transform = Transform(oldDocument);
    for (final transaction in transactions) {
      for (final step in transaction.steps) {
        transform.maybeStep(step);
      }
    }
    final ranges = <({int from, int to})>[];
    final mapping = transform.mapping;
    for (var index = 0; index < mapping.maps.length; index++) {
      final stepMap = mapping.maps[index];
      final found = <(int, int)>[];
      if (stepMap.ranges.isEmpty) {
        final step = transform.steps[index];
        if (step is AddMarkStep) found.add((step.from, step.to));
        if (step is RemoveMarkStep) found.add((step.from, step.to));
      } else {
        stepMap.forEach((oldStart, oldEnd, newStart, newEnd) => found.add((oldStart, oldEnd)));
      }
      final rest = mapping.slice(index);
      for (final (from, to) in found) {
        ranges.add((from: rest.map(from, -1), to: rest.map(to)));
      }
    }
    return ranges;
  }

  static Transaction? assign(List<Transaction> transactions, EditorState oldState, EditorState newState, Set<String> types, EditorCore editor) {
    final initializing = transactions.any((transaction) => transaction.getMeta(EditorMeta.init) == true);
    final local = [for (final transaction in transactions) if (transaction.docChanged && !ChangeOrigin.isRemote(transaction)) transaction];
    if (!initializing && local.isEmpty) return null;
    if (editor.collaborating && !editor.synced) return null;
    final ranges = initializing ? [(from: 0, to: newState.doc.content.size)] : changedRanges(oldState.doc, local);
    bool inRange(int position) => ranges.any((range) => position >= range.from && position <= range.to);
    final occurrences = <String, List<(Node, int)>>{};
    final missing = <(Node, int)>[];
    newState.doc.descendants((node, position, parent, index) {
      if (types.contains(node.type.name)) {
        final id = node.attrs['id'];
        if (id is String && id.isNotEmpty) {
          occurrences.putIfAbsent(id, () => []).add((node, position));
        } else if (inRange(position)) {
          missing.add((node, position));
        }
      }
      return !node.isTextblock;
    });
    final transaction = newState.transaction;
    for (final (node, position) in missing) {
      transaction.setNodeMarkup(position, null, {...node.attrs, 'id': generate()});
    }
    for (final list in occurrences.values) {
      if (list.length < 2) continue;
      var keeper = list.indexWhere((occurrence) => !inRange(occurrence.$2));
      if (keeper < 0) keeper = list.indexWhere((occurrence) => occurrence.$1.content.size > 0 || occurrence.$1.isAtom);
      if (keeper < 0) keeper = 0;
      for (var index = 0; index < list.length; index++) {
        if (index == keeper) continue;
        transaction.setNodeMarkup(list[index].$2, null, {...list[index].$1.attrs, 'id': generate()});
      }
    }
    if (!transaction.docChanged) return null;
    final selection = newState.selection;
    if (selection is NodeSelection) transaction.setSelection(NodeSelection.create(transaction.doc, selection.from));
    return EditorMeta.inheritHistory(transaction, transactions);
  }

  static FotionExtension extension(List<String> types) {
    final typeSet = types.toSet();
    return FotionExtension(
      name: 'uniqueIds',
      extendNodes: (nodes) => {
        for (final entry in nodes.entries)
          entry.key: typeSet.contains(entry.key)
              ? entry.value.copyWith(attrs: {'id': const AttributeSpec(defaultValue: null), ...entry.value.attrs})
              : entry.value,
      },
      plugins: (editor) => [
        Plugin(PluginSpec(appendTransaction: (transactions, oldState, newState) => assign(transactions, oldState, newState, typeSet, editor))),
      ],
    );
  }
}
