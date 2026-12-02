import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

import '../settings.dart';

class UploadBox extends StatefulWidget {
  final FotionBlockController block;
  final Future<List<UploadFile>> Function(UploadKind kind) pick;

  const UploadBox({super.key, required this.block, required this.pick});

  static FotionBlock definition(Future<List<UploadFile>> Function(UploadKind kind) pick) => FotionBlock(
    name: 'uploadBox',
    slash: const BlockSlash(
      title: LocalizedText.translated({'en': 'Upload box', 'pl': 'Pole przesyłania'}),
      description: LocalizedText.translated({'en': 'Dropzone block that turns into a file.', 'pl': 'Blok do upuszczenia pliku.'}),
      icon: FotionIcons.paperclip,
      keywords: ['dropzone', 'upload', 'przeslij'],
    ),
    menu: [
      BlockMenuAction(
        id: 'toParagraph',
        label: const LocalizedText.translated({'en': 'Replace with text', 'pl': 'Zamień na tekst'}),
        run: (context) => context.editor.chain().focus().insertContentAt((from: context.position, to: context.position + context.node.nodeSize), {'type': 'paragraph'}).run(),
      ),
    ],
    widgetBuilder: (context, block) => UploadBox(block: block, pick: pick),
  );

  @override
  UploadBoxState createState() => UploadBoxState();
}

class UploadBoxState extends State<UploadBox> {
  FotionUploadTask? task;
  bool failed = false;

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<void> choose() async {
    if (task != null || !widget.block.editable) return;
    final files = await widget.pick(UploadKind.file);
    if (files.isNotEmpty) receive(files.first);
  }

  void receive(UploadFile file) {
    final upload = widget.block.upload(file, UploadKind.file);
    upload.progress.addListener(refresh);
    setState(() {
      task = upload;
      failed = false;
    });
    upload.future.then(
      (result) => widget.block.replaceWith({
        'type': 'file',
        'attrs': {'src': result.src, 'name': result.name ?? file.name, 'size': file.size, 'mimeType': file.mimeType},
      }),
      onError: (Object error) {
        if (mounted) {
          setState(() {
            task = null;
            failed = true;
          });
        }
        return false;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final current = task;
    final text = DemoTextScope.of(context);
    final touch = defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;
    final idle = touch ? text.pick('Tap to choose a file', 'Dotknij, aby wybrać plik') : text.pick('Drop a file here or click to choose', 'Upuść plik tutaj lub kliknij, aby wybrać');
    final label = current != null
        ? '${text.pick('Uploading…', 'Przesyłanie…')} ${(current.progress.value * 100).round()}%'
        : (failed ? text.pick('Upload failed', 'Nie udało się przesłać pliku') : idle);
    return PointerTap(
      onTap: choose,
      child: Container(
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: theme.border, width: 1.5),
          borderRadius: BorderRadius.circular(8),
          color: theme.hover,
        ),
        child: Text(label, style: TextStyle(color: theme.textSecondary, fontSize: 14)),
      ),
    );
  }
}
