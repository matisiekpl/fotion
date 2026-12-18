import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/cancellation.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../i18n/labels.dart';
import '../model/model.dart';
import '../state/state.dart';
import '../suggestion/suggestion.dart';
import 'dates.dart';
import 'inline.dart';

class MentionItem {
  final String id;
  final String label;
  final String? description;
  final String? detail;
  final String? avatar;
  final String? group;
  final Object? icon;
  final String? dateValue;
  final Map<String, Object?> extra;

  const MentionItem({
    required this.id,
    required this.label,
    this.description,
    this.detail,
    this.avatar,
    this.group,
    this.icon,
    this.dateValue,
    this.extra = const {},
  });

  String get initials {
    final words = label.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).take(2);
    return words.map((word) => word[0].toUpperCase()).join();
  }
}

class MentionOptions {
  final String name;
  final String char;
  final bool allowSpaces;
  final Duration debounce;
  final FutureOr<List<MentionItem>> Function(String query, CancellationToken token) items;
  final String? node;
  final Attrs Function(MentionItem item)? attributes;
  final void Function(EditorCore editor, SuggestionRange range, MentionItem item)? insert;
  final void Function(MentionItem item)? onSelect;
  final String placeholder;
  final Widget Function(BuildContext context, MentionItem item, bool selected)? itemBuilder;
  final String? loadingText;
  final String Function(String query)? emptyText;

  const MentionOptions({
    required this.name,
    required this.char,
    required this.items,
    this.allowSpaces = false,
    this.debounce = Duration.zero,
    this.node,
    this.attributes,
    this.insert,
    this.onSelect,
    this.placeholder = '',
    this.itemBuilder,
    this.loadingText,
    this.emptyText,
  });
}

class DateMentionsConfig {
  final bool Function() enabled;
  final String Function() locale;
  final FotionLabels Function() labels;
  final DateTime Function() today;

  DateMentionsConfig({bool Function()? enabled, String Function()? locale, FotionLabels Function()? labels, DateTime Function()? today})
      : enabled = enabled ?? (() => true),
        locale = locale ?? (() => 'en'),
        labels = labels ?? (() => const FotionLabels.of(FotionLocale.en)),
        today = today ?? DateTime.now;
}

class Mentions {
  static const String prefix = 'mention_';
  static const String datesName = 'dateMentions';

  static DateMentionsConfig? dateConfig(EditorCore editor) {
    final config = editor.extension(datesName)?.options['config'] as DateMentionsConfig?;
    if (config == null || !config.enabled()) return null;
    if (InlineField.allowOf(editor)?.dates == false) return null;
    return config;
  }

  static SuggestionController<MentionItem>? controller(EditorCore editor, String name) {
    return editor.storageOf<SuggestionController<MentionItem>>('$prefix$name');
  }

  static ({SuggestionController<MentionItem> controller, MentionOptions? options})? active(EditorCore editor) {
    for (final extension in editor.extensions) {
      if (!extension.name.startsWith(prefix)) continue;
      final controller = Mentions.controller(editor, extension.name.substring(prefix.length));
      if (controller != null && controller.state.active) return (controller: controller, options: extension.options['mention'] as MentionOptions?);
    }
    return null;
  }

  static SuggestionMatch? matchTypedText(ResolvedPos position) {
    final before = position.nodeBefore;
    final query = (before != null && before.isText ? before.text! : '').trimLeft();
    if (query.isEmpty) return null;
    return SuggestionMatch((from: position.pos - query.length, to: position.pos), query, query);
  }

  static List<MentionItem> dateItems(EditorCore editor, String char, String query) {
    final config = char == '@' ? dateConfig(editor) : null;
    if (config == null) return const [];
    return DateQuery.items(query, config.locale(), config.labels(), config.today());
  }

  static void defaultInsert(EditorCore editor, MentionOptions options, SuggestionRange range, MentionItem item) {
    if (options.node == null) {
      editor.chain().focus().insertContentAt(range, '${item.label} ').run();
      return;
    }
    editor.chain().focus().insertContentAt(range, [
      {'type': options.node, 'attrs': options.attributes != null ? options.attributes!(item) : {'id': item.id, 'label': item.label}},
      {'type': 'text', 'text': ' '},
    ]).run();
  }

  static FotionExtension create(MentionOptions options) {
    final name = '$prefix${options.name}';
    final key = PluginKey<SuggestionState>(name);
    return FotionExtension(
      name: name,
      options: {'char': options.char, 'mention': options},
      storage: (editor) => SuggestionController<MentionItem>(
        editor: editor,
        key: key,
        debounce: options.debounce,
        items: (query, token) async {
          final allow = InlineField.allowOf(editor);
          final host = allow?.mentionGroups?.isEmpty == true
              ? const <MentionItem>[]
              : (await options.items(query, token)).where((item) => InlineField.allowsGroup(editor, item.group)).toList();
          return [...host, ...dateItems(editor, options.char, query)];
        },
        command: (editor, range, item) {
          if (item.dateValue != null) {
            editor.chain().focus().insertContentAt(range, [
              {'type': 'date', 'attrs': {'date': item.dateValue, 'time': null}},
              {'type': 'text', 'text': ' '},
            ]).run();
            return;
          }
          if (options.insert != null) {
            options.insert!(editor, range, item);
          } else {
            defaultInsert(editor, options, range, item);
          }
          options.onSelect?.call(item);
        },
      ),
      plugins: (editor) => [
        Suggestion.plugin(
          editor,
          key,
          SuggestionConfig(
            char: options.char,
            allowSpaces: options.allowSpaces,
            decorationClass: 'votion-mention-query',
            decorationContent: options.placeholder,
            allow: (editor, state, range) =>
                editor.editable &&
                !state.doc.resolve(range.from).parent.type.spec.code &&
                (InlineField.allowOf(editor)?.mentionGroups?.isEmpty != true || dateItems(editor, options.char, '').isNotEmpty),
            findMatch: (position) => InlineField.allowOf(editor)?.text == false
                ? matchTypedText(position)
                : Suggestion.findMatch(SuggestionConfig(char: options.char, allowSpaces: options.allowSpaces), position),
          ),
        ),
      ],
    );
  }

  static bool hasAtMention(List<FotionExtension> extensions) {
    return extensions.any((extension) => extension.name.startsWith(prefix) && extension.options['char'] == '@');
  }

  static List<FotionExtension> dateExtensions(List<FotionExtension> extensions, DateMentionsConfig config) {
    return [
      FotionExtension(name: datesName, options: {'config': config}),
      if (!hasAtMention(extensions)) create(MentionOptions(name: 'dates', char: '@', items: (query, token) => const [])),
    ];
  }
}
