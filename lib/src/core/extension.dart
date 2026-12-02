import '../input/rules.dart';
import '../model/model.dart';
import '../state/state.dart';
import 'editor.dart';

typedef PasteHandler = bool Function(EditorCore editor, PasteEvent event, Slice slice);
typedef DropHandler = bool Function(EditorCore editor, DropEvent event);
typedef DispatchHook = void Function(EditorCore editor, Transaction transaction);

class FotionExtension {
  final String name;
  final int priority;
  final Map<String, NodeSpec> nodes;
  final Map<String, MarkSpec> marks;
  final Map<String, NodeSpec> Function(Map<String, NodeSpec> nodes)? extendNodes;
  final List<Plugin> Function(EditorCore editor)? plugins;
  final Map<String, Command> Function(EditorCore editor)? keyboardShortcuts;
  final List<InputRule> Function(EditorCore editor)? inputRules;
  final Object? Function(EditorCore editor)? storage;
  final PasteHandler? handlePaste;
  final DropHandler? handleDrop;
  final String Function(String html)? transformPastedHtml;
  final DispatchHook? beforeDispatch;
  final DispatchHook? afterDispatch;
  final void Function(EditorCore editor)? onCreate;
  final void Function(EditorCore editor)? onBlur;
  final void Function(EditorCore editor)? onDestroy;
  final Map<String, Object?> options;

  const FotionExtension({
    required this.name,
    this.priority = 100,
    this.nodes = const {},
    this.marks = const {},
    this.extendNodes,
    this.plugins,
    this.keyboardShortcuts,
    this.inputRules,
    this.storage,
    this.handlePaste,
    this.handleDrop,
    this.transformPastedHtml,
    this.beforeDispatch,
    this.afterDispatch,
    this.onCreate,
    this.onBlur,
    this.onDestroy,
    this.options = const {},
  });
}

class ExtensionResolver {
  static List<FotionExtension> resolve(List<FotionExtension> defaults, [List<FotionExtension> custom = const []]) {
    final names = {for (final extension in custom) extension.name};
    return sortByPriority([...defaults.where((extension) => !names.contains(extension.name)), ...custom]);
  }

  static List<FotionExtension> sortByPriority(Iterable<FotionExtension> extensions) {
    final indexed = extensions.toList().asMap().entries.toList();
    indexed.sort((first, second) {
      final difference = second.value.priority - first.value.priority;
      return difference != 0 ? difference : first.key - second.key;
    });
    return [for (final entry in indexed) entry.value];
  }

  static List<FotionExtension> pluginOrder(List<FotionExtension> extensions) => sortByPriority(extensions.reversed);

  static Schema buildSchema(List<FotionExtension> extensions, {String topNode = 'doc'}) {
    var nodes = <String, NodeSpec>{};
    final marks = <String, MarkSpec>{};
    for (final extension in extensions) {
      nodes.addAll(extension.nodes);
      marks.addAll(extension.marks);
    }
    for (final extension in extensions) {
      if (extension.extendNodes != null) nodes = extension.extendNodes!(nodes);
    }
    return Schema(SchemaSpec(nodes: nodes, marks: marks, topNode: topNode));
  }
}
