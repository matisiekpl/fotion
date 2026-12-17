import '../blocks/definition.dart';
import '../core/chain.dart';
import '../core/editor.dart';
import '../core/text.dart';
import '../extensions/ids.dart';
import '../extensions/ui.dart';
import '../i18n/labels.dart';
import '../state/state.dart';

typedef CommandRange = ({int from, int to});

class CommandItem {
  final String id;
  final String title;
  final String? description;
  final Object? icon;
  final List<String> keywords;
  final String? group;
  final String? shortcut;
  final String? badge;
  final String? tag;
  final bool turnInto;
  final bool Function(EditorCore editor)? isActive;
  final bool Function(EditorCore editor)? visible;
  final bool Function(EditorCore editor)? disabled;
  final void Function(EditorCore editor, CommandRange? range) command;

  const CommandItem({
    required this.id,
    required this.title,
    required this.command,
    this.description,
    this.icon,
    this.keywords = const [],
    this.group,
    this.shortcut,
    this.badge,
    this.tag,
    this.turnInto = false,
    this.isActive,
    this.visible,
    this.disabled,
  });
}

class CommandGroup {
  final String name;
  final List<CommandItem> items;

  const CommandGroup(this.name, this.items);
}

class CommandRegistry {
  static const Map<String, String> shortcuts = {
    'heading1': '#',
    'heading2': '##',
    'heading3': '###',
    'heading4': '####',
    'heading5': '#####',
    'heading6': '######',
    'bulletList': '-',
    'orderedList': '1.',
    'taskList': '[]',
    'quote': '"',
    'code': '```',
    'divider': '---',
  };

  static void run(EditorCore editor, CommandRange? range, CommandChain Function(CommandChain chain) build) {
    final chain = editor.chain().focus();
    build(range != null ? chain.deleteRange(range.from, range.to) : chain).run();
  }

  static CommandItem block(String id, String title, String description, List<String> keywords, bool Function(EditorCore editor) isActive,
      CommandChain Function(CommandChain chain) build, String group,
      {bool turnInto = true}) {
    return CommandItem(
      id: id,
      title: title,
      description: description,
      icon: id,
      keywords: keywords,
      group: group,
      shortcut: shortcuts[id],
      turnInto: turnInto,
      isActive: isActive,
      command: (editor, range) {
        if (range == null && isActive(editor)) return;
        final from = range == null ? null : editor.state.doc.resolve(range.from);
        if (range == null || from == null || !turnInto || from.parent.content.size <= range.to - range.from) {
          run(editor, range, build);
          return;
        }
        run(editor, range, (chain) {
          final position = chain.transaction.mapping.map(from.after());
          chain.transaction.insert(position, editor.schema.nodes['paragraph']!.create());
          chain.transaction.setSelection(TextSelection.create(chain.transaction.doc, position + 1));
          return build(chain);
        });
      },
    );
  }

  static bool isPlainText(EditorCore editor) {
    return editor.isActive('paragraph') &&
        !editor.isActive('bulletList') &&
        !editor.isActive('orderedList') &&
        !editor.isActive('taskList') &&
        !editor.isActive('blockquote') &&
        !editor.isActive('callout') &&
        !editor.isActive('details');
  }

  static CommandItem upload(String id, String title, String description, List<String> keywords, String group, {bool alwaysVisible = false}) {
    return CommandItem(
      id: id,
      title: title,
      description: description,
      icon: id,
      keywords: keywords,
      group: group,
      visible: alwaysVisible ? null : (editor) => UiStorage.of(editor).uploadEnabled,
      command: (editor, range) {
        final identifier = BlockIds.generate();
        UiStorage.of(editor).pendingUpload = identifier;
        run(editor, range, (chain) => chain.insertContent({'type': 'mediaUpload', 'attrs': {'id': identifier, 'kind': id}}));
      },
    );
  }

  static List<CommandItem> createDefaults(FotionLabels labels) {
    final basic = labels[LabelKey.groupBasic];
    final media = labels[LabelKey.groupMedia];
    const headingTitles = [LabelKey.blockHeading1, LabelKey.blockHeading2, LabelKey.blockHeading3, LabelKey.blockHeading4, LabelKey.blockHeading5, LabelKey.blockHeading6];
    const headingDescriptions = [
      LabelKey.blockHeading1Description,
      LabelKey.blockHeading2Description,
      LabelKey.blockHeading3Description,
      LabelKey.blockHeading4Description,
      LabelKey.blockHeading5Description,
      LabelKey.blockHeading6Description,
    ];
    return [
      block('text', labels[LabelKey.blockText], labels[LabelKey.blockTextDescription], const ['paragraph', 'p', 'plain'], isPlainText,
          (chain) => chain.clearNodes().setParagraph(), basic),
      for (var level = 1; level <= 6; level++)
        block('heading$level', labels[headingTitles[level - 1]], labels[headingDescriptions[level - 1]], ['h$level', 'heading', 'title', '#' * level],
            (editor) => editor.isActive('heading', {'level': level}), (chain) => chain.clearNodes().setHeading(level), basic),
      block('bulletList', labels[LabelKey.blockBulletList], labels[LabelKey.blockBulletListDescription], const ['unordered', 'ul', 'bullet', '-'],
          (editor) => editor.isActive('bulletList'), (chain) => chain.clearNodes().toggleBulletList(), basic),
      block('orderedList', labels[LabelKey.blockOrderedList], labels[LabelKey.blockOrderedListDescription], const ['ordered', 'ol', 'number', '1.'],
          (editor) => editor.isActive('orderedList'), (chain) => chain.clearNodes().toggleOrderedList(), basic),
      block('taskList', labels[LabelKey.blockTaskList], labels[LabelKey.blockTaskListDescription], const ['todo', 'task', 'check', 'checkbox', '[]'],
          (editor) => editor.isActive('taskList'), (chain) => chain.clearNodes().toggleTaskList(), basic),
      block('toggle', labels[LabelKey.blockToggle], labels[LabelKey.blockToggleDescription], const ['toggle', 'details', 'collapse', '>'],
          (editor) => editor.isActive('details'), (chain) => chain.clearNodes().setDetails(), basic),
      block('quote', labels[LabelKey.blockQuote], labels[LabelKey.blockQuoteDescription], const ['blockquote', 'citation', '"'],
          (editor) => editor.isActive('blockquote'), (chain) => chain.clearNodes().setBlockquote(), basic),
      block('callout', labels[LabelKey.blockCallout], labels[LabelKey.blockCalloutDescription], const ['callout', 'note', 'info', 'warning'],
          (editor) => editor.isActive('callout'), (chain) => chain.clearNodes().wrapIn('callout'), basic),
      block('code', labels[LabelKey.blockCode], labels[LabelKey.blockCodeDescription], const ['codeblock', 'snippet', '```'],
          (editor) => editor.isActive('codeBlock'), (chain) => chain.clearNodes().setCodeBlock(), basic),
      block('divider', labels[LabelKey.blockDivider], labels[LabelKey.blockDividerDescription], const ['hr', 'separator', 'line', '---'], (editor) => false,
          (chain) => chain.setHorizontalRule(), basic,
          turnInto: false),
      upload('image', labels[LabelKey.blockImage], labels[LabelKey.blockImageDescription], const ['photo', 'picture', 'media', 'img'], media),
      upload('video', labels[LabelKey.blockVideo], labels[LabelKey.blockVideoDescription], const ['movie', 'clip', 'mp4', 'media'], media),
      upload('file', labels[LabelKey.blockFile], labels[LabelKey.blockFileDescription], const ['attachment', 'upload', 'pdf', 'document'], media),
      upload('youtube', labels[LabelKey.blockYoutube], labels[LabelKey.blockYoutubeDescription], const ['video', 'embed', 'yt'], media, alwaysVisible: true),
    ];
  }

  static List<CommandItem> createBlockItems(List<FotionBlock> blocks, FotionLabels labels, [String locale = 'en']) {
    return [
      for (final item in blocks)
        if (item.slash != null)
          CommandItem(
            id: item.name,
            title: item.slash!.title.resolve(locale),
            description: item.slash!.description?.resolve(locale),
            icon: item.slash!.icon,
            keywords: item.slash!.keywords,
            group: item.slash!.group ?? labels[LabelKey.groupCustom],
            command: (editor, range) {
              void insert([Map<String, Object?> attributes = const {}]) {
                final chain = editor.chain().focus();
                (range != null ? chain.deleteRange(range.from, range.to) : chain).insertContent({'type': item.name, 'attrs': attributes}).run();
              }

              final onInsert = item.slash!.onInsert;
              if (onInsert != null) {
                final from = editor.state.selection.from;
                onInsert(BlockInsertContext(editor, range ?? (from: from, to: from), insert));
              } else {
                insert();
              }
            },
          ),
    ];
  }

  static List<CommandItem> resolve(List<CommandItem> defaults, {List<CommandItem>? replace, List<CommandItem> Function(List<CommandItem> defaults)? transform}) {
    if (replace != null) return replace;
    if (transform != null) return transform(defaults);
    return defaults;
  }

  static int? score(CommandItem item, String query) {
    final title = TextNormalizer.normalize(item.title);
    final keywords = item.keywords.map(TextNormalizer.normalize).toList();
    final description = TextNormalizer.normalize(item.description ?? '');
    if (title.startsWith(query) || title.replaceAll(RegExp(r'\s+'), '').startsWith(query.replaceAll(RegExp(r'\s+'), ''))) return 0;
    if (title.split(RegExp(r'\s+')).any((word) => word.startsWith(query))) return 1;
    if (keywords.any((keyword) => keyword.startsWith(query))) return 2;
    if (title.contains(query)) return 3;
    if (keywords.any((keyword) => keyword.contains(query))) return 4;
    if (query.length > 2 && description.contains(query)) return 5;
    return null;
  }

  static List<CommandItem> filter(List<CommandItem> items, String query, [EditorCore? editor]) {
    final available = [for (final item in items) if (editor == null || item.visible == null || item.visible!(editor)) item];
    final normalized = TextNormalizer.normalize(query);
    if (normalized.isEmpty) return available;
    final scored = <(CommandItem, int, int)>[];
    for (var index = 0; index < available.length; index++) {
      final value = score(available[index], normalized);
      if (value != null) scored.add((available[index], index, value));
    }
    scored.sort((left, right) => left.$3 != right.$3 ? left.$3 - right.$3 : left.$2 - right.$2);
    return [for (final entry in scored) entry.$1];
  }

  static List<CommandGroup> group(List<CommandItem> items) {
    final groups = <String, List<CommandItem>>{};
    for (final item in items) {
      groups.putIfAbsent(item.group ?? '', () => []).add(item);
    }
    return [for (final entry in groups.entries) CommandGroup(entry.key, entry.value)];
  }
}
