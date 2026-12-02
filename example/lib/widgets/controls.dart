import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

import '../settings.dart';

class DemoButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const DemoButton({super.key, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: PointerTap(
        onTap: onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: palette.border),
            borderRadius: BorderRadius.circular(6),
            color: palette.card,
          ),
          child: Text(label, style: TextStyle(color: palette.text, fontSize: 13)),
        ),
      ),
    );
  }
}

class DemoSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const DemoSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    return PointerTap(
      onTap: () => onChanged(!value),
      child: Container(
        width: 30,
        height: 18,
        padding: const EdgeInsets.all(2),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(color: value ? FotionThemeData.accent : palette.border, borderRadius: BorderRadius.circular(9)),
        child: Container(
          width: 14,
          height: 14,
          decoration: const BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle),
        ),
      ),
    );
  }
}

class DemoSelect<T> extends StatefulWidget {
  final T value;
  final List<T> options;
  final String Function(T option) label;
  final ValueChanged<T> onChanged;

  const DemoSelect({super.key, required this.value, required this.options, required this.label, required this.onChanged});

  @override
  DemoSelectState<T> createState() => DemoSelectState<T>();
}

class DemoSelectState<T> extends State<DemoSelect<T>> {
  bool open = false;

  Rect? get rect {
    final box = context.findRenderObject() as RenderBox?;
    return box == null || !box.attached || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  void choose(T option) {
    setState(() => open = false);
    widget.onChanged(option);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PointerTap(
          onTap: () => setState(() => open = !open),
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border.all(color: palette.border),
              borderRadius: BorderRadius.circular(6),
              color: palette.card,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.label(widget.value), style: TextStyle(color: palette.text, fontSize: 13)),
                const SizedBox(width: 6),
                FotionIcon(FotionIcons.chevronDown, size: 12, color: palette.secondary),
              ],
            ),
          ),
        ),
        if (open)
          FloatingPortal(
            anchor: () => rect,
            placement: FloatingPlacement.bottomEnd,
            onDismiss: () => setState(() => open = false),
            builder: (context) => FotionTheme(
              data: palette.dark ? FotionThemeData.dark : FotionThemeData.light,
              child: MenuSurface(
                minimumWidth: 120,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final option in widget.options)
                      MenuItem(key: ValueKey('option-${widget.label(option)}'), title: widget.label(option), selected: option == widget.value, onTap: () => choose(option)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class DemoInput extends StatefulWidget {
  final String placeholder;
  final ValueChanged<String> onChanged;

  const DemoInput({super.key, required this.placeholder, required this.onChanged});

  @override
  DemoInputState createState() => DemoInputState();
}

class DemoInputState extends State<DemoInput> {
  final TextEditingController text = TextEditingController();
  final FocusNode focusNode = FocusNode(debugLabel: 'demo-input');

  @override
  void dispose() {
    text.dispose();
    focusNode.dispose();
    super.dispose();
  }

  void clear() {
    text.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final style = TextStyle(color: theme.text, fontSize: 14);
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border.all(color: theme.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          ListenableBuilder(
            listenable: text,
            builder: (context, child) => text.text.isEmpty
                ? IgnorePointer(
                    child: Text(widget.placeholder, style: style.copyWith(color: theme.placeholder)),
                  )
                : const SizedBox.shrink(),
          ),
          EditableText(
            controller: text,
            focusNode: focusNode,
            style: style,
            cursorColor: theme.text,
            backgroundCursorColor: theme.textTertiary,
            keyboardAppearance: theme.brightness,
            maxLines: 1,
            textInputAction: TextInputAction.done,
            onChanged: widget.onChanged,
          ),
        ],
      ),
    );
  }
}

class DemoCard extends StatelessWidget {
  final Widget child;

  const DemoCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    return Container(
      padding: const EdgeInsets.only(top: 32),
      decoration: BoxDecoration(color: palette.card, borderRadius: BorderRadius.circular(8)),
      child: child,
    );
  }
}

class DemoScroll extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double maximumWidth;
  final Color? color;

  const DemoScroll({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(16, 24, 16, 48), this.maximumWidth = 960, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      child: SingleChildScrollView(
        padding: padding,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maximumWidth),
            child: child,
          ),
        ),
      ),
    );
  }
}
