import 'dart:async';

import '../format/html_parser.dart';
import '../format/html_serializer.dart';
import '../format/markdown_parser.dart';
import '../format/markdown_serializer.dart';
import '../format/sanitize.dart';
import '../format/text_serializer.dart';
import '../history/history.dart';
import '../extensions/rules.dart';
import '../input/keymap.dart';
import '../input/rules.dart';
import '../model/model.dart';
import '../state/state.dart';
import '../transform/transform.dart';
import 'chain.dart';
import 'decoration.dart';
import 'extension.dart';
import 'origin.dart';

enum ContentFormat { json, html, markdown }

class TransactionEvent {
  final Transaction transaction;
  final List<Transaction> appended;
  final ChangeOrigin origin;
  final bool docChanged;

  const TransactionEvent(this.transaction, this.appended, this.origin, this.docChanged);
}

class SelectionEvent {
  final int from;
  final int to;
  final bool empty;

  const SelectionEvent(this.from, this.to, this.empty);
}

class ContentErrorEvent {
  final Object error;
  final bool collaboration;

  const ContentErrorEvent(this.error, {this.collaboration = false});
}

class UploadFile {
  final String name;
  final int size;
  final String mimeType;
  final List<int>? bytes;
  final Future<List<int>> Function()? reader;
  final String? path;

  const UploadFile({required this.name, required this.size, this.mimeType = '', this.bytes, this.reader, this.path});

  Future<List<int>> read() async => bytes ?? (reader != null ? await reader!() : const []);
}

class PasteEvent {
  final String html;
  final String text;
  final List<UploadFile> files;

  const PasteEvent({this.html = '', this.text = '', this.files = const []});

  bool get hasText => html.trim().isNotEmpty || text.trim().isNotEmpty;
}

class DropEvent {
  final int position;
  final List<UploadFile> files;
  final Slice? slice;
  final bool moved;
  final int? sourceFrom;
  final int? sourceTo;

  const DropEvent({required this.position, this.files = const [], this.slice, this.moved = false, this.sourceFrom, this.sourceTo});
}

abstract class HistoryAdapter {
  List<Plugin> get plugins;

  Command get undo;

  Command get redo;

  void closeGroup(EditorCore editor, Transaction transaction);

  bool canUndo(EditorState state);

  bool canRedo(EditorState state);
}

class ProseMirrorHistoryAdapter implements HistoryAdapter {
  static const int groupDelay = 500;

  @override
  final List<Plugin> plugins = [History.plugin(const HistoryOptions(newGroupDelay: groupDelay))];

  @override
  Command get undo => History.undo;

  @override
  Command get redo => History.redo;

  @override
  void closeGroup(EditorCore editor, Transaction transaction) => History.closeHistory(transaction);

  @override
  bool canUndo(EditorState state) => History.undoDepth(state) > 0;

  @override
  bool canRedo(EditorState state) => History.redoDepth(state) > 0;
}

class EditorCore implements EditorViewInterface {
  final List<FotionExtension> extensions;
  final HistoryAdapter history;
  final bool collaborating;
  final Map<String, Object?> storage = {};
  late final Schema schema;
  late final List<Plugin> plugins;
  late final HtmlParser htmlParser;
  late EditorState currentState;
  final List<PluginView> pluginViews = [];
  bool isEditable;
  bool isComposing = false;
  bool focused = false;
  bool destroyed = false;
  bool synced;
  EditorViewInterface? view;
  bool Function(int position)? toggleVisibility;
  void Function(int position)? toggleDetails;

  final StreamController<TransactionEvent> transactionController = StreamController.broadcast(sync: true);
  final StreamController<Transaction> updateController = StreamController.broadcast(sync: true);
  final StreamController<SelectionEvent> selectionController = StreamController.broadcast(sync: true);
  final StreamController<ContentErrorEvent> contentErrorController = StreamController.broadcast(sync: true);
  final StreamController<bool> focusController = StreamController.broadcast(sync: true);

  EditorCore({
    required List<FotionExtension> extensions,
    HistoryAdapter? history,
    List<Plugin> extraPlugins = const [],
    bool editable = true,
    this.collaborating = false,
    bool? synced,
    String topNode = 'doc',
  })  : extensions = ExtensionResolver.sortByPriority(extensions),
        history = history ?? ProseMirrorHistoryAdapter(),
        isEditable = editable,
        synced = synced ?? !collaborating {
    schema = ExtensionResolver.buildSchema(this.extensions, topNode: topNode);
    htmlParser = HtmlParser(schema);
    for (final extension in this.extensions) {
      storage[extension.name] = extension.storage?.call(this);
    }
    plugins = buildPlugins(extraPlugins);
    currentState = EditorState.create(EditorStateConfig(schema: schema, plugins: plugins));
    for (final plugin in plugins) {
      final create = plugin.spec.view;
      if (create != null) pluginViews.add(create(this));
    }
    for (final extension in this.extensions) {
      extension.onCreate?.call(this);
    }
  }

  List<Plugin> buildPlugins(List<Plugin> extraPlugins) {
    final rules = <InputRule>[];
    for (final extension in extensions) {
      rules.addAll(extension.inputRules?.call(this) ?? const []);
    }
    final result = <Plugin>[if (rules.isNotEmpty) EditorRules.plugin(rules)];
    for (final extension in ExtensionResolver.pluginOrder(extensions)) {
      final shortcuts = extension.keyboardShortcuts?.call(this);
      if (shortcuts != null && shortcuts.isNotEmpty) result.add(Keymap.keymap(shortcuts));
      result.addAll(extension.plugins?.call(this) ?? const []);
    }
    result.addAll(extraPlugins);
    return result;
  }

  bool isToggleOpen(int position) => toggleVisibility?.call(position) ?? false;

  @override
  EditorState get state => currentState;

  @override
  bool get editable => isEditable;

  @override
  bool get composing => isComposing;

  Stream<TransactionEvent> get onTransaction => transactionController.stream;

  Stream<Transaction> get onUpdate => updateController.stream;

  Stream<SelectionEvent> get onSelectionUpdate => selectionController.stream;

  Stream<ContentErrorEvent> get onContentError => contentErrorController.stream;

  Stream<bool> get onFocusChange => focusController.stream;

  T? storageOf<T>(String name) => storage[name] as T?;

  FotionExtension? extension(String name) {
    for (final extension in extensions) {
      if (extension.name == name) return extension;
    }
    return null;
  }

  @override
  bool endOfTextblock(String direction) {
    final attached = view;
    if (attached != null) return attached.endOfTextblock(direction);
    final selection = state.selection;
    final resolved = selection.resolvedHead;
    if (!resolved.parent.inlineContent) return true;
    if (direction == 'up' || direction == 'left' || direction == 'backward') return resolved.parentOffset == 0 || direction == 'up';
    return resolved.parentOffset == resolved.parent.content.size || direction == 'down';
  }

  @override
  void dispatch(Transaction transaction) {
    if (destroyed) return;
    for (final extension in extensions) {
      extension.beforeDispatch?.call(this, transaction);
    }
    final previous = currentState;
    final result = currentState.applyTransaction(transaction);
    if (result.transactions.isEmpty) return;
    currentState = result.state;
    for (final pluginView in pluginViews) {
      pluginView.update?.call(this, previous);
    }
    for (final extension in extensions) {
      extension.afterDispatch?.call(this, transaction);
    }
    transactionController.add(TransactionEvent(transaction, result.transactions.sublist(1), ChangeOrigin.of(transaction), transaction.docChanged));
    if (!currentState.selection.eq(previous.selection)) {
      final selection = currentState.selection;
      selectionController.add(SelectionEvent(selection.from, selection.to, selection.empty));
    }
    if (transaction.docChanged && transaction.getMeta(EditorMeta.preventUpdate) != true) updateController.add(transaction);
  }

  bool someProp(bool? Function(PluginProps props) callback) {
    for (final plugin in state.plugins) {
      if (callback(plugin.props) == true) return true;
    }
    return false;
  }

  bool handleKeyDown(EditorKeyEvent event) => isEditable && someProp((props) => props.handleKeyDown?.call(this, event));

  bool handleTextInput(int from, int to, String text) {
    if (!isEditable) return false;
    if (someProp((props) => props.handleTextInput?.call(this, from, to, text))) return true;
    final transaction = state.transaction.insertText(text, from, to);
    if (!transaction.selection.empty) transaction.setSelection(Selection.near(transaction.doc.resolve(transaction.mapping.map(to))));
    dispatch(transaction.scrollIntoView());
    return true;
  }

  void insertText(String text) {
    for (final character in text.split('')) {
      final selection = state.selection;
      handleTextInput(selection.from, selection.to, character);
    }
  }

  Slice textToSlice(String text) {
    final resolved = state.selection.resolvedFrom;
    if (resolved.parent.type.spec.code) {
      return text.isEmpty ? Slice.empty : Slice(Fragment.from(schema.text(text)), 0, 0);
    }
    final marks = resolved.marks();
    final paragraph = schema.nodes['paragraph']!;
    final blocks = [
      for (final line in text.split(RegExp(r'(?:\r\n?|\n)+')))
        paragraph.create(null, line.isEmpty ? null : schema.text(line, marks)),
    ];
    return Slice.maxOpen(Fragment.from(blocks));
  }

  bool handlePaste(PasteEvent event) {
    if (!isEditable) return false;
    var slice = Slice.empty;
    if (event.html.trim().isNotEmpty) {
      var html = event.html;
      for (final extension in extensions) {
        if (extension.transformPastedHtml != null) html = extension.transformPastedHtml!(html);
      }
      slice = htmlParser.parseSlice(html);
    } else if (event.text.isNotEmpty) {
      var text = event.text;
      for (final plugin in state.plugins) {
        final transform = plugin.props.transformPastedText;
        if (transform != null) text = transform(text, true, this);
      }
      slice = textToSlice(text);
    }
    for (final plugin in state.plugins) {
      final transform = plugin.props.transformPasted;
      if (transform != null) slice = transform(slice, this);
    }
    for (final extension in ExtensionResolver.pluginOrder(extensions)) {
      if (extension.handlePaste?.call(this, event, slice) == true) return true;
    }
    if (someProp((props) => props.handlePaste?.call(this, slice))) return true;
    if (slice.size == 0) return false;
    dispatch(state.transaction.replaceSelection(slice).scrollIntoView().setMeta(EditorMeta.paste, true).setMeta(EditorMeta.uiEvent, 'paste'));
    return true;
  }

  bool handleDrop(DropEvent event) {
    if (!isEditable) return false;
    for (final extension in ExtensionResolver.pluginOrder(extensions)) {
      if (extension.handleDrop?.call(this, event) == true) return true;
    }
    final slice = event.slice;
    if (slice == null) return false;
    if (someProp((props) => props.handleDrop?.call(this, slice, event.moved))) return true;
    final transaction = state.transaction;
    var position = event.position;
    if (event.moved && event.sourceFrom != null && event.sourceTo != null) {
      transaction.deleteRange(event.sourceFrom!, event.sourceTo!);
      position = transaction.mapping.map(position);
    }
    final target = Structure.dropPoint(transaction.doc, position, slice) ?? position;
    transaction.replaceRange(target, target, slice);
    dispatch(transaction.scrollIntoView().setMeta(EditorMeta.uiEvent, 'drop'));
    return true;
  }

  DecorationSet get decorations {
    final sets = <DecorationSet>[];
    for (final plugin in state.plugins) {
      final value = plugin.props.decorations?.call(state);
      if (value is DecorationSet) {
        sets.add(value);
      } else if (value is int) {
        sets.add(DecorationSet([Decoration.widget(value, key: 'gap-cursor')]));
      }
    }
    return DecorationSet.merge(sets);
  }

  Map<String, String> get attributes {
    final result = <String, String>{};
    for (final plugin in state.plugins) {
      final value = plugin.props.attributes?.call(state);
      if (value == null) continue;
      value.forEach((name, attribute) {
        result[name] = name == 'class' && result[name] != null ? '${result[name]} $attribute' : attribute;
      });
    }
    return result;
  }

  CommandChain chain() => CommandChain(this);

  CommandChain can() => CommandChain(this, dryRun: true);

  bool runCommand(Command command) => command(state, dispatch, this);

  bool undo() => chain().undo().run();

  bool redo() => chain().redo().run();

  bool get canUndo => history.canUndo(state);

  bool get canRedo => history.canRedo(state);

  void setEditable(bool value) {
    isEditable = value;
  }

  void focus() {
    if (focused) return;
    focused = true;
    focusController.add(true);
    dispatch(state.transaction.setMeta('focus', true).setMeta(EditorMeta.addToHistory, false));
  }

  void blur() {
    if (!focused) return;
    focused = false;
    for (final extension in extensions) {
      extension.onBlur?.call(this);
    }
    focusController.add(false);
    dispatch(state.transaction.setMeta('blur', true).setMeta(EditorMeta.addToHistory, false));
  }

  void markSynced() {
    if (synced) return;
    synced = true;
    dispatch(state.transaction.setMeta(EditorMeta.init, true).setMeta(EditorMeta.addToHistory, false));
  }

  void initialize() {
    dispatch(state.transaction.setMeta(EditorMeta.init, true).setMeta(EditorMeta.addToHistory, false));
  }

  void reportContentError(Object error, {bool collaboration = false}) {
    contentErrorController.add(ContentErrorEvent(error, collaboration: collaboration));
    if (collaboration) isEditable = false;
  }

  Node? createDocument(Object? content, ContentFormat format, {bool repair = true}) {
    switch (format) {
      case ContentFormat.html:
        return htmlParser.parseDocument(content as String? ?? '');
      case ContentFormat.markdown:
        return MarkdownParser(schema).parse(content as String? ?? '');
      case ContentFormat.json:
        if (content == null) return schema.topNodeType.createAndFill();
        final json = content is List
            ? <String, Object?>{'type': schema.topNodeType.name, 'content': content}
            : (content as Map).cast<String, Object?>();
        final prepared = ContentSanitizer.sanitize(json, schema);
        Node? unchecked;
        try {
          unchecked = schema.nodeFromJson(prepared);
          unchecked.check();
          return unchecked;
        } catch (error) {
          reportContentError(error);
          if (!repair) return null;
          try {
            final html = HtmlSerializer.serializeFragment(unchecked?.content ?? Fragment.empty);
            return htmlParser.parseDocument(html);
          } catch (repairError) {
            reportContentError(repairError);
            return null;
          }
        }
    }
  }

  bool setContent(Object? content, {ContentFormat? format, bool addToHistory = false, bool emitUpdate = true}) {
    final resolved = format ?? (content is String ? ContentFormat.html : ContentFormat.json);
    final document = createDocument(content, resolved);
    if (document == null) return false;
    final transaction = state.transaction.replaceWith(0, state.doc.content.size, document.content);
    transaction.setMeta(EditorMeta.preventUpdate, !emitUpdate);
    if (!addToHistory) transaction.setMeta(EditorMeta.addToHistory, false);
    dispatch(transaction);
    return true;
  }

  void clear() => setContent({'type': schema.topNodeType.name, 'content': [{'type': 'paragraph'}]});

  Map<String, Object?> getJson() => ContentSanitizer.restore(state.doc.toJson());

  String getHtml() => HtmlSerializer.serializeDocument(state.doc);

  String getMarkdown() => MarkdownSerializer.export(state.doc);

  String getRawMarkdown() => MarkdownSerializer.serialize(state.doc);

  String getText({String blockSeparator = '\n\n'}) => TextSerializer.serialize(state.doc, blockSeparator: blockSeparator);

  String get title => state.doc.firstChild?.textContent ?? '';

  static bool isNodeEmpty(Node node) {
    if (node.isText) return node.text!.isEmpty;
    if (node.isAtom || node.isLeaf) return false;
    if (node.content.childCount == 0) return true;
    var empty = true;
    node.content.forEach((child, offset, index) {
      if (empty && !isNodeEmpty(child)) empty = false;
    });
    return empty;
  }

  bool get isEmpty => isNodeEmpty(state.doc);

  bool isActive(String name, [Attrs attributes = const {}]) {
    final markType = schema.marks[name];
    if (markType != null) return isMarkActive(markType, attributes);
    final nodeType = schema.nodes[name];
    if (nodeType == null) return false;
    final selection = state.selection;
    final ranges = <(Node, int, int)>[];
    state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
      if (node.isText) return null;
      final from = selection.from > position ? selection.from : position;
      final to = selection.to < position + node.nodeSize ? selection.to : position + node.nodeSize;
      ranges.add((node, from, to));
      return null;
    });
    final matched = [
      for (final range in ranges)
        if (identical(range.$1.type, nodeType) && attributes.entries.every((entry) => range.$1.attrs[entry.key] == entry.value)) range,
    ];
    if (selection.empty) return matched.isNotEmpty;
    final covered = matched.fold<int>(0, (sum, range) => sum + range.$3 - range.$2);
    return covered >= selection.to - selection.from;
  }

  bool isMarkActive(MarkType type, [Attrs attributes = const {}]) {
    bool matches(Mark mark) => identical(mark.type, type) && attributes.entries.every((entry) => mark.attrs[entry.key] == entry.value);
    final selection = state.selection;
    if (selection.empty) {
      return (state.storedMarks ?? selection.resolvedFrom.marks()).any(matches);
    }
    var selectionRange = 0;
    var markRange = 0;
    state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
      if (!node.isText && node.marks.isEmpty) return null;
      final from = selection.from > position ? selection.from : position;
      final to = selection.to < position + node.nodeSize ? selection.to : position + node.nodeSize;
      selectionRange += to - from;
      if (node.marks.any(matches)) markRange += to - from;
      return null;
    });
    return selectionRange > 0 && markRange >= selectionRange;
  }

  Attrs getAttributes(String name) {
    final markType = schema.marks[name];
    final selection = state.selection;
    if (markType != null) {
      final marks = <Mark>[];
      if (selection.empty) {
        marks.addAll(state.storedMarks ?? const []);
        marks.addAll(selection.resolvedHead.marks());
      } else {
        state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
          marks.addAll(node.marks);
          return null;
        });
      }
      for (final mark in marks) {
        if (identical(mark.type, markType)) return Map.of(mark.attrs);
      }
      return {};
    }
    Node? found;
    state.doc.nodesBetween(selection.from, selection.to, (node, position, parent, index) {
      if (node.type.name == name) found = node;
      return null;
    });
    return found == null ? {} : Map.of(found!.attrs);
  }

  void destroy() {
    if (destroyed) return;
    for (final pluginView in pluginViews) {
      pluginView.destroy?.call();
    }
    for (final extension in extensions) {
      extension.onDestroy?.call(this);
    }
    destroyed = true;
    transactionController.close();
    updateController.close();
    selectionController.close();
    contentErrorController.close();
    focusController.close();
  }
}
