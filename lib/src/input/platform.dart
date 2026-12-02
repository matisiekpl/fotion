enum KeyboardPlatform { apple, windows, other }

class KeyboardPlatformSettings {
  static KeyboardPlatform current = KeyboardPlatform.other;

  static bool get isApple => current == KeyboardPlatform.apple;

  static bool get isWindows => current == KeyboardPlatform.windows;
}
