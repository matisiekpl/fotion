import '../blocks/builtin.dart';
import '../collaboration/options.dart';
import '../blocks/definition.dart';
import '../commands/registry.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../i18n/labels.dart';
import '../state/state.dart';
import 'behavior.dart';
import 'block_move.dart';
import 'block_selection.dart';
import 'collaboration.dart';
import 'history_boundary.dart';
import 'ids.dart';
import 'inline.dart';
import 'mention.dart';
import 'placeholder.dart';
import 'shortcuts.dart';
import 'slash.dart';
import 'starter.dart';
import 'ui.dart';
import 'upload.dart';

class EditorConfig {
  final FotionLocale locale;
  final Map<LabelKey, String> labelOverrides;
  final List<FotionBlock> blocks;
  final bool withTitle;
  final PlaceholderOption placeholder;
  final List<String> lockedNodes;
  final UploadHandler? upload;
  final UploadLimits uploadLimits;
  final void Function(UploadError error)? onUploadError;
  final bool slashMenu;
  final List<CommandItem>? slashCommands;
  final List<CommandItem> Function(List<CommandItem> defaults)? transformSlashCommands;
  final bool dateMentions;
  final DateTime Function()? today;
  final bool header;
  final List<FotionExtension> extensions;
  final bool editable;
  final bool collaborating;
  final bool synced;
  final CollaborationOptions? collaboration;
  final HistoryAdapter? history;
  final List<Plugin> extraPlugins;
  final String Function(String html)? transformPastedHtml;

  const EditorConfig({
    this.locale = FotionLocale.en,
    this.labelOverrides = const {},
    this.blocks = const [],
    this.withTitle = false,
    this.placeholder = const PlaceholderOption(),
    this.lockedNodes = const [],
    this.upload,
    this.uploadLimits = const UploadLimits(),
    this.onUploadError,
    this.slashMenu = true,
    this.slashCommands,
    this.transformSlashCommands,
    this.dateMentions = true,
    this.today,
    this.header = false,
    this.extensions = const [],
    this.editable = true,
    this.collaborating = false,
    this.synced = false,
    this.collaboration,
    this.history,
    this.extraPlugins = const [],
    this.transformPastedHtml,
  });

  FotionLabels get labels => FotionLabels.of(locale, labelOverrides);

  List<CommandItem> get commands => CommandRegistry.resolve(
        [...CommandRegistry.createDefaults(labels), ...CommandRegistry.createBlockItems(blocks, labels, locale.languageTag)],
        replace: slashCommands,
        transform: transformSlashCommands,
      );

  DateMentionsConfig get dateConfig => DateMentionsConfig(
        enabled: () => dateMentions,
        locale: () => locale.languageTag,
        labels: () => labels,
        today: today,
      );

  List<FotionExtension> get defaultExtensions {
    final allBlocks = [...BuiltinBlocks.all, ...blocks];
    final hasPinnedEnd = allBlocks.any((block) => block.placement == BlockPlacement.pinnedEnd);
    final resolvedCommands = commands;
    return [
      ...StarterExtensions.all(documentContent: withTitle ? 'heading block*' : 'block+'),
      TaskShortcut.extension,
      QuoteShortcut.extension,
      TurnIntoShortcut.extension,
      AutoReplace.extension,
      ToggleShortcut.extension,
      BlockSelection.extension,
      BlockSelection.keyboard,
      for (final block in allBlocks) block.extension,
      BlockIds.extension([...BlockIds.coreTypes, for (final block in allBlocks) if (block.kind == BlockKind.block) block.name]),
      Placeholders.extension(labels: labels, option: placeholder, withTitle: withTitle),
      FocusDecoration.extension,
      FotionExtension(name: 'origin', plugins: (editor) => [ChangeOrigin.plugin()]),
      HistoryBoundary.extension,
      HeaderSlot.extension(enabled: header, afterTitle: withTitle),
      Behavior.extension(blocks: allBlocks, lockedNodes: lockedNodes, withTitle: withTitle, trailingParagraph: !hasPinnedEnd),
      Behavior.lockedDelete,
      BlockMove.extension,
      Uploader.extension(handler: upload, limits: uploadLimits, onError: onUploadError),
      UiStorage.extension,
      SlashMenu.extension(items: () => resolvedCommands, enabled: () => slashMenu, withTitle: withTitle, placeholder: labels[LabelKey.slashPlaceholder]),
      if (transformPastedHtml != null) FotionExtension(name: 'transformPastedHtml', transformPastedHtml: transformPastedHtml),
    ];
  }

  List<FotionExtension> get resolvedExtensions {
    final custom = [...extensions, if (dateMentions) ...Mentions.dateExtensions(extensions, dateConfig)];
    return ExtensionResolver.resolve(defaultExtensions, custom);
  }

  EditorCore createEditor({Object? content, ContentFormat? format}) {
    final options = collaboration;
    EditorCore? created;
    final shared = options == null ? null : YjsHistoryAdapter.create(options, () => created);
    final isCollaborating = collaborating || shared != null;
    final editor = created = EditorCore(
      extensions: resolvedExtensions,
      history: shared ?? history,
      extraPlugins: extraPlugins,
      editable: editable,
      collaborating: isCollaborating,
      synced: isCollaborating ? (options?.synced.value ?? synced) : true,
    );
    shared?.attach(editor);
    if (!isCollaborating && content != null) editor.setContent(content, format: format, emitUpdate: false);
    editor.initialize();
    return editor;
  }
}

class InlineConfig {
  final FotionLocale locale;
  final Map<LabelKey, String> labelOverrides;
  final String placeholder;
  final InlineAllow allow;
  final bool dateMentions;
  final DateTime Function()? today;
  final List<FotionBlock> blocks;
  final List<FotionExtension> extensions;
  final bool editable;
  final void Function(Map<String, Object?> json)? onSubmit;

  const InlineConfig({
    this.locale = FotionLocale.en,
    this.labelOverrides = const {},
    this.placeholder = '',
    this.allow = const InlineAllow(),
    this.dateMentions = true,
    this.today,
    this.blocks = const [],
    this.extensions = const [],
    this.editable = true,
    this.onSubmit,
  });

  FotionLabels get labels => FotionLabels.of(locale, labelOverrides);

  List<FotionExtension> get resolvedExtensions {
    final config = DateMentionsConfig(enabled: () => dateMentions, locale: () => locale.languageTag, labels: () => labels, today: today);
    return ExtensionResolver.resolve([
      StarterExtensions.keymap(),
      StarterExtensions.document(content: 'paragraph'),
      StarterExtensions.paragraph,
      StarterExtensions.text,
      StarterExtensions.bold,
      StarterExtensions.code,
      StarterExtensions.italic,
      StarterExtensions.strike,
      StarterExtensions.underline,
      StarterExtensions.undoRedo(),
      StarterExtensions.link,
      StarterExtensions.textColor,
      StarterExtensions.highlight,
      Placeholders.extension(labels: labels, option: PlaceholderOption(resolver: (node, isTitle) => placeholder), inlineField: true),
      InlineField.extension(allow: () => allow, onSubmit: onSubmit),
      BuiltinBlocks.date.extension,
      BuiltinBlocks.unsupportedInline.extension,
      for (final block in blocks) if (block.kind == BlockKind.inline) block.extension,
      FotionExtension(name: 'origin', plugins: (editor) => [ChangeOrigin.plugin()]),
    ], [
      ...extensions,
      ...Mentions.dateExtensions(extensions, config),
    ]);
  }

  EditorCore createEditor({Object? content}) {
    final editor = EditorCore(extensions: resolvedExtensions, editable: editable);
    if (content != null) editor.setContent(content, emitUpdate: false);
    editor.initialize();
    return editor;
  }
}
