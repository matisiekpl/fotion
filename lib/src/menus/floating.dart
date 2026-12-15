import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/icons.dart';
import '../view/keys.dart';

enum FloatingPlacement { topStart, bottomStart, bottomEnd, bottom, rightStart }

class FloatingLayout extends SingleChildRenderObjectWidget {
  final Rect? anchor;
  final FloatingPlacement placement;
  final double offset;
  final bool sheet;

  const FloatingLayout({super.key, required this.anchor, required this.placement, this.offset = 4, this.sheet = false, super.child});

  @override
  RenderFloating createRenderObject(BuildContext context) => RenderFloating(anchor, placement, offset, sheet, bottomInset(context), topInset(context));

  double bottomInset(BuildContext context) {
    final insets = FloatingInsets.maybeOf(context);
    final keyboard = math.max(MediaQuery.maybeViewInsetsOf(context)?.bottom ?? 0, insets?.keyboard ?? 0);
    return keyboard + (sheet ? 0 : insets?.bottom ?? 0);
  }

  double topInset(BuildContext context) => MediaQuery.maybePaddingOf(context)?.top ?? 0;

  @override
  void updateRenderObject(BuildContext context, RenderFloating renderObject) {
    renderObject
      ..anchor = anchor
      ..placement = placement
      ..gap = offset
      ..sheet = sheet
      ..inset = bottomInset(context)
      ..top = topInset(context)
      ..markNeedsLayout();
  }
}

class RenderFloating extends RenderShiftedBox {
  static const double padding = 8;
  static const double minimumHeight = 160;

  Rect? anchor;
  FloatingPlacement placement;
  double gap;
  bool sheet;
  double inset;
  double top;
  Rect placed = Rect.zero;

  RenderFloating(this.anchor, this.placement, this.gap, this.sheet, this.inset, this.top) : super(null);

  @override
  void performLayout() {
    size = constraints.biggest;
    final content = child;
    if (content == null) return;
    final data = content.parentData! as BoxParentData;
    if (sheet) {
      content.layout(BoxConstraints(minWidth: size.width, maxWidth: size.width, maxHeight: math.max(minimumHeight, size.height - inset - top - 12)), parentUsesSize: true);
      data.offset = Offset(0, size.height - inset - content.size.height);
      placed = data.offset & content.size;
      return;
    }
    final target = anchor ?? Rect.zero;
    final width = math.max(0.0, size.width - padding * 2);
    if (placement == FloatingPlacement.rightStart) {
      content.layout(BoxConstraints(maxWidth: width, maxHeight: math.max(minimumHeight, size.height - inset - top - padding * 2)), parentUsesSize: true);
      var left = target.right + gap;
      if (left + content.size.width > size.width - padding) left = target.left - gap - content.size.width;
      final offsetTop = clamp(target.top, top + padding, size.height - inset - content.size.height - padding);
      data.offset = Offset(clamp(left, padding, size.width - content.size.width - padding), offsetTop);
      placed = data.offset & content.size;
      return;
    }
    final below = size.height - inset - padding - (target.bottom + gap);
    final above = target.top - gap - padding - top;
    var downward = placement != FloatingPlacement.topStart;
    content.layout(BoxConstraints(maxWidth: width, maxHeight: math.max(minimumHeight, downward ? below : above)), parentUsesSize: true);
    final height = content.size.height;
    if (downward && height >= below - 0.5 && above > below) downward = false;
    if (!downward && height >= above - 0.5 && below > above) downward = true;
    if (downward != (placement != FloatingPlacement.topStart)) {
      content.layout(BoxConstraints(maxWidth: width, maxHeight: math.max(minimumHeight, downward ? below : above)), parentUsesSize: true);
    }
    final childSize = content.size;
    final offsetTop = downward ? target.bottom + gap : target.top - gap - childSize.height;
    final left = switch (placement) {
      FloatingPlacement.bottomEnd => target.right - childSize.width,
      FloatingPlacement.bottom => target.center.dx - childSize.width / 2,
      _ => target.left,
    };
    data.offset = Offset(clamp(left, padding, size.width - childSize.width - padding), clamp(offsetTop, top + padding, size.height - inset - childSize.height - padding));
    placed = data.offset & childSize;
  }

  static double clamp(double value, double minimum, double maximum) => maximum < minimum ? minimum : value.clamp(minimum, maximum);

  bool get hidden => anchor == null && !sheet;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!hidden) super.paint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => !hidden && super.hitTestChildren(result, position: position);
}

class FloatingInsets extends InheritedWidget {
  final double bottom;
  final double keyboard;

  const FloatingInsets({super.key, required this.bottom, this.keyboard = 0, required super.child});

  static FloatingInsets? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FloatingInsets>();

  @override
  bool updateShouldNotify(FloatingInsets oldWidget) => oldWidget.bottom != bottom || oldWidget.keyboard != keyboard;
}

class FloatingPortal extends StatefulWidget {
  final Rect? Function() anchor;
  final FloatingPlacement placement;
  final double offset;
  final VoidCallback? onDismiss;
  final Rect? Function()? exclude;
  final bool sheet;
  final bool pinned;
  final WidgetBuilder builder;

  const FloatingPortal({
    super.key,
    required this.anchor,
    required this.builder,
    this.placement = FloatingPlacement.bottomStart,
    this.offset = 4,
    this.onDismiss,
    this.exclude,
    this.sheet = false,
    this.pinned = false,
  });

  static bool narrow(BuildContext context) => (MediaQuery.maybeSizeOf(context)?.width ?? 1000) < FotionThemeData.narrowWidth;

  @override
  FloatingPortalState createState() => FloatingPortalState();
}

class FloatingPortalState extends State<FloatingPortal> {
  final OverlayPortalController controller = OverlayPortalController();
  Rect? anchor;
  bool scheduled = false;
  List<ScrollableState> scrollables = const [];

  @override
  void initState() {
    super.initState();
    controller.show();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final found = <ScrollableState>[];
    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      found.add(scrollable);
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
    for (final previous in scrollables) {
      previous.position.removeListener(scrolled);
    }
    scrollables = found;
    for (final current in scrollables) {
      current.position.addListener(scrolled);
    }
  }

  @override
  void dispose() {
    for (final current in scrollables) {
      current.position.removeListener(scrolled);
    }
    super.dispose();
  }

  void scrolled() {
    if (!mounted) return;
    final next = measure();
    if (next != anchor) setState(() => anchor = next);
  }

  bool visible(Rect global) {
    final own = context.findRenderObject();
    for (final scrollable in scrollables) {
      final box = scrollable.context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) continue;
      var ancestor = own?.parent;
      while (ancestor != null && ancestor != box) {
        ancestor = ancestor.parent;
      }
      if (ancestor == null) continue;
      if (!(box.localToGlobal(Offset.zero) & box.size).overlaps(global.inflate(1))) return false;
    }
    return true;
  }

  Rect? measure() {
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final global = widget.anchor();
    if (overlay == null || !overlay.hasSize || global == null) return null;
    if (!widget.sheet && !widget.pinned && !visible(global)) return null;
    return global.shift(-overlay.localToGlobal(Offset.zero));
  }

  void schedule() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((duration) {
      scheduled = false;
      if (!mounted) return;
      final next = measure();
      if (next != anchor) setState(() => anchor = next);
      schedule();
    });
  }

  void dismiss(PointerDownEvent event) {
    final excluded = (widget.exclude ?? widget.anchor)();
    if (excluded != null && excluded.contains(event.position)) return;
    widget.onDismiss?.call();
  }

  Widget layer(BuildContext context) {
    return Stack(
      children: [
        if (widget.onDismiss != null)
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: dismiss,
              child: widget.sheet ? const ColoredBox(color: Color(0x4D000000)) : null,
            ),
          ),
        FloatingLayout(
          anchor: anchor,
          placement: widget.placement,
          offset: widget.offset,
          sheet: widget.sheet,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (node, event) {
              if (widget.onDismiss == null || !MenuKeys.isEscape(event)) return KeyEventResult.ignored;
              widget.onDismiss!();
              return KeyEventResult.handled;
            },
            child: Builder(builder: widget.builder),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Overlay.maybeOf(context) == null) return const SizedBox.shrink();
    MediaQuery.maybeViewInsetsOf(context);
    schedule();
    return OverlayPortal(
      controller: controller,
      overlayChildBuilder: (context) => NotificationListener<ScrollNotification>(onNotification: (notification) => true, child: layer(context)),
      child: const SizedBox.shrink(),
    );
  }
}

class MenuSurface extends StatelessWidget {
  final Widget child;
  final double? width;
  final double minimumWidth;
  final double? maximumHeight;
  final EdgeInsets padding;
  final bool sheet;

  const MenuSurface({super.key, required this.child, this.width, this.minimumWidth = 220, this.maximumHeight, this.padding = const EdgeInsets.symmetric(vertical: 6), this.sheet = false});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final radius = sheet ? const BorderRadius.vertical(top: Radius.circular(12)) : BorderRadius.circular(10);
    final result = Container(
      width: width,
      constraints: BoxConstraints(minWidth: sheet ? 0 : minimumWidth, maxHeight: maximumHeight ?? double.infinity),
      padding: padding,
      decoration: BoxDecoration(
        color: theme.surface,
        borderRadius: radius,
        border: Border.all(color: theme.menuBorder),
        boxShadow: theme.shadows,
      ),
      child: DefaultTextStyle(
        style: TextStyle(color: theme.text, fontSize: 14, height: 1.3, fontFamilyFallback: FotionThemeData.fontFamilyFallback, decoration: TextDecoration.none),
        child: sheet
            ? SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 5,
                        margin: const EdgeInsets.only(top: 6, bottom: 4),
                        decoration: BoxDecoration(color: theme.border, borderRadius: BorderRadius.circular(3)),
                      ),
                    ),
                    Flexible(child: child),
                  ],
                ),
              )
            : child,
      ),
    );
    return result;
  }
}

class MenuGroupTitle extends StatelessWidget {
  final String text;

  const MenuGroupTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: HoverTooltipState.touch ? const EdgeInsets.fromLTRB(18, 8, 18, 6) : const EdgeInsets.fromLTRB(14, 6, 14, 4),
      child: Text(
        text,
        style: TextStyle(color: FotionTheme.of(context).textSecondary, fontSize: HoverTooltipState.touch ? 14 : 12, fontWeight: FontWeight.w500),
      ),
    );
  }
}

class MenuSeparator extends StatelessWidget {
  const MenuSeparator({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), color: FotionTheme.of(context).divider);
  }
}

class MenuEmpty extends StatelessWidget {
  final String text;

  const MenuEmpty(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Text(text, style: TextStyle(color: FotionTheme.of(context).textSecondary)),
    );
  }
}

class HoverTooltip extends StatefulWidget {
  static const Duration delay = Duration(milliseconds: 500);

  final String? message;
  final Widget child;

  const HoverTooltip({super.key, required this.message, required this.child});

  @override
  HoverTooltipState createState() => HoverTooltipState();
}

class HoverTooltipState extends State<HoverTooltip> {
  Timer? timer;
  bool showing = false;

  static bool get touch => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void enter() {
    timer?.cancel();
    timer = Timer(HoverTooltip.delay, () {
      if (mounted) setState(() => showing = true);
    });
  }

  void exit() {
    timer?.cancel();
    if (showing) setState(() => showing = false);
  }

  Rect? get rect {
    final box = context.findRenderObject() as RenderBox?;
    return box == null || !box.attached || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    if (message == null || message.isEmpty || touch) return widget.child;
    final theme = FotionTheme.of(context);
    return MouseRegion(
      onEnter: (event) => enter(),
      onExit: (event) => exit(),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (showing)
            FloatingPortal(
              anchor: () => rect,
              placement: FloatingPlacement.bottomStart,
              offset: 4,
              builder: (context) => IgnorePointer(
                child: Container(
                  key: FotionKeys.tooltip,
                  constraints: const BoxConstraints(maxWidth: 260),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: theme.text, borderRadius: BorderRadius.circular(4)),
                  child: Text(
                    message,
                    style: TextStyle(color: theme.background, fontSize: 12, height: 1.3, decoration: TextDecoration.none),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MenuItem extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? tooltip;
  final List<Widget> trailing;
  final bool selected;
  final bool disabled;
  final bool danger;
  final double minimumHeight;
  final VoidCallback? onTap;
  final VoidCallback? onHover;

  const MenuItem({
    super.key,
    required this.title,
    this.leading,
    this.trailing = const [],
    this.selected = false,
    this.disabled = false,
    this.danger = false,
    this.minimumHeight = 28,
    this.onTap,
    this.onHover,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final accent = danger && selected ? FotionThemeData.danger : null;
    return HoverTooltip(message: tooltip, child: row(theme, accent));
  }

  Widget row(FotionThemeData theme, Color? accent) {
    final touch = HoverTooltipState.touch;
    return MouseRegion(
      onHover: (event) => onHover?.call(),
      child: PointerTap(
        onTap: disabled ? null : onTap,
        child: Opacity(
          opacity: disabled ? 0.4 : 1,
          child: Container(
            constraints: BoxConstraints(minHeight: touch && minimumHeight < 44 ? 44 : minimumHeight),
            margin: const EdgeInsets.symmetric(horizontal: 6),
            padding: EdgeInsets.symmetric(horizontal: touch ? 10 : 8, vertical: 4),
            decoration: BoxDecoration(color: selected ? theme.hover : null, borderRadius: BorderRadius.circular(6)),
            child: Row(
              children: [
                if (leading != null) ...[
                  IconTheme(
                    data: IconThemeData(color: accent ?? theme.textSecondary),
                    child: SizedBox(
                      width: touch ? 24 : 20,
                      height: touch ? 24 : 20,
                      child: Center(child: leading),
                    ),
                  ),
                  SizedBox(width: touch ? 12 : 8),
                ],
                Flexible(
                  fit: FlexFit.tight,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: accent, fontSize: touch ? 16 : null),
                  ),
                ),
                ...trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MenuShortcut extends StatelessWidget {
  final String text;

  const MenuShortcut(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    if (HoverTooltipState.touch) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Text(text, style: TextStyle(color: FotionTheme.of(context).textTertiary, fontSize: 12, letterSpacing: 0.5)),
    );
  }
}

class MenuIcons {
  static const Map<String, FotionIconData> commands = {
    'text': FotionIcons.text,
    'heading1': FotionIcons.heading1,
    'heading2': FotionIcons.heading2,
    'heading3': FotionIcons.heading3,
    'heading4': FotionIcons.heading4,
    'heading5': FotionIcons.heading5,
    'heading6': FotionIcons.heading6,
    'bulletList': FotionIcons.bulletList,
    'orderedList': FotionIcons.orderedList,
    'taskList': FotionIcons.taskList,
    'toggle': FotionIcons.toggle,
    'quote': FotionIcons.quote,
    'callout': FotionIcons.callout,
    'code': FotionIcons.code,
    'divider': FotionIcons.divider,
    'image': FotionIcons.image,
    'video': FotionIcons.video,
    'file': FotionIcons.file,
    'youtube': FotionIcons.youtube,
    'calendar': FotionIcons.calendar,
  };

  static Widget? of(Object? icon, {double size = 18, Color? color}) {
    if (icon is Widget) return icon;
    final data = icon is FotionIconData ? icon : (icon is String ? commands[icon] : null);
    return data == null ? null : FotionIcon(data, size: size, color: color);
  }
}

class MenuKeys {
  static bool isEscape(KeyEvent event) => event is! KeyUpEvent && event.logicalKey == LogicalKeyboardKey.escape;
}
