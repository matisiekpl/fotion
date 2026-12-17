import '../blocks/definition.dart';
import '../core/decoration.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../i18n/labels.dart';
import '../model/model.dart';
import '../state/state.dart';
import 'behavior.dart';

enum PlaceholderKind { title, heading, paragraph, toggle, list, task, quote }

class PlaceholderOption {
  final String? text;
  final String? title;
  final String? heading;
  final String? paragraph;
  final String Function(Node node, bool isTitle)? resolver;

  const PlaceholderOption({this.text, this.title, this.heading, this.paragraph, this.resolver});

  String resolve(Node node, bool isTitle, FotionLabels labels, [PlaceholderKind kind = PlaceholderKind.paragraph]) {
    if (resolver != null) return resolver!(node, isTitle);
    if (text != null && !isTitle && node.type.name == 'paragraph') return text!;
    if (isTitle) return title ?? labels[LabelKey.placeholderTitle];
    if (node.type.name == 'heading') return heading ?? '${labels[LabelKey.placeholderHeading]} ${node.attrs['level']}';
    if (node.type.name == 'detailsSummary') return labels[LabelKey.placeholderToggle];
    return switch (kind) {
      PlaceholderKind.list => labels[LabelKey.placeholderList],
      PlaceholderKind.task => labels[LabelKey.placeholderTask],
      PlaceholderKind.quote => labels[LabelKey.placeholderQuote],
      _ => paragraph ?? labels[LabelKey.placeholderParagraph],
    };
  }
}

class PlaceholderInfo {
  final int position;
  final Node node;
  final String text;
  final PlaceholderKind kind;
  final bool alwaysVisible;
  final String? away;

  const PlaceholderInfo(this.position, this.node, this.text, this.kind, this.alwaysVisible, {this.away});

  bool inside({required bool focused, required int selectionHead}) => focused && selectionHead >= position && selectionHead <= position + node.nodeSize;

  bool visible({required bool focused, required int selectionHead}) {
    if (kind == PlaceholderKind.title || away != null) return true;
    if (!focused) return alwaysVisible;
    return inside(focused: focused, selectionHead: selectionHead);
  }

  String textFor({required bool focused, required int selectionHead}) => away != null && !inside(focused: focused, selectionHead: selectionHead) ? away! : text;
}

class Placeholders {
  static const String name = 'placeholder';

  static List<PlaceholderInfo> collect(EditorCore editor, EditorState state, PlaceholderOption option, FotionLabels labels, {bool withTitle = false, bool inlineField = false}) {
    if (!editor.editable) return const [];
    final storage = BehaviorStorage.of(editor);
    final emptyParagraph = Behavior.emptyDocumentParagraph(state.doc, withTitle, storage?.pinnedNames ?? const {});
    final result = <PlaceholderInfo>[];
    state.doc.descendants((node, position, parent, index) {
      if (FotionBlock.isCustomContainer(node)) return false;
      if (!node.isTextblock || node.content.size > 0) return true;
      final isTitle = withTitle && position == 0 && node.type.name == 'heading';
      final kind = isTitle
          ? PlaceholderKind.title
          : node.type.name == 'heading'
              ? PlaceholderKind.heading
              : node.type.name == 'detailsSummary'
                  ? PlaceholderKind.toggle
                  : switch (index == 0 ? parent?.type.name : null) {
                      'listItem' => PlaceholderKind.list,
                      'taskItem' => PlaceholderKind.task,
                      'blockquote' => PlaceholderKind.quote,
                      _ => PlaceholderKind.paragraph,
                    };
      final always = isTitle || inlineField || position == emptyParagraph;
      final emptyToggle = parent?.type.name == 'detailsContent' && parent!.childCount == 1 && node.type.name == 'paragraph';
      result.add(PlaceholderInfo(position, node, option.resolve(node, isTitle, labels, kind), kind, always, away: emptyToggle ? labels[LabelKey.placeholderEmptyToggle] : null));
      return false;
    });
    return result;
  }

  static List<PlaceholderInfo> of(EditorCore editor) {
    final config = editor.storageOf<PlaceholderConfig>(name);
    if (config == null) return const [];
    return collect(editor, editor.state, config.option, config.labels, withTitle: config.withTitle, inlineField: config.inlineField);
  }

  static FotionExtension extension({required FotionLabels labels, PlaceholderOption option = const PlaceholderOption(), bool withTitle = false, bool inlineField = false}) {
    return FotionExtension(
      name: name,
      storage: (editor) => PlaceholderConfig(option, labels, withTitle, inlineField),
      plugins: (editor) => [
        Plugin(PluginSpec(
          props: PluginProps(
            decorations: (state) {
              final placeholders = collect(editor, state, option, labels, withTitle: withTitle, inlineField: inlineField);
              return DecorationSet.create(state.doc, [
                for (final placeholder in placeholders)
                  Decoration.node(placeholder.position, placeholder.position + placeholder.node.nodeSize, key: 'placeholder', payload: placeholder, attributes: {
                    'class': placeholder.alwaysVisible ? 'is-empty votion-placeholder-visible' : 'is-empty',
                    'data-placeholder': placeholder.text,
                  }),
              ]);
            },
          ),
        )),
      ],
    );
  }
}

class PlaceholderConfig {
  final PlaceholderOption option;
  final FotionLabels labels;
  final bool withTitle;
  final bool inlineField;

  const PlaceholderConfig(this.option, this.labels, this.withTitle, this.inlineField);
}

class FocusDecoration {
  static final FotionExtension extension = FotionExtension(
    name: 'focus',
    plugins: (editor) => [
      Plugin(PluginSpec(
        props: PluginProps(
          decorations: (state) {
            if (!editor.focused) return DecorationSet.empty;
            final selection = state.selection;
            int? deepest;
            int? deepestEnd;
            state.doc.descendants((node, position, parent, index) {
              if (node.isText) return false;
              final end = position + node.nodeSize;
              if (selection.from >= position && selection.to <= end) {
                deepest = position;
                deepestEnd = end;
                return true;
              }
              return false;
            });
            if (deepest == null) return DecorationSet.empty;
            return DecorationSet.create(state.doc, [Decoration.node(deepest!, deepestEnd!, key: 'focus', attributes: const {'class': 'votion-focused'})]);
          },
        ),
      )),
    ],
  );
}
