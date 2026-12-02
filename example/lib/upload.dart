import 'dart:async';

import 'package:fotion/fotion.dart';

class DemoUpload {
  static const Duration tick = Duration(milliseconds: 120);

  static Future<UploadResult> handle(UploadFile file, UploadContext context) {
    final completer = Completer<UploadResult>();
    var progress = 0.0;
    late final Timer timer;
    timer = Timer.periodic(tick, (current) async {
      progress += 0.2;
      context.onProgress(progress.clamp(0, 1));
      if (progress < 0.999) return;
      timer.cancel();
      if (file.name.contains('fail')) {
        completer.completeError(StateError('Simulated failure'));
        return;
      }
      final path = file.path;
      if (path != null) {
        completer.complete(UploadResult(src: Uri.file(path).toString(), name: file.name, size: file.size, mimeType: file.mimeType));
        return;
      }
      final bytes = await file.read();
      final mimeType = file.mimeType.isEmpty ? 'application/octet-stream' : file.mimeType;
      final source = bytes.isEmpty ? 'memory:${file.name}' : Uri.dataFromBytes(bytes, mimeType: mimeType).toString();
      if (!completer.isCompleted) completer.complete(UploadResult(src: source, name: file.name, size: file.size, mimeType: file.mimeType));
    });
    context.signal.onCancel(() {
      timer.cancel();
      if (!completer.isCompleted) completer.completeError(StateError('Aborted'));
    });
    return completer.future;
  }
}
