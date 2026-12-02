import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';
import '../view/icons.dart';

class MenuInput extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String placeholder;
  final bool autofocus;
  final bool selectAll;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final KeyEventResult Function(KeyEvent event)? onKey;
  final VoidCallback? onBlur;
  final double height;
  final TextInputType keyboardType;
  final bool filled;
  final FotionIconData? icon;

  const MenuInput({
    super.key,
    required this.controller,
    this.focusNode,
    this.placeholder = '',
    this.autofocus = false,
    this.selectAll = false,
    this.onSubmitted,
    this.onChanged,
    this.onKey,
    this.onBlur,
    this.height = 30,
    this.filled = false,
    this.icon,
    this.keyboardType = TextInputType.text,
  });

  @override
  MenuInputState createState() => MenuInputState();
}

class MenuInputState extends State<MenuInput> {
  FocusNode? ownedFocusNode;

  FocusNode get focusNode => widget.focusNode ?? (ownedFocusNode ??= FocusNode(debugLabel: 'fotion-menu-input'));

  @override
  void initState() {
    super.initState();
    focusNode.addListener(focusChanged);
    widget.controller.addListener(refresh);
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((duration) {
        if (!mounted) return;
        focusNode.requestFocus();
        if (widget.selectAll) widget.controller.selection = TextSelection(baseOffset: 0, extentOffset: widget.controller.text.length);
      });
    }
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  void focusChanged() {
    if (!focusNode.hasFocus) widget.onBlur?.call();
  }

  @override
  void dispose() {
    focusNode.removeListener(focusChanged);
    widget.controller.removeListener(refresh);
    ownedFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final style = TextStyle(color: theme.text, fontSize: widget.filled ? 17 : 14, height: 1.3, fontFamilyFallback: FotionThemeData.fontFamilyFallback);
    final icon = widget.icon;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) => widget.onKey?.call(event) ?? KeyEventResult.ignored,
      child: Container(
        height: widget.height,
        padding: EdgeInsets.symmetric(horizontal: widget.filled ? 12 : 8),
        alignment: Alignment.centerLeft,
        decoration: widget.filled
            ? BoxDecoration(color: theme.hover, borderRadius: BorderRadius.circular(10))
            : BoxDecoration(border: Border.all(color: theme.border), borderRadius: BorderRadius.circular(6)),
        child: Row(children: [
          if (icon != null) Padding(padding: const EdgeInsets.only(right: 8), child: FotionIcon(icon, size: 20, color: theme.textSecondary)),
          Expanded(
            child: Stack(alignment: Alignment.centerLeft, children: [
          if (widget.controller.text.isEmpty) IgnorePointer(child: Text(widget.placeholder, maxLines: 1, style: style.copyWith(color: theme.placeholder))),
          EditableText(
            controller: widget.controller,
            focusNode: focusNode,
            style: style,
            cursorColor: theme.text,
            backgroundCursorColor: theme.textTertiary,
            selectionColor: theme.selection,
            keyboardAppearance: theme.brightness,
            keyboardType: widget.keyboardType,
            textInputAction: TextInputAction.done,
            maxLines: 1,
            onChanged: widget.onChanged,
            onSubmitted: widget.onSubmitted,
          ),
            ]),
          ),
        ]),
      ),
    );
  }
}
