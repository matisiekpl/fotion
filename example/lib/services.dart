import 'package:flutter/foundation.dart';
import 'package:fotion/fotion.dart';

class DemoServices {
  static bool get desktop => !kIsWeb && (defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux);

  static FotionServices platform() => FotionServices(dropTarget: desktop ? FotionDesktopDrop.builder : null, videoBuilder: FotionVideoPlayer.builder);
}
