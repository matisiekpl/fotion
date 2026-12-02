import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/widgets.dart';

import '../core/editor.dart';
import 'services.dart';

class FotionDesktopDrop {
  static Widget builder(Widget child, FotionDropCallbacks callbacks) {
    return DropTarget(
      onEnter: (details) => callbacks.onUpdate(details.globalPosition),
      onMove: (details) => callbacks.onUpdate(details.globalPosition),
      onLeave: callbacks.onExit,
      onDrop: (details) async {
        final files = <UploadFile>[];
        for (final item in details.items) {
          if (item is! DropFileItem) continue;
          files.add(UploadFile(
            name: item.name,
            size: await item.file.length() ?? 0,
            mimeType: item.mimeType ?? FotionServices.mimeTypeOf(item.name),
            reader: item.file.readAsBytes,
          ));
        }
        callbacks.onDrop(details.globalPosition, files);
      },
      child: child,
    );
  }
}
