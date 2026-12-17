import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/editor.dart';
import '../state/gap_cursor.dart';
import '../state/state.dart' as pm;
import '../theme/theme.dart';
import '../transform/structure.dart';
import 'editor_view.dart';

class EditorTextInput with TextInputClient, DeltaTextInputClient {
  static const String objectReplacement = '￼';
  static const String androidSentinel = '\n';

  final EditorViewState view;
  TextInputConnection? connection;
  TextEditingValue value = TextEditingValue.empty;
  bool applying = false;
  Offset? floatingOrigin;
  Offset? floatingCaret;

  EditorTextInput(this.view);

  EditorCore get editor => view.editor;

  pm.EditorState get state => editor.state;

  static String get sentinel => mobile ? androidSentinel : '';

  static bool get mobile => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  bool get attached => connection != null && connection!.attached;

  TextInputConfiguration get configuration {
    final theme = (view.mounted ? view.context.getInheritedWidgetOfExactType<FotionTheme>()?.data : null) ?? FotionThemeData.light;
    return TextInputConfiguration(
      inputType: TextInputType.multiline,
      inputAction: TextInputAction.newline,
      enableDeltaModel: true,
      autocorrect: mobile,
      enableSuggestions: mobile,
      textCapitalization: TextCapitalization.sentences,
      keyboardAppearance: theme.brightness,
    );
  }

  void open() {
    if (!attached) {
      connection = TextInput.attach(this, configuration);
      value = computeValue();
      connection!.setEditingState(value);
    }
    if (!view.keyboardSuppressed.value && view.widget.softKeyboard) connection!.show();
  }

  void hide() {
    if (attached) SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  }

  void close() {
    connection?.close();
    connection = null;
  }

  int get blockStart {
    final head = state.selection.resolvedHead;
    return head.parent.inlineContent ? head.start() : -1;
  }

  TextEditingValue computeValue() {
    final selection = state.selection;
    final head = selection.resolvedHead;
    final prefix = sentinel;
    if (!head.parent.inlineContent) {
      return TextEditingValue(text: prefix, selection: TextSelection.collapsed(offset: prefix.length));
    }
    final parent = head.parent;
    final text = prefix + parent.textBetween(0, parent.content.size, null, objectReplacement);
    final start = head.start();
    final headOffset = prefix.length + head.pos - start;
    final anchor = selection.resolvedAnchor;
    final anchorOffset = identical(anchor.parent, parent) ? prefix.length + anchor.pos - start : headOffset;
    final composing = editor.isComposing && value.text == text && value.composing.isValid && value.composing.end <= text.length ? value.composing : TextRange.empty;
    return TextEditingValue(text: text, selection: TextSelection(baseOffset: anchorOffset, extentOffset: headOffset), composing: composing);
  }

  void sync({bool force = false}) {
    if (!attached || applying) return;
    final next = computeValue();
    if (force || next != value) {
      value = next;
      connection!.setEditingState(next);
    }
  }

  void updateGeometry(RenderBox box) {
    if (!attached || !box.attached) return;
    connection!.setEditableSizeAndTransform(box.size, box.getTransformTo(null));
    final caret = view.coordsAtPos(state.selection.head);
    if (caret != null) connection!.setCaretRect(caret.shift(-box.localToGlobal(Offset.zero)));
  }

  int positionOf(int offset) {
    final start = blockStart;
    if (start < 0) return state.selection.from;
    final size = state.selection.resolvedHead.parent.content.size;
    return start + (offset - sentinel.length).clamp(0, size);
  }

  ({int from, int to}) rangeFor(TextRange range) {
    final selection = state.selection;
    final buffer = value.selection;
    if (range.isCollapsed && buffer.isCollapsed && range.start == buffer.baseOffset && !selection.empty) return (from: selection.from, to: selection.to);
    if (blockStart < 0) return (from: selection.from, to: selection.to);
    return (from: positionOf(range.start), to: positionOf(range.end));
  }

  void insert(({int from, int to}) range, String text, bool composing) {
    if (text.isEmpty) return;
    if (state.selection is GapCursor) {
      GapCursorPlugin.insertCompositionContext(editor);
      final selection = state.selection;
      range = (from: selection.from, to: selection.to);
    }
    if (composing) {
      editor.isComposing = true;
      editor.dispatch(state.transaction.insertText(text, range.from, range.to).scrollIntoView());
      return;
    }
    editor.isComposing = false;
    if (text == '\n') {
      if (range.from != range.to && state.selection is! pm.NodeSelection) {
        final selection = state.selection;
        editor.dispatch(selection.from == range.from && selection.to == range.to ? state.transaction.deleteSelection() : state.transaction.delete(range.from, range.to));
      }
      newline();
      return;
    }
    if (text.contains('\n')) {
      editor.dispatch(state.transaction.setSelection(pm.TextSelection.create(state.doc, range.from, range.to)));
      editor.handlePaste(PasteEvent(text: text));
      return;
    }
    editor.handleTextInput(range.from, range.to, text);
  }

  void delete(TextEditingDeltaDeletion delta) {
    final deleted = delta.deletedRange;
    final composing = delta.composing.isValid;
    final selection = state.selection;
    final buffer = value.selection;
    if (deleted.start < sentinel.length) {
      editor.isComposing = false;
      if (!view.keyboard.runKey('Backspace') && deleted.end > sentinel.length) {
        editor.dispatch(state.transaction.delete(positionOf(sentinel.length), positionOf(deleted.end)));
      }
      return;
    }
    if (!selection.empty && buffer.isCollapsed) {
      editor.isComposing = false;
      if (!view.keyboard.runKey('Backspace')) editor.dispatch(state.transaction.deleteSelection());
      return;
    }
    if (!composing) editor.isComposing = false;
    if (!composing && (!selection.empty || blockStart < 0)) {
      if (!view.keyboard.runKey('Backspace')) view.keyboard.deleteCharacter(-1);
      return;
    }
    if (!composing && buffer.isCollapsed && deleted.end == buffer.baseOffset && view.keyboard.runKey('Backspace')) return;
    if (!composing && buffer.isCollapsed && deleted.start == buffer.baseOffset && view.keyboard.runKey('Delete')) return;
    final from = positionOf(deleted.start);
    final to = positionOf(deleted.end);
    if (from < to) editor.dispatch(state.transaction.delete(from, to).scrollIntoView());
  }

  void selectionUpdate(TextSelection selection, TextRange composing) {
    editor.isComposing = composing.isValid && !composing.isCollapsed;
    if (!selection.isValid || blockStart < 0 || (!state.selection.empty && value.selection.isCollapsed)) return;
    final anchor = positionOf(selection.baseOffset);
    final head = positionOf(selection.extentOffset);
    if (anchor == head && !selection.isCollapsed) return;
    final current = state.selection;
    if (current.anchor == anchor && current.head == head) return;
    editor.dispatch(state.transaction.setSelection(pm.TextSelection.create(state.doc, anchor, head)));
  }

  void applyDelta(TextEditingDelta delta) {
    switch (delta) {
      case TextEditingDeltaInsertion():
        insert(rangeFor(TextRange.collapsed(delta.insertionOffset)), delta.textInserted, delta.composing.isValid && !delta.composing.isCollapsed);
      case TextEditingDeltaDeletion():
        delete(delta);
      case TextEditingDeltaReplacement():
        insert(rangeFor(delta.replacedRange), delta.replacementText, delta.composing.isValid && !delta.composing.isCollapsed);
      case TextEditingDeltaNonTextUpdate():
        selectionUpdate(delta.selection, delta.composing);
    }
  }

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> textEditingDeltas) {
    if (!editor.editable) return;
    applying = true;
    try {
      for (final delta in textEditingDeltas) {
        applyDelta(delta);
        value = delta.apply(value);
      }
    } finally {
      applying = false;
    }
    if (textEditingDeltas.any((delta) => delta is! TextEditingDeltaNonTextUpdate)) SchedulerBinding.instance.addPostFrameCallback((duration) => view.scrollToSelection());
    if (!editor.isComposing) value = value.copyWith(composing: TextRange.empty);
    final next = computeValue();
    if (next.text != value.text || next.selection != value.selection) {
      value = next;
      if (attached) connection!.setEditingState(next);
    }
  }

  static TextEditingDelta diff(TextEditingValue previous, TextEditingValue next) {
    if (previous.text == next.text) return TextEditingDeltaNonTextUpdate(oldText: previous.text, selection: next.selection, composing: next.composing);
    var prefix = 0;
    final shortest = previous.text.length < next.text.length ? previous.text.length : next.text.length;
    while (prefix < shortest && previous.text.codeUnitAt(prefix) == next.text.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < shortest - prefix &&
        previous.text.codeUnitAt(previous.text.length - 1 - suffix) == next.text.codeUnitAt(next.text.length - 1 - suffix)) {
      suffix++;
    }
    final removedEnd = previous.text.length - suffix;
    final inserted = next.text.substring(prefix, next.text.length - suffix);
    if (inserted.isEmpty) {
      return TextEditingDeltaDeletion(oldText: previous.text, deletedRange: TextRange(start: prefix, end: removedEnd), selection: next.selection, composing: next.composing);
    }
    if (removedEnd == prefix) {
      return TextEditingDeltaInsertion(oldText: previous.text, textInserted: inserted, insertionOffset: prefix, selection: next.selection, composing: next.composing);
    }
    return TextEditingDeltaReplacement(
      oldText: previous.text,
      replacementText: inserted,
      replacedRange: TextRange(start: prefix, end: removedEnd),
      selection: next.selection,
      composing: next.composing,
    );
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    if (value == this.value) return;
    updateEditingValueWithDeltas([diff(this.value, value)]);
  }

  @override
  TextEditingValue? get currentTextEditingValue => value;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void performAction(TextInputAction action) {
    if (!editor.editable || action == TextInputAction.none || action == TextInputAction.unspecified || action == TextInputAction.newline) return;
    editor.isComposing = false;
    newline();
  }

  void newline() {
    if (view.keyboard.runKey('Enter')) return;
    final position = state.selection.from;
    if (Structure.canSplit(state.doc, position)) editor.dispatch(state.transaction.split(position));
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {
    switch (point.state) {
      case FloatingCursorDragState.Start:
        floatingOrigin = point.offset ?? Offset.zero;
        floatingCaret = view.coordsAtPos(state.selection.head)?.center;
      case FloatingCursorDragState.Update:
        final origin = floatingOrigin;
        final caret = floatingCaret;
        if (origin == null || caret == null) return;
        final hit = view.posAtCoords(caret + point.offset! - origin);
        if (hit == null) return;
        final selection = pm.Selection.near(state.doc.resolve(hit.position));
        if (selection.eq(state.selection)) return;
        editor.dispatch(state.transaction.setSelection(selection).scrollIntoView());
      case FloatingCursorDragState.End:
        floatingOrigin = null;
        floatingCaret = null;
    }
  }

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    connection = null;
    editor.isComposing = false;
  }

  @override
  void performSelector(String selectorName) {
    switch (selectorName) {
      case 'deleteBackward:':
        if (!view.keyboard.runKey('Backspace')) view.keyboard.deleteCharacter(-1);
      case 'deleteForward:':
        if (!view.keyboard.runKey('Delete')) view.keyboard.deleteCharacter(1);
      case 'insertNewline:':
        view.keyboard.runKey('Enter');
    }
  }
}
