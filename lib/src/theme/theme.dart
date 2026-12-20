import 'package:flutter/widgets.dart';

import 'colors.dart';

enum FotionThemeMode { auto, light, dark, system }

class FotionThemeData {
  const FotionThemeData({
    required this.brightness,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.placeholder,
    required this.background,
    required this.surface,
    required this.hover,
    required this.active,
    required this.border,
    required this.divider,
    required this.menuBorder,
    required this.selection,
    required this.blockSelection,
    required this.accentSoft,
    required this.codeBackground,
    required this.scrollbar,
    required this.shadows,
    required this.textColors,
    required this.backgroundColors,
  });

  static const Color accent = Color(0xFF2383E2);
  static const Color accentHover = Color(0xFF0077D4);
  static const Color danger = Color(0xFFEB5757);
  static const Color inlineCode = Color(0xFFEB5757);
  static const Color inlineCodeBackground = Color.fromRGBO(135, 131, 120, 0.15);
  static const double radius = 6;
  static const double gutter = 58;
  static const double narrowGutter = 24;
  static const double narrowWidth = 640;
  static const double fontSize = 16;
  static const double lineHeight = 1.5;
  static const double inlineLineHeight = 1.2;
  static const List<String> fontFamilyFallback = ['.AppleSystemUIFont', '-apple-system', 'BlinkMacSystemFont', 'Segoe UI', 'Helvetica', 'Arial', 'Apple Color Emoji', 'Segoe UI Emoji'];
  static const List<String> monospaceFamilyFallback = ['SFMono-Regular', 'Menlo', 'Consolas', 'Liberation Mono', 'Courier', 'monospace'];

  final Brightness brightness;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color placeholder;
  final Color background;
  final Color surface;
  final Color hover;
  final Color active;
  final Color border;
  final Color divider;
  final Color menuBorder;
  final Color selection;
  final Color blockSelection;
  final Color accentSoft;
  final Color codeBackground;
  final Color scrollbar;
  final List<BoxShadow> shadows;
  final Map<ColorToken, Color> textColors;
  final Map<ColorToken, Color> backgroundColors;

  bool get isDark => brightness == Brightness.dark;

  Color textColor(ColorToken token) => textColors[token]!;

  Color backgroundColor(ColorToken token) => backgroundColors[token]!;

  static const FotionThemeData light = FotionThemeData(
    brightness: Brightness.light,
    text: Color.fromRGBO(55, 53, 47, 1),
    textSecondary: Color.fromRGBO(55, 53, 47, 0.65),
    textTertiary: Color.fromRGBO(55, 53, 47, 0.45),
    placeholder: Color.fromRGBO(55, 53, 47, 0.35),
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    hover: Color.fromRGBO(55, 53, 47, 0.08),
    active: Color.fromRGBO(55, 53, 47, 0.16),
    border: Color.fromRGBO(55, 53, 47, 0.16),
    divider: Color.fromRGBO(55, 53, 47, 0.09),
    menuBorder: Color(0x00000000),
    selection: Color.fromRGBO(35, 131, 226, 0.28),
    blockSelection: Color.fromRGBO(35, 131, 226, 0.14),
    accentSoft: Color.fromRGBO(35, 131, 226, 0.12),
    codeBackground: Color(0xFFF7F6F3),
    scrollbar: Color.fromRGBO(55, 53, 47, 0.2),
    shadows: [
      BoxShadow(color: Color.fromRGBO(15, 15, 15, 0.05), spreadRadius: 1),
      BoxShadow(color: Color.fromRGBO(15, 15, 15, 0.1), offset: Offset(0, 3), blurRadius: 6),
      BoxShadow(color: Color.fromRGBO(15, 15, 15, 0.2), offset: Offset(0, 9), blurRadius: 24),
    ],
    textColors: {
      ColorToken.defaultColor: Color.fromRGBO(55, 53, 47, 1),
      ColorToken.gray: Color(0xFF787774),
      ColorToken.brown: Color(0xFF9F6B53),
      ColorToken.orange: Color(0xFFD9730D),
      ColorToken.yellow: Color(0xFFCB912F),
      ColorToken.green: Color(0xFF448361),
      ColorToken.blue: Color(0xFF337EA9),
      ColorToken.purple: Color(0xFF9065B0),
      ColorToken.pink: Color(0xFFC14C8A),
      ColorToken.red: Color(0xFFD44C47),
    },
    backgroundColors: {
      ColorToken.defaultColor: Color(0x00000000),
      ColorToken.gray: Color(0xFFF1F1EF),
      ColorToken.brown: Color(0xFFF4EEEE),
      ColorToken.orange: Color(0xFFFBECDD),
      ColorToken.yellow: Color(0xFFFBF3DB),
      ColorToken.green: Color(0xFFEDF3EC),
      ColorToken.blue: Color(0xFFE7F3F8),
      ColorToken.purple: Color(0xFFF6F3F9),
      ColorToken.pink: Color(0xFFFAF1F5),
      ColorToken.red: Color(0xFFFDEBEC),
    },
  );

  static const FotionThemeData dark = FotionThemeData(
    brightness: Brightness.dark,
    text: Color.fromRGBO(255, 255, 255, 0.81),
    textSecondary: Color.fromRGBO(255, 255, 255, 0.46),
    textTertiary: Color.fromRGBO(255, 255, 255, 0.28),
    placeholder: Color.fromRGBO(255, 255, 255, 0.28),
    background: Color(0xFF191919),
    surface: Color(0xFF252525),
    hover: Color.fromRGBO(255, 255, 255, 0.055),
    active: Color.fromRGBO(255, 255, 255, 0.1),
    border: Color.fromRGBO(255, 255, 255, 0.13),
    divider: Color.fromRGBO(255, 255, 255, 0.094),
    menuBorder: Color.fromRGBO(255, 255, 255, 0.094),
    selection: Color.fromRGBO(35, 131, 226, 0.35),
    blockSelection: Color.fromRGBO(35, 131, 226, 0.22),
    accentSoft: Color.fromRGBO(35, 131, 226, 0.25),
    codeBackground: Color.fromRGBO(255, 255, 255, 0.03),
    scrollbar: Color.fromRGBO(255, 255, 255, 0.2),
    shadows: [
      BoxShadow(color: Color.fromRGBO(15, 15, 15, 0.1), spreadRadius: 1),
      BoxShadow(color: Color.fromRGBO(15, 15, 15, 0.2), offset: Offset(0, 3), blurRadius: 6),
      BoxShadow(color: Color.fromRGBO(15, 15, 15, 0.4), offset: Offset(0, 9), blurRadius: 24),
    ],
    textColors: {
      ColorToken.defaultColor: Color.fromRGBO(255, 255, 255, 0.81),
      ColorToken.gray: Color(0xFF9B9B9B),
      ColorToken.brown: Color(0xFFBA856F),
      ColorToken.orange: Color(0xFFC77D48),
      ColorToken.yellow: Color(0xFFCA9849),
      ColorToken.green: Color(0xFF529E72),
      ColorToken.blue: Color(0xFF379AD3),
      ColorToken.purple: Color(0xFF9D68D3),
      ColorToken.pink: Color(0xFFD15796),
      ColorToken.red: Color(0xFFDF5452),
    },
    backgroundColors: {
      ColorToken.defaultColor: Color(0x00000000),
      ColorToken.gray: Color(0xFF2F2F2F),
      ColorToken.brown: Color(0xFF4A3228),
      ColorToken.orange: Color(0xFF5C3B23),
      ColorToken.yellow: Color(0xFF564328),
      ColorToken.green: Color(0xFF243D30),
      ColorToken.blue: Color(0xFF143A4E),
      ColorToken.purple: Color(0xFF3C2D49),
      ColorToken.pink: Color(0xFF4E2C3C),
      ColorToken.red: Color(0xFF522E2A),
    },
  );

  static FotionThemeData resolve(FotionThemeMode mode, BuildContext context) {
    final brightness = switch (mode) {
      FotionThemeMode.light => Brightness.light,
      FotionThemeMode.dark => Brightness.dark,
      FotionThemeMode.system => MediaQuery.platformBrightnessOf(context),
      FotionThemeMode.auto => FotionBrightness.of(context),
    };
    return brightness == Brightness.dark ? dark : light;
  }
}

class FotionBrightness extends InheritedWidget {
  const FotionBrightness({super.key, required this.brightness, required super.child});

  final Brightness brightness;

  static Brightness of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FotionBrightness>()?.brightness ?? Brightness.light;

  @override
  bool updateShouldNotify(FotionBrightness oldWidget) => oldWidget.brightness != brightness;
}

class FotionTheme extends InheritedWidget {
  const FotionTheme({super.key, required this.data, required super.child});

  final FotionThemeData data;

  static FotionThemeData of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FotionTheme>()?.data ?? FotionThemeData.light;

  @override
  bool updateShouldNotify(FotionTheme oldWidget) => oldWidget.data != data;
}
