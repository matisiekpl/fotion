import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../core/editor.dart';
import '../extensions/media.dart';
import '../extensions/ui.dart';
import '../extensions/upload.dart';
import '../i18n/labels.dart';
import '../theme/theme.dart';
import 'controls.dart';
import 'editor_view.dart';
import 'icons.dart';
import 'keys.dart';
import 'scope.dart';
import 'services.dart';

enum ResizeSide {
  left('left'),
  right('right'),
  bottomLeft('bottom-left'),
  bottomRight('bottom-right');

  const ResizeSide(this.value);

  final String value;

  bool get growsRight => this == right || this == bottomRight;
}

class SelectionOverlay extends StatelessWidget {
  final String id;
  final double radius;

  const SelectionOverlay({super.key, required this.id, this.radius = 3});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          key: FotionKeys.selectionOverlay(id),
          decoration: BoxDecoration(color: FotionTheme.of(context).blockSelection, borderRadius: BorderRadius.circular(radius)),
        ),
      ),
    );
  }
}

class ImageBlockView extends StatefulWidget {
  final FotionBlockController block;
  final bool selected;

  const ImageBlockView({super.key, required this.block, required this.selected});

  @override
  ImageBlockViewState createState() => ImageBlockViewState();
}

class ImageBlockViewState extends State<ImageBlockView> {
  static const double minimumWidth = 48;

  double? dragWidth;
  double startWidth = 0;
  double startX = 0;
  double maximumWidth = 0;
  ResizeSide? side;
  bool hovered = false;

  static double? number(Object? value) => value is num ? value.toDouble() : (value is String ? double.tryParse(value) : null);

  double? get ratio {
    final width = number(widget.block.attrs['width']);
    final height = number(widget.block.attrs['height']);
    return width != null && height != null && width > 0 ? height / width : null;
  }

  void start(ResizeSide resizeSide, Offset global, double width) {
    setState(() {
      side = resizeSide;
      startX = global.dx;
      startWidth = width;
      dragWidth = width;
    });
  }

  void update(Offset global) {
    final current = side;
    if (current == null) return;
    final delta = (global.dx - startX) * (current.growsRight ? 1 : -1);
    setState(() => dragWidth = (startWidth + delta).clamp(minimumWidth, math.max(minimumWidth, maximumWidth)));
  }

  void end() {
    final width = dragWidth;
    if (side == null || width == null) return;
    final rounded = width.round();
    final aspect = ratio;
    setState(() {
      side = null;
      dragWidth = null;
    });
    widget.block.update({'width': rounded, 'height': aspect != null ? (rounded * aspect).round() : widget.block.attrs['height']});
  }

  Widget handle(ResizeSide resizeSide, double width) {
    final vertical = resizeSide == ResizeSide.left || resizeSide == ResizeSide.right;
    final box = Container(
      width: vertical ? 6 : 12,
      height: vertical ? 48 : 12,
      decoration: BoxDecoration(
        color: const Color.fromRGBO(15, 15, 15, 0.6),
        border: Border.all(color: const Color.fromRGBO(255, 255, 255, 0.9)),
        borderRadius: BorderRadius.circular(vertical ? 4 : 3),
      ),
    );
    final drag = PointerDrag(
      key: FotionKeys.resizeHandle(resizeSide.value),
      cursor: vertical ? SystemMouseCursors.resizeLeftRight : (resizeSide == ResizeSide.bottomLeft ? SystemMouseCursors.resizeUpRight : SystemMouseCursors.resizeUpLeft),
      onStart: (global) => start(resizeSide, global, width),
      onUpdate: update,
      onEnd: end,
      child: box,
    );
    return switch (resizeSide) {
      ResizeSide.left => Positioned(left: 6, top: 0, bottom: 0, child: Center(child: drag)),
      ResizeSide.right => Positioned(right: 6, top: 0, bottom: 0, child: Center(child: drag)),
      ResizeSide.bottomLeft => Positioned(left: 6, bottom: 6, child: drag),
      ResizeSide.bottomRight => Positioned(right: 6, bottom: 6, child: drag),
    };
  }

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.of(context);
    final theme = FotionTheme.of(context);
    final attrs = widget.block.attrs;
    final src = attrs['src'] as String? ?? '';
    final id = attrs['id'] as String? ?? '';
    return LayoutBuilder(builder: (context, constraints) {
      maximumWidth = constraints.maxWidth;
      final width = math.min(dragWidth ?? number(attrs['width']) ?? constraints.maxWidth, constraints.maxWidth);
      final aspect = ratio;
      final height = aspect != null ? width * aspect : null;
      final image = ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Image(
          image: view.widget.services.imageProvider(src),
          width: width,
          height: height,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          semanticLabel: attrs['alt'] as String?,
          errorBuilder: (context, error, stackTrace) => Container(width: width, height: height ?? 120, color: theme.hover),
        ),
      );
      final showHandles = widget.block.editable && (hovered || widget.selected || side != null);
      return Align(
        alignment: Alignment.centerLeft,
        child: MouseRegion(
          onEnter: (event) => setState(() => hovered = true),
          onExit: (event) => setState(() => hovered = false),
          child: SizedBox(
            width: width,
            child: Stack(children: [
              image,
              if (widget.selected) SelectionOverlay(id: id),
              if (showHandles) for (final resizeSide in ResizeSide.values) handle(resizeSide, width),
            ]),
          ),
        ),
      );
    });
  }
}

class VideoPlaceholder extends StatelessWidget {
  final FotionVideoInfo video;

  const VideoPlaceholder({super.key, required this.video});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(color: const Color(0xFF000000), borderRadius: BorderRadius.circular(3)),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(color: Color(0x33FFFFFF), shape: BoxShape.circle),
              child: const Center(child: CustomPaint(size: Size(14, 16), painter: TrianglePainter(Color(0xFFFFFFFF)))),
            ),
            const SizedBox(height: 8),
            Text(video.name ?? '', style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13)),
          ]),
        ),
      ),
    );
  }
}

class VideoBlockView extends StatelessWidget {
  final FotionBlockController block;
  final bool selected;

  const VideoBlockView({super.key, required this.block, required this.selected});

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.of(context);
    final info = FotionVideoInfo(block.attrs['src'] as String?, block.attrs['name'] as String?, block.attrs['mimeType'] as String?);
    final builder = view.widget.services.videoBuilder;
    return Stack(children: [
      builder != null ? builder(context, info) : VideoPlaceholder(video: info),
      if (selected) SelectionOverlay(id: block.attrs['id'] as String? ?? ''),
    ]);
  }
}

class YoutubeBlockView extends StatelessWidget {
  final FotionBlockController block;
  final bool selected;

  const YoutubeBlockView({super.key, required this.block, required this.selected});

  static String? videoId(String? src) {
    final embed = YoutubeUrls.embedUrl(src);
    if (embed == null) return null;
    final path = Uri.tryParse(embed)?.pathSegments;
    return path == null || path.isEmpty ? null : path.last;
  }

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.of(context);
    final src = block.attrs['src'] as String?;
    final identifier = videoId(src);
    final id = block.attrs['id'] as String? ?? '';
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF000000),
          borderRadius: BorderRadius.circular(3),
          border: selected ? Border.all(color: FotionThemeData.accent, width: 2) : null,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          if (identifier != null)
            Image(
              image: view.widget.services.imageProvider('https://img.youtube.com/vi/$identifier/hqdefault.jpg'),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
            ),
          Center(
            child: PointerTap(
              key: FotionKeys.youtubePlay(id),
              onTap: src == null ? null : () => view.widget.services.launcher(src),
              child: Container(
                width: 68,
                height: 48,
                decoration: BoxDecoration(color: const Color(0xFFFF0000), borderRadius: BorderRadius.circular(12)),
                child: const Center(child: CustomPaint(size: Size(14, 16), painter: TrianglePainter(Color(0xFFFFFFFF)))),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class FileBlockView extends StatefulWidget {
  final FotionBlockController block;

  const FileBlockView({super.key, required this.block});

  static String formatSize(Object? value) {
    final bytes = value is num ? value.toDouble() : 0.0;
    if (bytes <= 0) return '';
    const units = ['B', 'KB', 'MB', 'GB'];
    final exponent = math.min((math.log(bytes) / math.log(1024)).floor(), units.length - 1);
    final scaled = bytes / math.pow(1024, exponent);
    return '${scaled.toStringAsFixed(exponent == 0 ? 0 : 1)} ${units[exponent]}';
  }

  @override
  FileBlockViewState createState() => FileBlockViewState();
}

class FileBlockViewState extends State<FileBlockView> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.of(context);
    final theme = FotionTheme.of(context);
    final attrs = widget.block.attrs;
    final src = attrs['src'] as String?;
    final size = FileBlockView.formatSize(attrs['size']);
    return MouseRegion(
      onEnter: (event) => setState(() => hovered = true),
      onExit: (event) => setState(() => hovered = false),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(color: hovered ? theme.hover : null, borderRadius: BorderRadius.circular(4)),
        child: Row(children: [
          FotionIcon(FotionIcons.file, size: 18, color: theme.textSecondary),
          const SizedBox(width: 8),
          Flexible(child: Text('${attrs['name'] ?? ''}', overflow: TextOverflow.ellipsis, maxLines: 1, style: TextStyle(color: theme.text, fontSize: 16, height: 1.5))),
          if (size.isNotEmpty) ...[const SizedBox(width: 8), Text(size, style: TextStyle(color: theme.textTertiary, fontSize: 12))],
          const Spacer(),
          if (src != null)
            Opacity(
              opacity: hovered ? 1 : 0,
              child: PointerTap(
                key: FotionKeys.fileDownload(attrs['id'] as String? ?? ''),
                onTap: () => view.widget.services.launcher(src),
                child: SizedBox.square(dimension: 24, child: Center(child: FotionIcon(FotionIcons.download, color: theme.textSecondary))),
              ),
            ),
        ]),
      ),
    );
  }
}

class MediaUploadView extends StatefulWidget {
  final FotionBlockController block;

  const MediaUploadView({super.key, required this.block});

  @override
  MediaUploadViewState createState() => MediaUploadViewState();
}

class MediaUploadViewState extends State<MediaUploadView> {
  FotionUploadTask? task;
  String name = '';
  bool dragging = false;
  EditorViewState? view;

  FotionBlockController get block => widget.block;

  EditorCore get editor => block.editor;

  String get id => block.attrs['id'] as String? ?? '';

  String get kind => block.attrs['kind'] as String? ?? 'file';

  bool get youtube => kind == 'youtube';

  UploadKind get uploadKind => UploadKind.values.firstWhere((value) => value.name == kind, orElse: () => UploadKind.file);

  bool get busy => task != null;

  bool get canOpen => block.editable && (youtube || UiStorage.of(editor).uploadEnabled) && !busy;

  FotionLabels get labels => view?.widget.labels ?? const FotionLabels.of(FotionLocale.en);

  String get title => switch (kind) {
        'youtube' => labels[LabelKey.embedYoutubeTitle],
        'image' => labels[LabelKey.uploadImageTitle],
        'video' => labels[LabelKey.uploadVideoTitle],
        _ => labels[LabelKey.uploadFileTitle],
      };

  FotionIconData get icon => switch (kind) {
        'youtube' => FotionIcons.youtube,
        'image' => FotionIcons.image,
        'video' => FotionIcons.video,
        _ => FotionIcons.fileUpload,
      };

  Rect? get anchor {
    final box = context.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = EditorViewScope.of(context);
    if (!identical(current, view)) {
      view?.uploadBoxes.remove(id);
      view = current;
    }
    view!.uploadBoxes[id] = this;
  }

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((duration) {
      final ui = UiStorage.of(editor);
      if (mounted && ui.pendingUpload != null && ui.pendingUpload == id) {
        ui.pendingUpload = null;
        open();
      }
    });
  }

  @override
  void dispose() {
    if (identical(view?.uploadBoxes[id], this)) view?.uploadBoxes.remove(id);
    task?.progress.removeListener(refresh);
    super.dispose();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  bool open() {
    if (!canOpen) return false;
    view?.widget.hooks.onMediaUpload?.call(this, anchor ?? Rect.zero);
    return true;
  }

  set dragOver(bool value) {
    final next = value && UiStorage.of(editor).uploadEnabled && !youtube;
    if (next != dragging) setState(() => dragging = next);
  }

  Future<void> chooseFile() async {
    final services = view?.widget.services;
    if (services == null || youtube) return;
    final files = await services.filePicker(uploadKind);
    if (files.isNotEmpty) startUpload(files.first);
  }

  bool startUpload(UploadFile file) {
    if (youtube || busy || !block.editable) return false;
    final kindToUpload = uploadKind;
    final upload = block.upload(file, kindToUpload);
    upload.progress.addListener(refresh);
    setState(() {
      dragging = false;
      task = upload;
      name = file.name;
    });
    upload.future.then(
      (result) => block.replaceWith(Uploader.of(editor).createContent(kindToUpload, result, file)),
      onError: (Object error) {
        upload.progress.removeListener(refresh);
        if (mounted) setState(() => task = null);
        return false;
      },
    );
    return true;
  }

  String? embed(String value) {
    if (!YoutubeUrls.isLinkBoxUrl(value)) return labels[LabelKey.youtubeInvalid];
    block.replaceWith({
      'type': 'youtube',
      'attrs': {'src': YoutubeUrls.normalizeLinkBoxUrl(value)},
    });
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final current = task;
    final foreground = dragging ? FotionThemeData.accent : theme.textSecondary;
    final style = TextStyle(color: foreground, fontSize: 14, height: 1.4);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: dragging ? theme.accentSoft : theme.hover,
        borderRadius: BorderRadius.circular(10),
        border: dragging ? Border.all(color: FotionThemeData.accent) : null,
      ),
      child: Row(children: [
        FotionIcon(icon, size: 24, strokeWidth: 1.5, color: foreground),
        const SizedBox(width: 12),
        if (current == null)
          Expanded(child: Text(dragging ? labels[LabelKey.dropFile] : title, style: style, overflow: TextOverflow.ellipsis, maxLines: 1))
        else ...[
          Expanded(child: Text('${labels[LabelKey.uploading]} $name', style: style, overflow: TextOverflow.ellipsis, maxLines: 1)),
          const SizedBox(width: 12),
          ProgressBar(progress: current.progress.value),
          const SizedBox(width: 12),
          PointerTap(
            key: FotionKeys.mediaUploadCancel(id),
            onTap: current.abort,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), child: Text(labels[LabelKey.cancel], style: style)),
          ),
        ],
      ]),
    );
  }
}

class ProgressBar extends StatelessWidget {
  final double progress;

  const ProgressBar({super.key, required this.progress});

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return Container(
      key: FotionKeys.uploadProgress,
      width: 120,
      height: 4,
      decoration: BoxDecoration(color: theme.active, borderRadius: BorderRadius.circular(2)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: progress.clamp(0.0, 1.0),
        heightFactor: 1,
        child: Container(decoration: BoxDecoration(color: FotionThemeData.accent, borderRadius: BorderRadius.circular(2))),
      ),
    );
  }
}

class UploadPlaceholderView extends StatefulWidget {
  final UploadPlaceholder placeholder;

  const UploadPlaceholderView({super.key, required this.placeholder});

  @override
  UploadPlaceholderViewState createState() => UploadPlaceholderViewState();
}

class UploadPlaceholderViewState extends State<UploadPlaceholderView> {
  late UploadTask task;

  @override
  void initState() {
    super.initState();
    task = widget.placeholder.task;
    task.listeners.add(progressChanged);
  }

  @override
  void didUpdateWidget(UploadPlaceholderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.placeholder.task, task)) {
      task.listeners.remove(progressChanged);
      task = widget.placeholder.task;
      task.listeners.add(progressChanged);
    }
  }

  @override
  void dispose() {
    task.listeners.remove(progressChanged);
    super.dispose();
  }

  void progressChanged(double progress) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final view = EditorViewScope.of(context);
    final theme = FotionTheme.of(context);
    final labels = view.widget.labels;
    final placeholder = widget.placeholder;
    final preview = placeholder.kind == UploadKind.image ? view.widget.services.uploadPreview(placeholder.file) : null;
    final style = TextStyle(color: theme.textSecondary, fontSize: 14, height: 1.4);
    return Container(
      key: FotionKeys.uploadPlaceholder,
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: theme.hover, borderRadius: BorderRadius.circular(4)),
      child: Row(children: [
        if (preview != null) ...[
          Opacity(
            opacity: 0.6,
            child: ClipRRect(borderRadius: BorderRadius.circular(3), child: Image(image: preview, width: 48, height: 48, fit: BoxFit.cover)),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(child: Text('${labels[LabelKey.uploading]} ${placeholder.file.name}', style: style, overflow: TextOverflow.ellipsis, maxLines: 1)),
        const SizedBox(width: 10),
        ProgressBar(progress: task.progress),
        const SizedBox(width: 10),
        PointerTap(
          key: FotionKeys.uploadCancel,
          onTap: task.abort,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), child: Text(labels[LabelKey.cancel], style: style)),
        ),
      ]),
    );
  }
}
