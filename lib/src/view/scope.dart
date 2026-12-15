import 'package:flutter/widgets.dart';

import '../api/nodes.dart';
import '../core/editor.dart';
import '../core/origin.dart';
import '../extensions/ui.dart';
import '../extensions/upload.dart';
import '../model/model.dart';
import '../theme/theme.dart';
import 'editor_view.dart';

typedef FotionBlockBuilder = Widget Function(BuildContext context, FotionBlockController block);

class FotionUploadTask {
  final UploadTask task;
  final ValueNotifier<double> progress;

  FotionUploadTask(this.task) : progress = ValueNotifier(task.progress) {
    task.listeners.add((value) => progress.value = value);
  }

  Future<UploadResult> get future => task.future;

  void abort() => task.abort();
}

class BlockPopover {
  final FotionBlockController block;

  const BlockPopover(this.block);

  UiStorage get ui => UiStorage.of(block.editor);

  bool get isOpen {
    final position = block.getPos();
    return position != null && ui.popoverPosition == position;
  }

  void open() {
    if (EditorViewState.touchPlatform) block.editor.blur();
    ui.togglePopover(block.editor, block.getPos);
  }

  void close() {
    if (isOpen) ui.togglePopover(block.editor, null);
  }

  void toggle() => isOpen ? close() : open();
}

class FotionBlockController {
  final EditorCore editor;
  final Node node;
  final int position;
  final bool selected;
  final Widget Function(BuildContext context)? contentBuilder;
  final TextStyle textStyle;
  final EdgeInsets textPadding;

  const FotionBlockController({
    required this.editor,
    required this.node,
    required this.position,
    this.selected = false,
    this.contentBuilder,
    this.textStyle = const TextStyle(),
    this.textPadding = EdgeInsets.zero,
  });

  Attrs get attrs => node.attrs;

  String get type => node.type.name;

  bool get editable => editor.editable;

  bool get remote => ChangeOrigin.last(editor.state) == ChangeOrigin.remote;

  BlockPopover get popover => BlockPopover(this);

  int? getPos() {
    final document = editor.state.doc;
    if (position < document.content.size) {
      final current = document.nodeAt(position);
      if (current != null && (identical(current, node) || current.type == node.type && current.attrs['id'] == node.attrs['id'])) return position;
    }
    final id = node.attrs['id'];
    if (id is String && id.isNotEmpty) return NodeApi.findIn(document, id, 'id')?.position;
    return null;
  }

  Node? get currentNode {
    final current = getPos();
    return current == null ? null : editor.state.doc.nodeAt(current);
  }

  bool update(Attrs attributes, {bool history = true}) {
    final current = getPos();
    final latest = currentNode;
    if (current == null || latest == null) return false;
    final transaction = editor.state.transaction.setNodeMarkup(current, null, {...latest.attrs, ...attributes});
    if (!history) transaction.setMeta(EditorMeta.addToHistory, false);
    editor.dispatch(transaction);
    return true;
  }

  bool remove({bool history = true}) {
    final current = getPos();
    final latest = currentNode;
    if (current == null || latest == null) return false;
    final transaction = editor.state.transaction.delete(current, current + latest.nodeSize).setMeta(EditorMeta.allowLocked, true);
    if (!history) transaction.setMeta(EditorMeta.addToHistory, false);
    editor.dispatch(transaction);
    return true;
  }

  bool replaceWith(Object content, {bool history = true}) {
    final current = getPos();
    final latest = currentNode;
    if (current == null || latest == null) return false;
    final nodes = NodeApi(editor).contentToNodes(content);
    final transaction = editor.state.transaction.replaceWith(current, current + latest.nodeSize, nodes).setMeta(EditorMeta.allowLocked, true);
    if (!history) transaction.setMeta(EditorMeta.addToHistory, false);
    editor.dispatch(transaction);
    return true;
  }

  FotionUploadTask upload(UploadFile file, UploadKind kind) => FotionUploadTask(Uploader.of(editor).start(file, kind));
}

class FotionBlockScope extends InheritedWidget {
  final FotionBlockController controller;

  const FotionBlockScope({super.key, required this.controller, required super.child});

  static FotionBlockController? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FotionBlockScope>()?.controller;

  static FotionBlockController of(BuildContext context) {
    final controller = maybeOf(context);
    if (controller == null) throw FlutterError('FotionBlockScope.of() called outside of a fotion block builder');
    return controller;
  }

  @override
  bool updateShouldNotify(FotionBlockScope oldWidget) {
    final previous = oldWidget.controller;
    return !identical(previous.node, controller.node) ||
        previous.position != controller.position ||
        previous.selected != controller.selected ||
        previous.editor != controller.editor ||
        previous.contentBuilder != controller.contentBuilder;
  }
}

class FotionBlockContent extends StatelessWidget {
  const FotionBlockContent({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = FotionBlockScope.of(context);
    return controller.contentBuilder?.call(context) ?? const SizedBox.shrink();
  }
}

class FotionBlockText extends StatelessWidget {
  final InlineSpan text;

  const FotionBlockText(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final controller = FotionBlockScope.of(context);
    return Padding(
      padding: controller.textPadding,
      child: DefaultTextStyle.merge(
        style: const TextStyle(height: FotionThemeData.inlineLineHeight),
        child: RichText(text: TextSpan(style: controller.textStyle, children: [text]), textScaler: MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling),
      ),
    );
  }
}
