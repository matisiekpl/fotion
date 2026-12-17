import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/editor.dart';
import '../extensions/ui.dart';
import '../format/html_serializer.dart';
import '../format/text_serializer.dart';
import '../input/platform.dart';
import '../state/state.dart' as pm;
import 'editor_view.dart';
import 'services.dart';

enum CaretUnit { character, word, line, document }

class EditorKeyboard {
  static const Map<String, String> names = {
    'Enter': 'Enter',
    'Numpad Enter': 'Enter',
    'Backspace': 'Backspace',
    'Delete': 'Delete',
    'Tab': 'Tab',
    'Escape': 'Escape',
    'Arrow Up': 'ArrowUp',
    'Arrow Down': 'ArrowDown',
    'Arrow Left': 'ArrowLeft',
    'Arrow Right': 'ArrowRight',
    'Home': 'Home',
    'End': 'End',
    'Page Up': 'PageUp',
    'Page Down': 'PageDown',
  };

  static final Set<LogicalKeyboardKey> modifierKeys = {
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.fn,
  };

  final EditorViewState view;

  EditorKeyboard(this.view);

  EditorCore get editor => view.editor;

  pm.EditorState get state => editor.state;

  static KeyboardPlatform platformOf(TargetPlatform platform) => switch (platform) {
        TargetPlatform.macOS || TargetPlatform.iOS => KeyboardPlatform.apple,
        TargetPlatform.windows => KeyboardPlatform.windows,
        _ => KeyboardPlatform.other,
      };

  static void configurePlatform() => KeyboardPlatformSettings.current = platformOf(defaultTargetPlatform);

  static pm.EditorKeyEvent? eventFor(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final label = event.logicalKey.keyLabel;
    var key = names[label];
    String? base;
    if (event.logicalKey == LogicalKeyboardKey.space) key = ' ';
    if (key == null) {
      if (label.length == 1) {
        base = label.toLowerCase();
        key = keyboard.isShiftPressed ? label.toUpperCase() : base;
      } else if (event.character != null && event.character!.length == 1) {
        key = event.character;
      } else {
        return null;
      }
    }
    return pm.EditorKeyEvent(
      key!,
      shiftKey: keyboard.isShiftPressed,
      altKey: keyboard.isAltPressed,
      ctrlKey: keyboard.isControlPressed,
      metaKey: keyboard.isMetaPressed,
      baseKey: base,
    );
  }

  bool isSpecial(String key) => names.containsValue(key);

  KeyEventResult handle(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus || event is KeyUpEvent || modifierKeys.contains(event.logicalKey)) return KeyEventResult.ignored;
    final mapped = eventFor(event);
    if (mapped == null) return KeyEventResult.ignored;
    final command = mapped.metaKey || mapped.ctrlKey || (mapped.altKey && isSpecial(mapped.key));
    final special = isSpecial(mapped.key);
    if (!special && !command) return KeyEventResult.ignored;
    if (event is KeyDownEvent || event is KeyRepeatEvent) return process(mapped) ? KeyEventResult.handled : KeyEventResult.ignored;
    return KeyEventResult.ignored;
  }

  bool process(pm.EditorKeyEvent event) {
    for (final handler in view.keyHandlers.reversed.toList()) {
      if (handler(event)) return true;
    }
    if (event.key == 'Escape') {
      final ui = UiStorage.of(editor);
      if (ui.popoverPosition != null) {
        ui.togglePopover(editor, null);
        return true;
      }
    }
    view.touchSelection = false;
    if (editor.handleKeyDown(event)) return true;
    if (clipboard(event)) return true;
    if (move(event)) return true;
    if (!editor.editable) return false;
    if (event.key == 'Backspace' || event.key == 'Delete') {
      final direction = event.key == 'Backspace' ? -1 : 1;
      final unit = KeyboardPlatformSettings.isApple ? (event.metaKey ? CaretUnit.line : (event.altKey ? CaretUnit.word : CaretUnit.character)) : (event.ctrlKey ? CaretUnit.word : CaretUnit.character);
      final head = state.selection.resolvedHead;
      if (unit != CaretUnit.character && state.selection.empty && head.parent.inlineContent) {
        if ((direction < 0 ? head.parentOffset > 0 : head.parentOffset < head.parent.content.size) && horizontal(direction, unit, true)) {
          editor.dispatch(state.transaction.deleteSelection().scrollIntoView());
          return true;
        }
        if (runKey(event.key)) return true;
      }
      deleteCharacter(direction);
      return true;
    }
    return event.key == 'Enter';
  }

  bool runKey(String key) => editor.handleKeyDown(pm.EditorKeyEvent(key));

  bool deleteCharacter(int direction) {
    final selection = state.selection;
    if (!selection.empty) {
      editor.dispatch(state.transaction.deleteSelection().scrollIntoView());
      return true;
    }
    final head = selection.resolvedHead;
    if (!head.parent.inlineContent) return false;
    final text = head.parent.textBetween(0, head.parent.content.size, null, '￼');
    final offset = head.parentOffset;
    if (direction < 0 && offset > 0) {
      final length = offset > 1 && isLowSurrogate(text.codeUnitAt(offset - 1)) && isHighSurrogate(text.codeUnitAt(offset - 2)) ? 2 : 1;
      editor.dispatch(state.transaction.delete(head.pos - length, head.pos).scrollIntoView());
      return true;
    }
    if (direction > 0 && offset < text.length) {
      final length = offset + 1 < text.length && isHighSurrogate(text.codeUnitAt(offset)) && isLowSurrogate(text.codeUnitAt(offset + 1)) ? 2 : 1;
      editor.dispatch(state.transaction.delete(head.pos, head.pos + length).scrollIntoView());
      return true;
    }
    return false;
  }

  static bool isHighSurrogate(int code) => code >= 0xD800 && code <= 0xDBFF;

  static bool isLowSurrogate(int code) => code >= 0xDC00 && code <= 0xDFFF;

  bool clipboard(pm.EditorKeyEvent event) {
    final modifier = KeyboardPlatformSettings.isApple ? event.metaKey : event.ctrlKey;
    if (!modifier || event.altKey) return false;
    switch (event.baseKey ?? event.key.toLowerCase()) {
      case 'c':
        return copy();
      case 'x':
        if (!copy() || !editor.editable) return false;
        if (!runKey('Backspace')) editor.dispatch(state.transaction.deleteSelection());
        return true;
      case 'v':
        if (!editor.editable) return false;
        paste();
        return true;
    }
    return false;
  }

  FotionClipboardData? selectionData() {
    final selection = state.selection;
    if (selection.empty) return null;
    final slice = selection.content();
    return FotionClipboardData(html: HtmlSerializer.serializeFragment(slice.content), text: TextSerializer.between(state.doc, selection.from, selection.to));
  }

  bool copy() {
    final data = selectionData();
    if (data == null) return false;
    view.widget.services.clipboardWriter(data);
    return true;
  }

  Future<bool> paste() async {
    final data = await view.widget.services.clipboardReader();
    if (!view.mounted) return false;
    return editor.handlePaste(PasteEvent(html: data.html, text: data.text, files: data.files));
  }

  void apply(pm.Selection selection) {
    editor.dispatch(state.transaction.setSelection(selection).scrollIntoView());
  }

  bool move(pm.EditorKeyEvent event) {
    final apple = KeyboardPlatformSettings.isApple;
    final extend = event.shiftKey;
    switch (event.key) {
      case 'ArrowLeft' || 'ArrowRight':
        final direction = event.key == 'ArrowLeft' ? -1 : 1;
        final unit = apple
            ? (event.metaKey ? CaretUnit.line : (event.altKey ? CaretUnit.word : CaretUnit.character))
            : (event.ctrlKey ? CaretUnit.word : CaretUnit.character);
        return horizontal(direction, unit, extend);
      case 'ArrowUp' || 'ArrowDown':
        final direction = event.key == 'ArrowUp' ? -1 : 1;
        if (apple && event.metaKey) return boundary(direction, CaretUnit.document, extend);
        return vertical(direction, extend);
      case 'Home' || 'End':
        final direction = event.key == 'Home' ? -1 : 1;
        return boundary(direction, event.ctrlKey || event.metaKey ? CaretUnit.document : CaretUnit.line, extend);
    }
    return false;
  }

  pm.Selection extendTo(int head, bool extend) {
    final document = state.doc;
    if (!extend) return pm.TextSelection.create(document, head);
    return pm.TextSelection.between(state.selection.resolvedAnchor, document.resolve(head));
  }

  bool boundary(int direction, CaretUnit unit, bool extend) {
    final document = state.doc;
    if (unit == CaretUnit.document) {
      final target = direction < 0 ? pm.Selection.atStart(document) : pm.Selection.atEnd(document);
      apply(extend ? pm.TextSelection.between(state.selection.resolvedAnchor, target.resolvedHead) : target);
      return true;
    }
    final head = state.selection.resolvedHead;
    final block = view.registry.textBlockAt(head.pos);
    if (block == null || !block.hasSize) return false;
    final offset = direction < 0 ? block.lineStart(head.parentOffset) : block.lineEnd(head.parentOffset);
    apply(extendTo(block.contentStart + offset, extend));
    return true;
  }

  pm.Selection? findVisible(int position, int direction) {
    var found = pm.Selection.findFrom(state.doc.resolve(position), direction);
    while (found != null) {
      final from = found.resolvedFrom;
      int? hidden;
      for (var depth = 2; depth <= from.depth && hidden == null; depth++) {
        if (from.node(depth).type.name == 'detailsContent' && !editor.isToggleOpen(from.before(depth - 1))) hidden = depth;
      }
      if (hidden == null) return found;
      found = pm.Selection.findFrom(state.doc.resolve(direction < 0 ? from.before(hidden) : from.after(hidden)), direction);
    }
    return null;
  }

  bool horizontal(int direction, CaretUnit unit, bool extend) {
    final selection = state.selection;
    final document = state.doc;
    if (unit == CaretUnit.line) return boundary(direction, unit, extend);
    if (!extend && !selection.empty && selection is! pm.NodeSelection && unit == CaretUnit.character) {
      apply(pm.Selection.near(document.resolve(direction < 0 ? selection.from : selection.to), direction));
      return true;
    }
    if (selection is pm.NodeSelection && !extend) {
      final found = findVisible(direction < 0 ? selection.from : selection.to, direction);
      if (found != null) apply(found);
      return true;
    }
    final head = selection.resolvedHead;
    if (head.parent.inlineContent) {
      final offset = head.parentOffset;
      final size = head.parent.content.size;
      int? target;
      if (unit == CaretUnit.word) {
        final block = view.registry.textBlockAt(head.pos);
        if (block != null && block.hasSize && (direction < 0 ? offset > 0 : offset < size)) {
          var range = block.wordAt(direction < 0 ? offset - 1 : offset);
          if (direction < 0 && range.start == offset && offset > 0) range = block.wordAt(offset - 1);
          if (direction > 0 && range.end == offset && offset < size) range = block.wordAt(offset + 1);
          target = head.start() + (direction < 0 ? range.start : range.end);
        }
      } else if (direction < 0 ? offset > 0 : offset < size) {
        final text = head.parent.textBetween(0, size, null, '￼');
        var length = 1;
        if (direction < 0 && offset > 1 && isLowSurrogate(text.codeUnitAt(offset - 1))) length = 2;
        if (direction > 0 && offset + 1 < size && isHighSurrogate(text.codeUnitAt(offset))) length = 2;
        target = head.pos + direction * length;
      }
      if (target != null) {
        apply(extendTo(target, extend));
        return true;
      }
    }
    final edge = head.depth > 0 ? (direction < 0 ? head.before() : head.after()) : head.pos;
    final found = findVisible(edge, direction);
    if (found == null) return true;
    apply(extend ? pm.TextSelection.between(selection.resolvedAnchor, found.resolvedHead) : found);
    return true;
  }

  bool vertical(int direction, bool extend) {
    final selection = state.selection;
    final head = selection.resolvedHead;
    final caret = view.coordsAtPos(selection is pm.NodeSelection ? (direction < 0 ? selection.from : selection.to) : head.pos);
    if (caret == null) return false;
    view.goalColumn ??= caret.left;
    final column = view.goalColumn!;
    int? target;
    if (selection is! pm.NodeSelection && head.parent.inlineContent && !view.endOfTextblock(direction < 0 ? 'up' : 'down')) {
      final hit = view.posAtCoords(Offset(column, direction < 0 ? caret.top - 2 : caret.bottom + 2));
      target = hit?.position;
    } else {
      final edge = selection is pm.NodeSelection ? (direction < 0 ? selection.from : selection.to) : (head.depth > 0 ? (direction < 0 ? head.before() : head.after()) : head.pos);
      var found = findVisible(edge, direction);
      while (found is pm.NodeSelection && found.node.type.name == 'horizontalRule') {
        final next = findVisible(direction < 0 ? found.from : found.to, direction);
        if (next == null) break;
        found = next;
      }
      if (found == null) {
        target = direction < 0 ? head.start() : head.end();
      } else if (found is! pm.TextSelection) {
        view.keepGoal = true;
        apply(extend ? pm.TextSelection.between(selection.resolvedAnchor, found.resolvedHead) : found);
        view.keepGoal = false;
        return true;
      } else {
        final block = view.registry.textBlockAt(found.head);
        if (block != null && block.hasSize) {
          final line = block.caretRect(direction < 0 ? block.length : 0);
          final local = Offset(block.globalToLocal(Offset(column, 0)).dx, line.center.dy);
          target = block.contentStart + block.offsetAt(local);
        } else {
          target = found.head;
        }
      }
    }
    if (target == null) return false;
    view.keepGoal = true;
    apply(extendTo(target, extend));
    view.keepGoal = false;
    return true;
  }
}
