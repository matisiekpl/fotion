import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../blocks/definition.dart';
import '../model/model.dart';

class FlipAnimation {
  static const Duration duration = Duration(milliseconds: 180);
  static const Curve curve = Cubic(0.2, 0, 0, 1);

  final AnimationController controller;
  final Map<String, Offset> before = {};
  final Map<String, Offset> deltas = {};

  FlipAnimation(this.controller);

  bool get active => controller.isAnimating;

  Set<String> get moving => {for (final entry in deltas.entries) if (entry.value != Offset.zero) entry.key};

  void start(Map<String, Offset> positions) {
    before
      ..clear()
      ..addAll(positions);
    deltas.clear();
    controller.forward(from: 0);
  }

  Offset shift(String id, Offset current) {
    if (!active) return Offset.zero;
    final start = before[id];
    if (start == null) return Offset.zero;
    final delta = deltas.putIfAbsent(id, () => start - current);
    return delta * (1 - curve.transform(controller.value));
  }
}

class ViewRegistry {
  final Set<RenderTextBlock> textBlocks = {};
  final Set<RenderBlockFrame> frames = {};

  RenderTextBlock? textBlockAt(int position) {
    RenderTextBlock? found;
    for (final block in textBlocks) {
      if (!block.attached || position < block.contentStart || position > block.contentEnd) continue;
      if (found == null || block.position > found.position) found = block;
    }
    return found;
  }

  RenderBlockFrame? frameAt(int position) {
    for (final frame in frames) {
      if (frame.attached && frame.position == position) return frame;
    }
    return null;
  }

  RenderBlockFrame? deepestFrameAt(Offset global, {bool Function(RenderBlockFrame frame)? where}) {
    RenderBlockFrame? deepest;
    for (final frame in frames) {
      if (!frame.attached || !frame.hasSize || (where != null && !where(frame))) continue;
      if (!frame.globalRect.contains(global)) continue;
      if (deepest == null || frame.nodeDepth > deepest.nodeDepth) deepest = frame;
    }
    return deepest;
  }

  ({int position, int inside})? posAtCoords(Offset global) {
    final deepest = deepestFrameAt(global);
    if (deepest != null && deepest.node.isAtom) {
      final before = global.dy < deepest.globalRect.center.dy;
      return (position: before ? deepest.position : deepest.position + deepest.node.nodeSize, inside: deepest.position);
    }
    final candidates = [
      for (final block in textBlocks)
        if (block.attached && block.hasSize && (deepest == null || (block.position > deepest.position && block.position < deepest.position + deepest.node.nodeSize) || block.position == deepest.position))
          block,
    ];
    final pool = candidates.isEmpty ? [for (final block in textBlocks) if (block.attached && block.hasSize) block] : candidates;
    RenderTextBlock? best;
    var bestVertical = double.infinity;
    var bestHorizontal = double.infinity;
    for (final block in pool) {
      final rect = block.globalRect;
      final vertical = global.dy < rect.top ? rect.top - global.dy : (global.dy > rect.bottom ? global.dy - rect.bottom : 0.0);
      final horizontal = global.dx < rect.left ? rect.left - global.dx : (global.dx > rect.right ? global.dx - rect.right : 0.0);
      if (vertical < bestVertical || (vertical == bestVertical && horizontal < bestHorizontal)) {
        best = block;
        bestVertical = vertical;
        bestHorizontal = horizontal;
      }
    }
    if (best == null) return null;
    final local = best.globalToLocal(global);
    final offset = best.offsetAt(local);
    return (position: best.contentStart + offset, inside: best.atomAt(local, offset));
  }

  Rect? coordsAtPos(int position, {TextAffinity affinity = TextAffinity.downstream}) {
    final block = textBlockAt(position);
    if (block != null && block.hasSize) return block.caretRect(position - block.contentStart, affinity: affinity).shift(block.localToGlobal(Offset.zero));
    final after = frameAt(position);
    if (after != null && after.hasSize) {
      final rect = after.globalRect;
      return Rect.fromLTWH(rect.left, rect.top, 0, math.min(rect.height, 24));
    }
    for (final frame in frames) {
      if (frame.attached && frame.hasSize && frame.position + frame.node.nodeSize == position) {
        final rect = frame.globalRect;
        return Rect.fromLTWH(rect.left, rect.bottom - math.min(rect.height, 24), 0, math.min(rect.height, 24));
      }
    }
    return null;
  }

  Rect? nodeRect(int position) {
    final frame = frameAt(position);
    return frame != null && frame.hasSize ? frame.globalRect : null;
  }
}

class BlockFrame extends SingleChildRenderObjectWidget {
  final ViewRegistry registry;
  final Node node;
  final int position;
  final int depth;
  final Color? highlight;
  final double radius;
  final FlipAnimation? flip;

  const BlockFrame({
    super.key,
    required this.registry,
    required this.node,
    required this.position,
    required this.depth,
    this.highlight,
    this.radius = 4,
    this.flip,
    super.child,
  });

  @override
  RenderBlockFrame createRenderObject(BuildContext context) => RenderBlockFrame(registry, node, position, depth, highlight, radius, flip);

  @override
  void updateRenderObject(BuildContext context, RenderBlockFrame renderObject) {
    renderObject
      ..node = node
      ..position = position
      ..nodeDepth = depth
      ..highlight = highlight
      ..radius = radius
      ..flip = flip
      ..markNeedsPaint();
  }
}

class RenderBlockFrame extends RenderProxyBox {
  final ViewRegistry registry;
  Node node;
  int position;
  int nodeDepth;
  Color? highlight;
  double radius;
  FlipAnimation? flipAnimation;

  RenderBlockFrame(this.registry, this.node, this.position, this.nodeDepth, this.highlight, this.radius, FlipAnimation? flip) : flipAnimation = flip;

  set flip(FlipAnimation? value) {
    if (identical(value, flipAnimation)) return;
    if (attached) flipAnimation?.controller.removeListener(markNeedsPaint);
    flipAnimation = value;
    if (attached) flipAnimation?.controller.addListener(markNeedsPaint);
  }

  String? get id => node.attrs['id'] as String?;

  Rect get globalRect => localToGlobal(Offset.zero) & size;

  Offset get flipShift {
    final animation = flipAnimation;
    final identifier = id;
    if (animation == null || identifier == null || !animation.active) return Offset.zero;
    return animation.shift(identifier, localToGlobal(Offset.zero));
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    registry.frames.add(this);
    flipAnimation?.controller.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    registry.frames.remove(this);
    flipAnimation?.controller.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final shifted = offset + flipShift;
    final color = highlight;
    if (color != null) {
      context.canvas.drawRRect(RRect.fromRectAndRadius(shifted & size, Radius.circular(radius)), Paint()..color = color);
    }
    super.paint(context, shifted);
  }
}

class TextBlockPaint {
  final int? selectionStart;
  final int? selectionEnd;
  final int? caret;
  final Color selectionColor;
  final Color caretColor;
  final ValueListenable<bool>? caretVisible;
  final bool placeholder;

  const TextBlockPaint({
    this.selectionStart,
    this.selectionEnd,
    this.caret,
    this.selectionColor = const Color(0x472383E2),
    this.caretColor = const Color(0xFF2383E2),
    this.caretVisible,
    this.placeholder = false,
  });
}

class TextBlockRender extends SingleChildRenderObjectWidget {
  final ViewRegistry registry;
  final Node node;
  final int position;
  final TextBlockPaint decoration;

  const TextBlockRender({super.key, required this.registry, required this.node, required this.position, required this.decoration, required RichText super.child});

  @override
  RenderTextBlock createRenderObject(BuildContext context) => RenderTextBlock(registry, node, position, decoration);

  @override
  void updateRenderObject(BuildContext context, RenderTextBlock renderObject) {
    renderObject
      ..node = node
      ..position = position
      ..decoration = decoration;
  }
}

class RenderTextBlock extends RenderProxyBox {
  static const double caretWidth = 2;

  final ViewRegistry registry;
  Node node;
  int position;
  TextBlockPaint paintData;

  RenderTextBlock(this.registry, this.node, this.position, this.paintData);

  set decoration(TextBlockPaint value) {
    if (identical(value, paintData)) return;
    if (attached) paintData.caretVisible?.removeListener(markNeedsPaint);
    paintData = value;
    if (attached) paintData.caretVisible?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  RenderParagraph get paragraph => child! as RenderParagraph;

  int get contentStart => position + 1;

  int get contentEnd => contentStart + node.content.size;

  int get length => node.content.size;

  Rect get globalRect => localToGlobal(Offset.zero) & size;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    registry.textBlocks.add(this);
    paintData.caretVisible?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    registry.textBlocks.remove(this);
    paintData.caretVisible?.removeListener(markNeedsPaint);
    super.detach();
  }

  int clampOffset(int offset) => paintData.placeholder ? 0 : offset.clamp(0, length);

  int offsetAt(Offset local) => clampOffset(paragraph.getPositionForOffset(local).offset);

  int atomAt(Offset local, int offset) {
    if (paintData.placeholder) return -1;
    for (final candidate in [offset - 1, offset]) {
      if (candidate < 0 || candidate >= length) continue;
      final child = node.childAfter(candidate).node;
      if (child == null || child.isText || !child.isAtom) continue;
      for (final box in paragraph.getBoxesForSelection(TextSelection(baseOffset: candidate, extentOffset: candidate + 1))) {
        if (box.toRect().inflate(1).contains(local)) return contentStart + candidate;
      }
    }
    return -1;
  }

  double get lineHeight => paragraph.text.style?.fontSize != null ? paragraph.text.style!.fontSize! * (paragraph.text.style!.height ?? 1.2) : 24;

  Rect caretRect(int offset, {TextAffinity affinity = TextAffinity.downstream}) {
    final clamped = clampOffset(offset);
    final after = clamped < length ? node.childAfter(clamped).node : null;
    if (after?.isText != true && clamped > 0 && node.childBefore(clamped).node?.isText == true) {
      final previous = TextPosition(offset: clamped - 1);
      final box = paragraph.getBoxesForSelection(TextSelection(baseOffset: clamped - 1, extentOffset: clamped)).lastOrNull;
      if (box != null) return Rect.fromLTWH(box.right, paragraph.getOffsetForCaret(previous, Rect.zero).dy, caretWidth, paragraph.getFullHeightForCaret(previous));
    }
    final position = TextPosition(offset: clamped, affinity: affinity);
    final origin = paragraph.getOffsetForCaret(position, Rect.zero);
    final height = paragraph.getFullHeightForCaret(position);
    return Rect.fromLTWH(origin.dx, origin.dy, caretWidth, height > 0 ? height : lineHeight);
  }

  bool isFirstLine(int offset) => (caretRect(offset).top - caretRect(0).top).abs() < 1;

  bool isLastLine(int offset) => (caretRect(offset).top - caretRect(length).top).abs() < 1;

  TextRange wordAt(int offset) {
    if (paintData.placeholder || length == 0) return const TextRange.collapsed(0);
    final range = paragraph.getWordBoundary(TextPosition(offset: clampOffset(offset)));
    return TextRange(start: clampOffset(range.start), end: clampOffset(range.end));
  }

  int lineStart(int offset) => offsetAt(Offset(0, caretRect(offset).center.dy));

  int lineEnd(int offset) => offsetAt(Offset(size.width + 1000, caretRect(offset).center.dy));

  List<Rect> selectionRects(int start, int end) {
    if (paintData.placeholder || start >= end) return const [];
    return [for (final box in paragraph.getBoxesForSelection(TextSelection(baseOffset: clampOffset(start), extentOffset: clampOffset(end)))) box.toRect()];
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final start = paintData.selectionStart;
    final end = paintData.selectionEnd;
    if (start != null && end != null) {
      final selectionPaint = Paint()..color = paintData.selectionColor;
      for (final rect in selectionRects(start, end)) {
        context.canvas.drawRect(rect.shift(offset), selectionPaint);
      }
    }
    super.paint(context, offset);
    final caret = paintData.caret;
    if (caret != null && (paintData.caretVisible?.value ?? true)) {
      context.canvas.drawRect(caretRect(caret).shift(offset), Paint()..color = paintData.caretColor);
    }
  }
}

class RenderStickyBlock extends RenderProxyBox {
  BlockSticky edge;
  Color background;
  ScrollPosition? scrollPosition;

  RenderStickyBlock(this.edge, this.background, this.scrollPosition);

  set scroll(ScrollPosition? value) {
    if (identical(value, scrollPosition)) return;
    if (attached) scrollPosition?.removeListener(markNeedsPaint);
    scrollPosition = value;
    if (attached) scrollPosition?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    scrollPosition?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    scrollPosition?.removeListener(markNeedsPaint);
    super.detach();
  }

  Offset get shift {
    if (scrollPosition == null || !attached || !hasSize) return Offset.zero;
    final viewport = RenderAbstractViewport.maybeOf(this) as RenderBox?;
    if (viewport == null) return Offset.zero;
    final top = localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (edge == BlockSticky.top) return top < 0 ? Offset(0, -top) : Offset.zero;
    if (edge == BlockSticky.bottom) {
      final overflow = top + size.height - viewport.size.height;
      return overflow > 0 ? Offset(0, -overflow) : Offset.zero;
    }
    return Offset.zero;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final current = shift;
    if (current != Offset.zero) context.canvas.drawRect((offset + current) & size, Paint()..color = background);
    super.paint(context, offset + current);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final current = shift;
    return result.addWithPaintOffset(offset: current, position: position, hitTest: (result, transformed) => super.hitTestChildren(result, position: transformed));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final current = shift;
    transform.translateByDouble(current.dx, current.dy, 0, 1);
  }
}
