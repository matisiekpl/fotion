import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../extensions/block_selection.dart';
import '../theme/theme.dart';
import 'editor_view.dart';

class StopEventRegion extends StatelessWidget {
  final bool Function(String type) stops;
  final int? atom;
  final Widget child;

  const StopEventRegion({super.key, required this.stops, this.atom, required this.child});

  static bool all(String type) => true;

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.maybeOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (view == null) return;
        final position = atom;
        if (position != null && event.buttons == kPrimaryButton && !view.stoppedPointers.contains(event.pointer)) {
          BlockSelection.selectAtomOnPointer(view.editor, position);
        }
        if (stops('mousedown')) {
          view.stopPointer(event.pointer);
        } else if (stops('click')) {
          view.stopClick(event.pointer);
        }
      },
      child: child,
    );
  }
}

class PointerTap extends StatefulWidget {
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final Widget child;
  final MouseCursor cursor;

  const PointerTap({super.key, required this.onTap, this.onDoubleTap, required this.child, this.cursor = SystemMouseCursors.click});

  @override
  PointerTapState createState() => PointerTapState();
}

class PointerTapState extends State<PointerTap> {
  static const Duration doubleTapTimeout = Duration(milliseconds: 300);

  int? pointer;
  Offset? origin;
  Duration? lastTap;

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.maybeOf(context);
    final enabled = widget.onTap != null || widget.onDoubleTap != null;
    return MouseRegion(
      cursor: enabled ? widget.cursor : MouseCursor.defer,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (!enabled) return;
          view?.stopPointer(event.pointer);
          pointer = event.pointer;
          origin = event.position;
        },
        onPointerCancel: (event) => pointer = null,
        onPointerUp: (event) {
          if (event.pointer != pointer || origin == null) return;
          pointer = null;
          if ((event.position - origin!).distance > kTouchSlop) return;
          final box = context.findRenderObject() as RenderBox?;
          if (box == null || !(Offset.zero & box.size).contains(box.globalToLocal(event.position))) return;
          final previous = lastTap;
          lastTap = event.timeStamp;
          if (widget.onDoubleTap != null && previous != null && event.timeStamp - previous < doubleTapTimeout) {
            lastTap = null;
            widget.onDoubleTap!();
            return;
          }
          widget.onTap?.call();
        },
        child: widget.child,
      ),
    );
  }
}

class PointerDrag extends StatelessWidget {
  final void Function(Offset globalPosition) onStart;
  final void Function(Offset globalPosition) onUpdate;
  final void Function() onEnd;
  final Widget child;
  final MouseCursor cursor;

  const PointerDrag({super.key, required this.onStart, required this.onUpdate, required this.onEnd, required this.child, this.cursor = SystemMouseCursors.basic});

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.maybeOf(context);
    return MouseRegion(
      cursor: cursor,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          view?.stopPointer(event.pointer);
          onStart(event.position);
        },
        onPointerMove: (event) => onUpdate(event.position),
        onPointerUp: (event) => onEnd(),
        onPointerCancel: (event) => onEnd(),
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (recognizer) {})},
          child: child,
        ),
      ),
    );
  }
}

class TaskCheckbox extends StatelessWidget {
  final bool checked;
  final VoidCallback? onTap;

  const TaskCheckbox({super.key, required this.checked, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return Semantics(
      checked: checked,
      child: PointerTap(
        onTap: onTap,
        child: Container(
          width: 16,
          height: 16,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: checked ? FotionThemeData.accent : null,
            border: Border.all(color: checked ? FotionThemeData.accent : theme.text, width: 1.5),
            borderRadius: BorderRadius.circular(3),
          ),
          child: checked ? const CustomPaint(painter: CheckMarkPainter()) : null,
        ),
      ),
    );
  }
}

class CheckMarkPainter extends CustomPainter {
  const CheckMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero).translate(0, -1);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-math.pi / 4);
    final path = Path()
      ..moveTo(-4.5, -2.5)
      ..lineTo(-4.5, 2.5)
      ..lineTo(4.5, 2.5);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(CheckMarkPainter oldDelegate) => false;
}

class ToggleButton extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;

  const ToggleButton({super.key, required this.open, required this.onTap});

  static const Duration duration = Duration(milliseconds: 150);

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final animate = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    return Semantics(
      button: true,
      expanded: open,
      child: PointerTap(
        onTap: onTap,
        child: SizedBox(
          width: 24,
          height: 24,
          child: Center(
            child: AnimatedRotation(
              turns: open ? 0.25 : 0,
              duration: animate ? duration : Duration.zero,
              child: CustomPaint(size: const Size(6, 9), painter: TrianglePainter(theme.text)),
            ),
          ),
        ),
      ),
    );
  }
}

class TrianglePainter extends CustomPainter {
  final Color color;

  const TrianglePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(TrianglePainter oldDelegate) => oldDelegate.color != color;
}

class InlineChip extends StatelessWidget {
  final Widget child;
  final Color? background;
  final EdgeInsets padding;

  const InlineChip({super.key, required this.child, this.background, this.padding = const EdgeInsets.symmetric(horizontal: 2)});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(3)),
      child: child,
    );
  }
}

class UnsupportedChip extends StatelessWidget {
  final String label;

  const UnsupportedChip({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: theme.hover, borderRadius: BorderRadius.circular(4)),
      child: Text(label, style: TextStyle(color: theme.textSecondary, fontSize: 14, height: 1.4)),
    );
  }
}
