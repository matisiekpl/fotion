import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../extensions/block_selection.dart';
import '../extensions/ui.dart';
import '../state/state.dart' as pm;
import 'editor_view.dart';

class EditorTapRecognizer extends TapAndPanGestureRecognizer {
  final bool Function(PointerEvent event) allow;

  EditorTapRecognizer({required this.allow, super.debugOwner});

  @override
  bool isPointerAllowed(PointerEvent event) => allow(event) && super.isPointerAllowed(event);
}

class EditorLongPressRecognizer extends LongPressGestureRecognizer {
  final bool Function(PointerEvent event) allow;

  EditorLongPressRecognizer({required this.allow, super.debugOwner}) : super(supportedDevices: {PointerDeviceKind.touch, PointerDeviceKind.stylus});

  @override
  bool isPointerAllowed(PointerDownEvent event) => allow(event) && super.isPointerAllowed(event);
}

class EditorGestures {
  final EditorViewState view;
  bool clickStopped = false;
  int? dragAnchor;
  PointerDeviceKind lastKind = PointerDeviceKind.mouse;

  EditorGestures(this.view);

  pm.EditorState get state => view.editor.state;

  bool allow(PointerEvent event) {
    if (view.stoppedPointers.contains(event.pointer)) return false;
    clickStopped = view.clickStoppedPointers.contains(event.pointer);
    return true;
  }

  void pointerDown(PointerDownEvent event) {
    final stopped = view.stoppedPointers.remove(event.pointer);
    view.clickStoppedPointers.remove(event.pointer);
    final ui = UiStorage.of(view.editor);
    if (!stopped && ui.popoverPosition != null) ui.togglePopover(view.editor, null);
  }

  Map<Type, GestureRecognizerFactory> get recognizers => {
        EditorTapRecognizer: GestureRecognizerFactoryWithHandlers<EditorTapRecognizer>(
          () => EditorTapRecognizer(allow: allow, debugOwner: this),
          (recognizer) {
            recognizer
              ..dragStartBehavior = DragStartBehavior.down
              ..onTapDown = tapDown
              ..onTapUp = tapUp
              ..onDragStart = dragStart
              ..onDragUpdate = dragUpdate
              ..onDragEnd = dragEnd;
          },
        ),
        EditorLongPressRecognizer: GestureRecognizerFactoryWithHandlers<EditorLongPressRecognizer>(
          () => EditorLongPressRecognizer(allow: allow, debugOwner: this),
          (recognizer) => recognizer
            ..onLongPressStart = longPress
            ..onLongPressMoveUpdate = longPressMove
            ..onLongPressEnd = longPressEnd,
        ),
      };

  static bool isTouch(PointerDeviceKind? kind) => kind == PointerDeviceKind.touch || kind == PointerDeviceKind.stylus;

  void tapDown(TapDragDownDetails details) {
    lastKind = details.kind ?? PointerDeviceKind.touch;
    view.touchSelection = isTouch(lastKind);
    view.requestFocus();
    if (view.keyboardSuppressed.value) view.showKeyboard();
    if (!isTouch(lastKind) || details.consecutiveTapCount > 1) select(details.globalPosition, details.consecutiveTapCount);
  }

  bool insideSelection(Offset global) {
    final selection = state.selection;
    final hit = view.posAtCoords(global);
    return selection is pm.TextSelection && !selection.empty && hit != null && hit.position >= selection.from && hit.position <= selection.to;
  }

  void tapUp(TapDragUpDetails details) {
    if (isTouch(details.kind) && details.consecutiveTapCount == 1) {
      if (insideSelection(details.globalPosition)) {
        view.contextMenu.value = true;
        return;
      }
      select(details.globalPosition, 1);
    }
    if (clickStopped) return;
    view.openLinkAt(details.globalPosition);
    final hit = view.posAtCoords(details.globalPosition);
    if (hit != null && hit.inside >= 0 && details.consecutiveTapCount == 1) {
      final node = state.doc.nodeAt(hit.inside);
      if (node != null && node.type.name == 'mediaUpload') view.uploadBoxes[node.attrs['id']]?.open();
    }
  }

  void dispatchSelection(pm.Selection selection) {
    view.editor.dispatch(state.transaction.setSelection(selection));
  }

  void select(Offset global, int count) {
    if (!view.editor.editable) return;
    final hit = view.posAtCoords(global);
    if (hit == null) return;
    final document = state.doc;
    final block = view.registry.textBlockAt(hit.position);
    if (count >= 3) {
      if (block != null) dispatchSelection(pm.TextSelection.create(document, block.contentStart, block.contentEnd));
      dragAnchor = null;
      return;
    }
    if (count == 2) {
      dragAnchor = null;
      if (hit.inside >= 0) {
        final node = document.nodeAt(hit.inside);
        final src = node?.attrs['src'];
        if (node != null && node.type.name == 'file' && src is String) view.widget.services.launcher(src);
        return;
      }
      if (block == null) return;
      var word = block.wordAt(hit.position - block.contentStart);
      while (word.start > 0 && block.node.textBetween(word.start, word.end, ' ', ' ').trim().isEmpty) {
        word = block.wordAt(word.start - 1);
      }
      dispatchSelection(pm.TextSelection.create(document, block.contentStart + word.start, block.contentStart + word.end));
      return;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      dispatchSelection(pm.TextSelection.between(state.selection.resolvedAnchor, document.resolve(hit.position)));
      return;
    }
    if (hit.inside >= 0) {
      final node = document.nodeAt(hit.inside);
      if (node != null && node.isBlock && BlockSelection.selectAtomOnPointer(view.editor, hit.inside)) {
        dragAnchor = null;
        return;
      }
      if (node != null && node.isInline && pm.NodeSelection.isSelectable(node)) {
        dispatchSelection(pm.NodeSelection.create(document, hit.inside));
        dragAnchor = null;
        return;
      }
    }
    if (view.editor.someProp((props) => props.handleClick?.call(view.editor, hit.position))) return;
    dispatchSelection(pm.Selection.near(document.resolve(hit.position)));
    dragAnchor = view.editor.state.selection.anchor;
  }

  void dragStart(TapDragStartDetails details) {
    if (isTouch(details.kind)) dragAnchor = null;
  }

  void dragUpdate(TapDragUpdateDetails details) {
    final anchor = dragAnchor;
    if (anchor == null || isTouch(details.kind) || !view.editor.editable) return;
    final hit = view.posAtCoords(details.globalPosition);
    if (hit == null) return;
    final document = state.doc;
    if (anchor > document.content.size) return;
    final next = pm.TextSelection.between(document.resolve(anchor), document.resolve(hit.position));
    if (!next.eq(state.selection)) dispatchSelection(next);
  }

  void dragEnd(TapDragEndDetails details) {
    dragAnchor = null;
  }

  Offset? longPressOrigin;
  bool longPressDragging = false;
  bool longPressSelectsText = false;

  void longPressMove(LongPressMoveUpdateDetails details) {
    final origin = longPressOrigin;
    if (origin == null || !view.editor.editable) return;
    if (!longPressDragging && details.offsetFromOrigin.distance > kTouchSlop) {
      final block = view.grabAt(origin) ?? (longPressSelectsText ? null : view.blockAt(origin));
      longPressDragging = block != null && view.startBlockDrag(block.position);
      if (longPressDragging) view.widget.hooks.onBlockDragStart?.call();
    }
    if (longPressDragging) view.updateBlockDrag(details.globalPosition);
  }

  void longPressEnd(LongPressEndDetails details) {
    if (longPressDragging) view.endBlockDrag(details.globalPosition);
    longPressDragging = false;
    longPressOrigin = null;
  }

  void longPress(LongPressStartDetails details) {
    longPressOrigin = details.globalPosition;
    final hit = view.posAtCoords(details.globalPosition);
    if (hit == null) return;
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final block = view.registry.textBlockAt(hit.position);
    final head = state.selection.head;
    final caretBlock = view.focusNode.hasPrimaryFocus && block != null && head >= block.contentStart && head <= block.contentEnd;
    final selectsText = view.editor.editable && view.grabAt(details.globalPosition) == null && (!ios || caretBlock);
    longPressSelectsText = selectsText;
    view.touchSelection = true;
    if (selectsText || !ios) view.requestFocus();
    if (selectsText) {
      select(details.globalPosition, ios ? 1 : 2);
      view.contextMenu.value = true;
    }
    view.widget.hooks.onLongPress?.call(FotionLongPress(details.globalPosition, hit.position, hit.inside, selectsText: selectsText));
  }

  void moveHandle(bool start, Offset global) {
    final hit = view.posAtCoords(global);
    final selection = state.selection;
    if (hit == null || selection is! pm.TextSelection) return;
    final document = state.doc;
    final fixed = document.resolve(start ? selection.to : selection.from);
    final position = hit.position.clamp(fixed.start(), fixed.end());
    if (start ? position >= fixed.pos : position <= fixed.pos) return;
    dispatchSelection(pm.TextSelection.between(fixed, document.resolve(position)));
  }
}
