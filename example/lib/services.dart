import 'package:flutter/foundation.dart';
import 'package:fotion/fotion.dart';

import 'desktop_drop.dart';

class DemoServices {
  static bool get desktop => !kIsWeb && (defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux);

  static FotionServices platform() => FotionServices(dropTarget: desktop ? DemoDesktopDrop.builder : null, videoBuilder: FotionVideoPlayer.builder);
}
