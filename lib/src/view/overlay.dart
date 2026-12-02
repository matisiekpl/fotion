import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../collaboration/cursor.dart';
import '../core/decoration.dart';
import '../extensions/collaboration.dart';
import '../state/state.dart' as pm;
import '../theme/theme.dart';
import 'controls.dart';
import 'editor_view.dart';
import 'keys.dart';

class RemoteCaretGeometry {
  final int clientId;
  final String label;
  final Color color;
  final Rect caret;
  final List<Rect> selection;

  const RemoteCaretGeometry(this.clientId, this.label, this.color, this.caret, this.selection);

  @override
  bool operator ==(Object other) =>
      other is RemoteCaretGeometry && other.clientId == clientId && other.label == label && other.color == color && other.caret == caret && listEquals(other.selection, selection);

  @override
  int get hashCode => Object.hash(clientId, label, color, caret, Object.hashAll(selection));
}

class OverlayGeometry {
  final List<RemoteCaretGeometry> carets;
  final Rect? selectionStart;
  final Rect? selectionEnd;
  final Rect? dropCursor;
  final Rect? hint;
  final String? hintText;

  const OverlayGeometry({
    this.carets = const [],
    this.selectionStart,
    this.selectionEnd,
    this.dropCursor,
    this.hint,
    this.hintText,
  });

  static const OverlayGeometry empty = OverlayGeometry();

  static Color parseColor(String value) {
    final hex = value.startsWith('#') ? value.substring(1) : value;
    final parsed = int.tryParse(hex, radix: 16);
    if (parsed == null || hex.length != 6) return const Color(0x00000000);
    return Color(0xFF000000 | parsed);
  }

  static OverlayGeometry compute(EditorViewState view, RenderBox box) {
    Rect? local(Rect? global) => global?.shift(-box.localToGlobal(Offset.zero));
    final editor = view.editor;
    final state = editor.state;
    final history = editor.history;
    final carets = <RemoteCaretGeometry>[];
    if (history is YjsHistoryAdapter) {
      for (final RemoteCaret caret in history.collaboration.remoteCarets(state)) {
        final rect = local(view.coordsAtPos(caret.head));
        if (rect == null) continue;
        final selection = <Rect>[];
        if (caret.from < caret.to) {
          for (final block in view.registry.textBlocks) {
            if (!block.attached || !block.hasSize || block.contentEnd < caret.from || block.contentStart > caret.to) continue;
            final origin = block.localToGlobal(Offset.zero);
            for (final part in block.selectionRects((caret.from - block.contentStart).clamp(0, block.length), (caret.to - block.contentStart).clamp(0, block.length))) {
              selection.add(local(part.shift(origin))!);
            }
          }
        }
        carets.add(RemoteCaretGeometry(caret.clientID, caret.label, parseColor(caret.color), rect, selection));
      }
    }
    Rect? start;
    Rect? end;
    final selection = state.selection;
    if (view.touchSelection && editor.editable && selection is pm.TextSelection && !selection.empty) {
      start = local(view.coordsAtPos(selection.from));
      end = local(view.coordsAtPos(selection.to));
    }
    Rect? hint;
    String? hintText;
    for (final decoration in editor.decorations.decorations) {
      final content = decoration.attributes['data-decoration-content'];
      if (decoration.kind != DecorationKind.inline || !decoration.hasClass('is-empty') || content == null || content.isEmpty) continue;
      hint = local(view.coordsAtPos(decoration.to));
      hintText = content;
    }
    return OverlayGeometry(
      carets: carets,
      selectionStart: start,
      selectionEnd: end,
      dropCursor: local(view.dropIndicator),
      hint: hint,
      hintText: hintText,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OverlayGeometry &&
      listEquals(other.carets, carets) &&
      other.selectionStart == selectionStart &&
      other.selectionEnd == selectionEnd &&
      other.dropCursor == dropCursor &&
      other.hint == hint &&
      other.hintText == hintText;

  @override
  int get hashCode => Object.hash(Object.hashAll(carets), selectionStart, selectionEnd, dropCursor, hint, hintText);
}

class EditorOverlay extends StatelessWidget {
  final EditorViewState view;

  const EditorOverlay({super.key, required this.view});

  Widget caret(RemoteCaretGeometry caret) {
    return Positioned(
      key: FotionKeys.remoteCaret(caret.clientId),
      left: caret.caret.left - 1,
      top: caret.caret.top,
      child: IgnorePointer(
        child: SizedBox(
          width: 2,
          height: caret.caret.height,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(width: 2, height: caret.caret.height, color: caret.color),
            Positioned(
              left: -1,
              bottom: caret.caret.height,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: caret.color,
                  borderRadius: const BorderRadius.only(topLeft: Radius.circular(3), topRight: Radius.circular(3), bottomRight: Radius.circular(3)),
                ),
                child: Text(
                  caret.label,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 11, fontWeight: FontWeight.w600, height: 1.3, decoration: TextDecoration.none),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget handle(Key key, Rect rect, bool start) {
    return SelectionHandle(key: key, line: rect, start: start, view: view);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<OverlayGeometry>(
      valueListenable: view.overlay,
      builder: (context, geometry, child) {
        final theme = FotionTheme.of(context);
        final remoteSelections = [
          for (final caret in geometry.carets)
            for (final rect in caret.selection)
              Positioned.fromRect(rect: rect, child: IgnorePointer(child: ColoredBox(color: caret.color.withValues(alpha: 0.25)))),
        ];
        return Stack(clipBehavior: Clip.none, children: [
          ...remoteSelections,
          for (final remote in geometry.carets) caret(remote),
          if (geometry.hint != null && geometry.hintText != null)
            Positioned(
              key: FotionKeys.queryHint,
              left: geometry.hint!.left + 2,
              top: geometry.hint!.top,
              child: IgnorePointer(
                child: Text(geometry.hintText!, style: TextStyle(color: theme.placeholder, fontSize: FotionThemeData.fontSize, height: FotionThemeData.lineHeight, decoration: TextDecoration.none)),
              ),
            ),
          if (geometry.dropCursor != null)
            Positioned.fromRect(
              key: FotionKeys.dropCursor,
              rect: geometry.dropCursor!.width < 3 ? Rect.fromLTWH(geometry.dropCursor!.left - 1, geometry.dropCursor!.top, 3, geometry.dropCursor!.height) : geometry.dropCursor!,
              child: IgnorePointer(
                child: Container(decoration: BoxDecoration(color: const Color.fromRGBO(35, 131, 226, 0.5), borderRadius: BorderRadius.circular(2))),
              ),
            ),
          if (geometry.selectionStart != null) handle(FotionKeys.selectionHandleStart, geometry.selectionStart!, true),
          if (geometry.selectionEnd != null) handle(FotionKeys.selectionHandleEnd, geometry.selectionEnd!, false),
        ]);
      },
    );
  }
}

class SelectionHandle extends StatefulWidget {
  final Rect line;
  final bool start;
  final EditorViewState view;

  const SelectionHandle({super.key, required this.line, required this.start, required this.view});

  static const double touchSize = 44;

  @override
  State<SelectionHandle> createState() => SelectionHandleState();
}

class SelectionHandleState extends State<SelectionHandle> {
  Offset grab = Offset.zero;

  bool get apple => defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final x = widget.start ? line.left : line.right;
    final height = apple ? line.height + 16 : line.height + 22;
    final top = apple ? line.top - 8 : line.top;
    return Positioned(
      left: x - SelectionHandle.touchSize / 2,
      top: top,
      width: SelectionHandle.touchSize,
      height: height,
      child: PointerDrag(
        onStart: (global) {
          final box = context.findRenderObject() as RenderBox;
          grab = global - box.localToGlobal(Offset(SelectionHandle.touchSize / 2, line.center.dy - top));
        },
        onUpdate: (global) => widget.view.gestures.moveHandle(widget.start, global - grab),
        onEnd: () {},
        child: CustomPaint(painter: SelectionHandlePainter(start: widget.start, apple: apple, lineHeight: line.height, offsetTop: line.top - top)),
      ),
    );
  }
}

class SelectionHandlePainter extends CustomPainter {
  final bool start;
  final bool apple;
  final double lineHeight;
  final double offsetTop;

  const SelectionHandlePainter({required this.start, required this.apple, required this.lineHeight, required this.offsetTop});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = FotionThemeData.accent;
    final center = size.width / 2;
    if (apple) {
      canvas.drawRect(Rect.fromLTWH(center - 1, offsetTop, 2, lineHeight), paint);
      final knob = start ? offsetTop - 4 : offsetTop + lineHeight + 4;
      canvas.drawCircle(Offset(center, knob), 5, paint);
      return;
    }
    const radius = 11.0;
    final top = offsetTop + lineHeight;
    final circleCenter = Offset(start ? center - radius : center + radius, top + radius);
    canvas.drawCircle(circleCenter, radius, paint);
    canvas.drawRect(Rect.fromLTWH(start ? center - radius : center, top, radius, radius), paint);
  }

  @override
  bool shouldRepaint(SelectionHandlePainter oldDelegate) =>
      oldDelegate.start != start || oldDelegate.apple != apple || oldDelegate.lineHeight != lineHeight || oldDelegate.offsetTop != offsetTop;
}
