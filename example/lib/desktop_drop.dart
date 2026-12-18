import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

class DemoDesktopDrop {
  static Widget builder(Widget child, FotionDropCallbacks callbacks) {
    return DropTarget(
      onDragEntered: (details) => callbacks.onUpdate(details.globalPosition),
      onDragUpdated: (details) => callbacks.onUpdate(details.globalPosition),
      onDragExited: (details) => callbacks.onExit(),
      onDragDone: (details) async {
        final files = <UploadFile>[];
        for (final item in details.files) {
          if (item is DropItemDirectory) continue;
          files.add(UploadFile(
            name: item.name,
            size: await item.length(),
            mimeType: item.mimeType ?? FotionServices.mimeTypeOf(item.name),
            reader: item.readAsBytes,
          ));
        }
        callbacks.onDrop(details.globalPosition, files);
      },
      child: child,
    );
  }
}
