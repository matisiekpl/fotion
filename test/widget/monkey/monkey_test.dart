import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'monkey_support.dart';

void main() {
  const seeds = [11, 23, 37, 41, 59];
  const steps = 200;
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    for (final seed in seeds) {
      for (final nested in [false, true]) {
        testWidgets('monkey ${platform.name} seed $seed ${nested ? 'nested' : 'single'} scrollable', (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            final monkey = Monkey(tester, seed, nested);
            await monkey.start();
            await monkey.run(steps);
            await monkey.finish();
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  }
}
