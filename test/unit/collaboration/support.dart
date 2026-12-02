import 'package:fotion/src/collaboration/cursor.dart';
import 'package:fotion/src/collaboration/local_sync.dart';
import 'package:fotion/src/collaboration/options.dart';
import 'package:fotion/src/collaboration/plugins.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';

class CollaborationSchema {
  static const AttributeSpec identifier = AttributeSpec(defaultValue: null);

  static const Map<String, NodeSpec> nodes = {
    'doc': NodeSpec(content: 'block+'),
    'paragraph': NodeSpec(content: 'inline*', group: 'block', attrs: {'id': identifier}),
    'heading': NodeSpec(content: 'inline*', group: 'block', attrs: {'id': identifier, 'level': AttributeSpec(defaultValue: 1)}),
    'bulletList': NodeSpec(content: 'listItem+', group: 'block', attrs: {'id': identifier}),
    'listItem': NodeSpec(content: 'paragraph block*', attrs: {'id': identifier}),
    'chart': NodeSpec(
      group: 'block',
      atom: true,
      attrs: {
        'id': identifier,
        'series': AttributeSpec(defaultValue: []),
      },
    ),
    'text': NodeSpec(group: 'inline'),
  };

  static const Map<String, MarkSpec> marks = {
    'bold': MarkSpec(),
    'link': MarkSpec(attrs: {'href': AttributeSpec(), 'target': AttributeSpec(defaultValue: null)}, inclusive: false),
    'comment': MarkSpec(attrs: {'id': AttributeSpec(defaultValue: null)}, excludes: ''),
  };

  static final Schema modern = Schema(SchemaSpec(nodes: nodes, marks: marks));

  static final Schema legacy = Schema(SchemaSpec(nodes: {...nodes}..remove('chart'), marks: marks));

  static Map<String, Object?> paragraph(String text, [String? id]) => {
    'type': 'paragraph',
    if (id != null) 'attrs': {'id': id},
    if (text.isNotEmpty)
      'content': [
        {'type': 'text', 'text': text},
      ],
  };

  static Map<String, Object?> document(List<Map<String, Object?>> content) => {'type': 'doc', 'content': content};

  static final Map<String, Object?> rich = document([
    {
      'type': 'heading',
      'attrs': {'id': 'b-01', 'level': 3},
      'content': [
        {'type': 'text', 'text': 'Title'},
      ],
    },
    {
      'type': 'paragraph',
      'attrs': {'id': 'b-02'},
      'content': [
        {'type': 'text', 'text': 'Plain '},
        {
          'type': 'text',
          'marks': [
            {'type': 'bold'},
          ],
          'text': 'bold',
        },
        {'type': 'text', 'text': ' '},
        {
          'type': 'text',
          'marks': [
            {
              'type': 'link',
              'attrs': {'href': 'https://example.com', 'target': null},
            },
          ],
          'text': 'link',
        },
        {
          'type': 'text',
          'marks': [
            {
              'type': 'comment',
              'attrs': {'id': 'c-1'},
            },
            {
              'type': 'comment',
              'attrs': {'id': 'c-2'},
            },
          ],
          'text': ' both',
        },
      ],
    },
    {
      'type': 'chart',
      'attrs': {
        'id': 'b-03',
        'series': [
          {
            'label': 'a',
            'values': [1, 2.5, null],
          },
          [true, 'x'],
        ],
      },
    },
    {
      'type': 'bulletList',
      'attrs': {'id': 'b-04'},
      'content': [
        {
          'type': 'listItem',
          'attrs': {'id': 'b-05'},
          'content': [CollaborationSchema.paragraph('item', 'b-06')],
        },
      ],
    },
    {
      'type': 'paragraph',
      'attrs': {'id': null},
    },
  ]);
}

class FakeView implements EditorViewInterface {
  @override
  EditorState state;
  final List<PluginView> pluginViews = [];
  final List<Transaction> dispatched = [];
  bool destroyed = false;

  FakeView(this.state) {
    for (final plugin in state.plugins) {
      final create = plugin.spec.view;
      if (create != null) pluginViews.add(create(this));
    }
  }

  @override
  void dispatch(Transaction transaction) {
    if (destroyed) return;
    dispatched.add(transaction);
    final previous = state;
    state = state.apply(transaction);
    for (final pluginView in List.of(pluginViews)) {
      pluginView.update?.call(this, previous);
    }
  }

  @override
  bool get editable => state.plugins.every((plugin) => plugin.props.editable?.call(state) ?? true);

  @override
  bool get composing => false;

  @override
  bool endOfTextblock(String direction) => false;

  void destroy() {
    destroyed = true;
    for (final pluginView in pluginViews) {
      pluginView.destroy?.call();
    }
    pluginViews.clear();
  }
}

class PeerEditor {
  final LocalPeer peer;
  final CollaborationPlugins collaboration;
  final FakeView view;

  PeerEditor(this.peer, this.collaboration, this.view);

  static PeerEditor create(
    LocalPeer peer, {
    Schema? schema,
    String name = 'User',
    String field = 'doc',
    void Function(Object error)? onContentError,
    int Function()? clock,
  }) {
    final effectiveSchema = schema ?? CollaborationSchema.modern;
    final collaboration = CollaborationPlugins.create(
      CollaborationOptions(
        document: peer.document,
        awareness: peer.awareness,
        field: field,
        user: CollaborationUser(name: name, color: '#2383e2', kind: 'WEB'),
      ),
      onContentError: onContentError,
      clock: clock,
    );
    final state = EditorState.create(EditorStateConfig(schema: effectiveSchema, plugins: collaboration.plugins));
    return PeerEditor(peer, collaboration, FakeView(state));
  }

  EditorState get state => view.state;

  Map<String, Object?> get json => state.doc.toJson();

  List<String> get texts => [for (final child in state.doc.children) child.textContent];

  void setContent(Map<String, Object?> json, {bool addToHistory = true}) {
    final node = Node.fromJson(state.schema, json);
    view.dispatch(
      state.transaction
        ..replaceWith(0, state.doc.content.size, node.content)
        ..setMeta('addToHistory', addToHistory),
    );
  }

  int positionAfter(String text, [int? offset]) {
    int? found;
    state.doc.descendants((node, position, parent, index) {
      if (found != null) return false;
      final start = node.isText ? node.text!.indexOf(text) : -1;
      if (start >= 0) found = position + start + (offset ?? text.length);
      return true;
    });
    if (found == null) throw StateError('Text $text not found');
    return found!;
  }

  void placeCursor(String text, [int? offset]) {
    view.dispatch(state.transaction..setSelection(TextSelection.create(state.doc, positionAfter(text, offset))));
  }

  void insertText(String text) {
    view.dispatch(state.transaction..insertText(text));
  }

  bool undo() => collaboration.undo(state, view.dispatch, view);

  bool redo() => collaboration.redo(state, view.dispatch, view);

  List<RemoteCaret> get carets => collaboration.remoteCarets(state);

  void destroy() {
    view.destroy();
  }
}
