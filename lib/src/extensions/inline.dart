import '../core/editor.dart';
import '../core/extension.dart';
import '../model/model.dart';
import '../state/state.dart';

class InlineAllow {
  final bool? text;
  final List<String>? mentionGroups;
  final bool? dates;

  const InlineAllow({this.text, this.mentionGroups, this.dates});

  bool datesOnly({required bool dateMentions}) => dateMentions && text == false && (mentionGroups?.isEmpty ?? false) && dates != false;
}

class InlineField {
  static const String name = 'inlineField';

  static InlineAllow? allowOf(EditorCore editor) {
    final allow = editor.extension(name)?.options['allow'] as InlineAllow Function()?;
    return allow?.call();
  }

  static bool allowsGroup(EditorCore editor, String? group) {
    final groups = allowOf(editor)?.mentionGroups;
    return groups == null || (group != null && groups.contains(group));
  }

  static void removeLooseText(EditorCore editor) {
    if (allowOf(editor)?.text != false) return;
    final ranges = <(int, int)>[];
    editor.state.doc.descendants((node, position, parent, index) {
      if (node.isText && node.text!.trim().isNotEmpty) ranges.add((position, position + node.nodeSize));
      return null;
    });
    if (ranges.isEmpty) return;
    final transaction = editor.state.transaction;
    for (final (from, to) in ranges.reversed) {
      transaction.delete(from, to);
    }
    editor.dispatch(transaction);
  }

  static Slice flatten(Slice slice, Schema schema) {
    final nodes = <Node>[];
    slice.content.descendants((node, position, parent, index) {
      if (!node.isTextblock) return true;
      if (nodes.isNotEmpty && node.content.size > 0) nodes.add(schema.text(' '));
      node.content.forEach((child, offset, childIndex) => nodes.add(child));
      return false;
    });
    return nodes.isNotEmpty ? Slice(Fragment.fromArray(nodes), 0, 0) : slice;
  }

  static FotionExtension extension({InlineAllow Function()? allow, void Function(Map<String, Object?> json)? onSubmit}) {
    bool submit(EditorCore editor) {
      removeLooseText(editor);
      onSubmit?.call(editor.getJson());
      editor.blur();
      return true;
    }

    return FotionExtension(
      name: name,
      priority: 50,
      options: {'allow': allow ?? () => const InlineAllow()},
      onBlur: removeLooseText,
      keyboardShortcuts: (editor) => {
        'Enter': (state, dispatch, view) => submit(editor),
        'Shift-Enter': (state, dispatch, view) => submit(editor),
        'Mod-Enter': (state, dispatch, view) => submit(editor),
      },
      plugins: (editor) => [
        Plugin(PluginSpec(
          props: PluginProps(
            transformPastedText: (text, plain, view) => text.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' '),
            transformPasted: (slice, view) => flatten(slice, editor.schema),
          ),
        )),
      ],
    );
  }
}
