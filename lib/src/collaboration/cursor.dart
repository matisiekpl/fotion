import 'dart:async';
import 'dart:math' as math;

import '../state/state.dart';
import 'options.dart';
import 'position.dart';
import 'sync.dart';
import 'yjs/yjs.dart' hide Transaction;

class RemoteCaret {
  final int clientID;
  final Map<String, Object?> user;
  final int anchor;
  final int head;

  const RemoteCaret(this.clientID, this.user, this.anchor, this.head);

  int get from => math.min(anchor, head);

  int get to => math.max(anchor, head);

  String get name => user['name'] as String;

  String get color => user['color'] as String;

  String get label => CaretLabel.text(user);
}

class CollaborationCarets {
  static final PluginKey<List<RemoteCaret>> key = PluginKey<List<RemoteCaret>>('yjs-cursor');
  static final RegExp validColor = RegExp(r'^#[0-9a-fA-F]{6}$');

  final Awareness awareness;
  final CollaborationUser user;
  final String cursorField;
  bool focused = true;
  CaretPublisher? publisher;

  CollaborationCarets(this.awareness, {this.user = CollaborationUser.anonymous, this.cursorField = 'cursor'}) {
    if (cursorField == 'lastSelection') throw ArgumentError('"lastSelection" is reserved and cannot be the cursor field');
  }

  List<RemoteCaret> carets(EditorState state) => key.getState(state) ?? const [];

  List<Map<String, Object?>> get users => [
    for (final entry in awareness.getStates().entries) {'clientId': entry.key, ...?(entry.value['user'] as Map?)?.cast<String, Object?>()},
  ];

  void setFocused(bool value) {
    focused = value;
    publisher?.update();
  }

  void updateUser(CollaborationUser user) {
    awareness.setLocalStateField('user', user.toJson());
  }

  List<RemoteCaret> compute(EditorState state) {
    final binding = SyncPlugin.key.getState(state)?.binding;
    if (binding == null || binding.invalidContentError != null || binding.mapping.isEmpty) return const [];
    final carets = <RemoteCaret>[];
    awareness.getStates().forEach((clientID, awarenessState) {
      final cursor = awarenessState['cursor'];
      if (clientID == binding.document.clientID || cursor is! Map) return;
      final user = <String, Object?>{...?(awarenessState['user'] as Map?)?.cast<String, Object?>()};
      user['color'] ??= '#ffa500';
      user['name'] ??= 'User: $clientID';
      final color = user['color'];
      if (user['name'] is! String || color is! String) return;
      if (!validColor.hasMatch(color)) user['color'] = 'transparent';
      final anchor = binding.absolutePosition(RelativePosition.fromJson((cursor['anchor'] as Map).cast<String, Object?>()));
      final head = binding.absolutePosition(RelativePosition.fromJson((cursor['head'] as Map).cast<String, Object?>()));
      if (anchor == null || head == null) return;
      final maximum = math.max(state.doc.content.size - 1, 0);
      carets.add(RemoteCaret(clientID, user, math.min(anchor, maximum), math.min(head, maximum)));
    });
    return carets;
  }

  Plugin<List<RemoteCaret>> plugin() {
    return Plugin<List<RemoteCaret>>(
      PluginSpec<List<RemoteCaret>>(
        key: key,
        state: StateField<List<RemoteCaret>>(
          init: (config, instance) => compute(instance),
          apply: (transaction, value, oldState, newState) {
            final isRemoteChange = SyncPlugin.key.getState(newState)?.isChangeOrigin ?? false;
            if (transaction.docChanged && !isRemoteChange && StructuralPositions.isStructuralTransaction(transaction, oldState.doc)) {
              return const [];
            }
            if (isRemoteChange || transaction.getMeta(key) == true) return compute(newState);
            if (!transaction.docChanged) return value;
            return [
              for (final caret in value)
                RemoteCaret(caret.clientID, caret.user, transaction.mapping.map(caret.anchor), transaction.mapping.map(caret.head)),
            ];
          },
        ),
        view: (view) {
          awareness.setLocalStateField('user', user.toJson());
          final created = CaretPublisher(this, view);
          publisher = created;
          return PluginView(
            update: (view, previousState) => created.update(),
            destroy: () {
              created.destroy();
              if (identical(publisher, created)) publisher = null;
            },
          );
        },
      ),
    );
  }
}

class CaretPublisher {
  final CollaborationCarets carets;
  final EditorViewInterface view;
  final String? field;
  Map<String, Object?>? publishedCursor;
  Map<String, Object?>? publishedEntry;
  bool scheduled = false;
  bool destroyed = false;

  CaretPublisher(this.carets, this.view) : field = rootField(view.state) {
    carets.awareness.onChange.add(awarenessChanged);
  }

  static String? rootField(EditorState state) {
    final fragment = SyncPlugin.key.getState(state)?.fragment;
    return fragment != null && fragment.item == null ? fragment.document!.findRootTypeKey(fragment) : null;
  }

  Awareness get awareness => carets.awareness;

  String get cursorField => carets.cursorField;

  void awarenessChanged(AwarenessChange change) {
    if (scheduled || destroyed) return;
    scheduled = true;
    scheduleMicrotask(() {
      scheduled = false;
      if (!destroyed) view.dispatch(view.state.transaction..setMeta(CollaborationCarets.key, true));
    });
  }

  void publish(Map<String, Object?> current, Map<String, Object?> selection, bool focused, Object? cursor) {
    final field = this.field;
    if (field == null) {
      if (!identical(cursor, current[cursorField])) awareness.setLocalStateField(cursorField, cursor);
      return;
    }
    final entry = <String, Object?>{...selection, 'time': awareness.clock(), 'focused': focused};
    publishedEntry = entry;
    final lastSelection = current['lastSelection'];
    awareness.setLocalState({
      ...current,
      cursorField: cursor,
      'lastSelection': {if (lastSelection is Map) ...lastSelection.cast<String, Object?>(), field: entry},
    });
  }

  void release(Map<String, Object?> current) {
    final cursor = publishedCursor;
    if (cursor == null) return;
    final currentCursor = current[cursorField];
    final ownsCursor = identical(currentCursor, cursor);
    final lastSelection = current['lastSelection'];
    final ownsEntry = field != null && lastSelection is Map && identical(lastSelection[field], publishedEntry);
    if (ownsEntry) {
      publish(current, cursor, false, ownsCursor ? null : currentCursor);
    } else if (ownsCursor) {
      awareness.setLocalStateField(cursorField, null);
    }
    publishedCursor = null;
    publishedEntry = null;
  }

  static bool sameSelection(Object? cursor, Map<String, Object?> selection) =>
      cursor is Map &&
      RelativePosition.compare(
        RelativePosition.fromJson((cursor['anchor'] as Map).cast<String, Object?>()),
        RelativePosition.fromJson(selection['anchor'] as Map<String, Object?>),
      ) &&
      RelativePosition.compare(
        RelativePosition.fromJson((cursor['head'] as Map).cast<String, Object?>()),
        RelativePosition.fromJson(selection['head'] as Map<String, Object?>),
      );

  void update() {
    final binding = SyncPlugin.key.getState(view.state)?.binding;
    final localState = awareness.getLocalState();
    if (binding == null || binding.invalidContentError != null) {
      if (localState != null) release(localState);
      return;
    }
    if (localState == null) return;
    if (!carets.focused) {
      release(localState);
      return;
    }
    final selection = view.state.selection;
    final cursor = <String, Object?>{
      'anchor': binding.relativePosition(selection.anchor).toJson(),
      'head': binding.relativePosition(selection.head).toJson(),
    };
    final current = localState[cursorField];
    if (identical(current, publishedCursor) && sameSelection(current, cursor)) return;
    publishedCursor = cursor;
    publish(localState, cursor, true, cursor);
  }

  void destroy() {
    destroyed = true;
    awareness.onChange.remove(awarenessChanged);
    final localState = awareness.getLocalState();
    if (publishedCursor != null && localState != null) release(localState);
  }
}
