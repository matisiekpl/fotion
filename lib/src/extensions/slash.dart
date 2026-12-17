import '../commands/registry.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../state/state.dart';
import '../suggestion/suggestion.dart';

class SlashMenu {
  static const String name = 'slash';
  static final PluginKey<SuggestionState> key = PluginKey<SuggestionState>('fotionSlash');

  static SuggestionController<CommandItem>? controller(EditorCore editor) => editor.storageOf<SuggestionController<CommandItem>>(name);

  static FotionExtension extension({required List<CommandItem> Function() items, bool Function()? enabled, bool withTitle = false, String placeholder = ''}) {
    return FotionExtension(
      name: name,
      storage: (editor) => SuggestionController<CommandItem>(
        editor: editor,
        key: key,
        items: (query, token) => CommandRegistry.filter(items(), query, editor),
        command: (editor, range, item) {
          if (item.disabled?.call(editor) == true) return;
          item.command(editor, range);
        },
      ),
      plugins: (editor) => [
        Suggestion.plugin(
          editor,
          key,
          SuggestionConfig(
            char: '/',
            allowedPrefixes: const [' '],
            allowSpaces: true,
            decorationClass: 'votion-slash-query',
            decorationContent: placeholder,
            allow: (editor, state, range) {
              if (!(enabled?.call() ?? true) || !editor.editable) return false;
              final resolved = state.doc.resolve(range.from);
              if (resolved.parent.type.spec.code) return false;
              if (withTitle && resolved.depth == 1 && resolved.index(0) == 0) return false;
              final query = state.doc.textBetween(range.from + 1, range.to);
              if (query.startsWith(RegExp(r'\s'))) return false;
              return !query.contains(RegExp(r'\s')) || CommandRegistry.filter(items(), query, editor).isNotEmpty;
            },
          ),
        ),
      ],
    );
  }
}
