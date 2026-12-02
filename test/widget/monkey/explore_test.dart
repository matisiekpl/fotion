import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'monkey_support.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    for (final seed in const [113, 121]) {
      for (final nested in [false, true]) {
        testWidgets('explore ${platform.name} seed $seed ${nested ? 'nested' : 'single'}', (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            final monkey = Monkey(tester, seed, nested);
            await monkey.start();
            await monkey.run(300);
            debugPrint('KNOWN ${platform.name} $seed $nested ${monkey.known}');
            await monkey.finish();
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  }
}
