import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import 'controls.dart';
import 'media.dart';
import 'services.dart';

class FotionVideoPlayer extends StatefulWidget {
  final FotionVideoInfo video;

  const FotionVideoPlayer({super.key, required this.video});

  static Widget builder(BuildContext context, FotionVideoInfo video) => FotionVideoPlayer(key: ValueKey(video.src), video: video);

  @override
  FotionVideoPlayerState createState() => FotionVideoPlayerState();
}

class FotionVideoPlayerState extends State<FotionVideoPlayer> {
  VideoPlayerController? controller;
  bool ready = false;

  @override
  void initState() {
    super.initState();
    final source = widget.video.src;
    final uri = source == null ? null : Uri.tryParse(source);
    if (uri == null) return;
    final created = uri.scheme == 'file' ? VideoPlayerController.file(File.fromUri(uri)) : VideoPlayerController.networkUrl(uri);
    controller = created;
    created.initialize().then((value) {
      if (mounted) setState(() => ready = true);
    }, onError: (Object error) {});
    created.addListener(refresh);
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    controller?.removeListener(refresh);
    controller?.dispose();
    super.dispose();
  }

  void toggle() {
    final current = controller;
    if (current == null || !ready) return;
    current.value.isPlaying ? current.pause() : current.play();
  }

  @override
  Widget build(BuildContext context) {
    final current = controller;
    if (current == null || !ready) return VideoPlaceholder(video: widget.video);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: AspectRatio(
        aspectRatio: current.value.aspectRatio,
        child: Stack(fit: StackFit.expand, children: [
          VideoPlayer(current),
          if (!current.value.isPlaying)
            Center(
              child: PointerTap(
                onTap: toggle,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
                  child: const Center(child: CustomPaint(size: Size(14, 16), painter: TrianglePainter(Color(0xFFFFFFFF)))),
                ),
              ),
            )
          else
            Positioned.fill(child: PointerTap(onTap: toggle, child: const SizedBox.expand())),
        ]),
      ),
    );
  }
}
