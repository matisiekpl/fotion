import 'package:flutter/widgets.dart';

import '../i18n/labels.dart';
import '../theme/theme.dart';
import '../view/controls.dart';
import '../view/keys.dart';
import '../view/media.dart';
import 'context.dart';
import 'floating.dart';
import 'input.dart';

class MenuButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const MenuButton({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return PointerTap(
      onTap: onTap,
      child: Container(
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: FotionThemeData.accent, borderRadius: BorderRadius.circular(6)),
        child: Text(label, style: const TextStyle(color: Color(0xFFFFFFFF), fontWeight: FontWeight.w500)),
      ),
    );
  }
}

class MediaUploadPopover extends StatefulWidget {
  final MenuContext menu;
  final MediaUploadViewState box;
  final VoidCallback onClose;

  const MediaUploadPopover({super.key, required this.menu, required this.box, required this.onClose});

  @override
  MediaUploadPopoverState createState() => MediaUploadPopoverState();
}

class MediaUploadPopoverState extends State<MediaUploadPopover> {
  final TextEditingController link = TextEditingController();
  String? error;

  @override
  void dispose() {
    link.dispose();
    super.dispose();
  }

  void embed() {
    final message = widget.box.embed(link.text);
    if (message != null) {
      setState(() => error = message);
      return;
    }
    widget.onClose();
    widget.menu.refocus();
  }

  void choose() {
    widget.onClose();
    widget.box.chooseFile();
  }

  KeyEventResult key(KeyEvent event) {
    if (!MenuKeys.isEscape(event)) return KeyEventResult.ignored;
    widget.onClose();
    widget.menu.refocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.menu.labels;
    final children = widget.box.youtube
        ? [
            MenuInput(
              key: FotionKeys.mediaLink,
              controller: link,
              autofocus: true,
              keyboardType: TextInputType.url,
              placeholder: labels[LabelKey.youtubePlaceholder],
              onChanged: (value) => setState(() => error = null),
              onSubmitted: (value) => embed(),
              onKey: key,
              height: 32,
            ),
            if (error != null) Text(error!, key: FotionKeys.mediaError, style: const TextStyle(color: FotionThemeData.danger, fontSize: 12)),
            MenuButton(key: FotionKeys.mediaEmbed, label: labels[LabelKey.youtubeEmbed], onTap: embed),
          ]
        : [MenuButton(key: FotionKeys.mediaChoose, label: labels[LabelKey.chooseFile], onTap: choose)];
    return MenuSurface(
      key: FotionKeys.mediaPopover,
      width: 320,
      padding: const EdgeInsets.all(12),
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (node, event) => key(event),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: children),
      ),
    );
  }
}
