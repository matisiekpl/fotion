import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DemoTheme {
  auto(FotionThemeMode.auto),
  light(FotionThemeMode.light),
  dark(FotionThemeMode.dark),
  system(FotionThemeMode.system);

  const DemoTheme(this.mode);

  final FotionThemeMode mode;

  static DemoTheme parse(String? value) => DemoTheme.values.firstWhere((theme) => theme.name == value, orElse: () => DemoTheme.system);
}

class DemoSettings extends ChangeNotifier {
  static const String themeKey = 'fotion-demo-theme';
  static const String localeKey = 'fotion-demo-locale';

  DemoTheme theme = DemoTheme.system;
  FotionLocale locale = FotionLocale.en;
  bool editable = true;

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    theme = DemoTheme.parse(preferences.getString(themeKey));
    locale = FotionLocale.values.firstWhere((value) => value.name == preferences.getString(localeKey), orElse: () => FotionLocale.en);
    notifyListeners();
  }

  Future<void> setTheme(DemoTheme value) async {
    theme = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(themeKey, value.name);
  }

  Future<void> setLocale(FotionLocale value) async {
    locale = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(localeKey, value.name);
  }

  void setEditable(bool value) {
    editable = value;
    notifyListeners();
  }

  bool dark(Brightness platform) => theme == DemoTheme.dark || (theme != DemoTheme.light && platform == Brightness.dark);
}

class DemoPalette {
  final bool dark;

  const DemoPalette(this.dark);

  Color get page => dark ? const Color(0xFF111111) : const Color(0xFFF7F7F5);

  Color get card => dark ? const Color(0xFF191919) : const Color(0xFFFFFFFF);

  Color get text => dark ? const Color.fromRGBO(255, 255, 255, 0.81) : const Color.fromRGBO(55, 53, 47, 1);

  Color get secondary => dark ? const Color.fromRGBO(255, 255, 255, 0.46) : const Color.fromRGBO(55, 53, 47, 0.65);

  Color get border => dark ? const Color.fromRGBO(255, 255, 255, 0.13) : const Color.fromRGBO(55, 53, 47, 0.16);

  Color get header => dark ? const Color(0xEE111111) : const Color(0xEEF7F7F5);
}

class DemoPaletteScope extends InheritedWidget {
  final DemoPalette palette;

  const DemoPaletteScope({super.key, required this.palette, required super.child});

  static DemoPalette of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DemoPaletteScope>()?.palette ?? const DemoPalette(false);

  @override
  bool updateShouldNotify(DemoPaletteScope oldWidget) => oldWidget.palette.dark != palette.dark;
}

class DemoText {
  final FotionLocale locale;

  const DemoText(this.locale);

  String pick(String english, String polish) => locale == FotionLocale.pl ? polish : english;
}

class DemoTextScope extends InheritedWidget {
  final DemoText text;

  const DemoTextScope({super.key, required this.text, required super.child});

  static DemoText of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DemoTextScope>()?.text ?? const DemoText(FotionLocale.en);

  @override
  bool updateShouldNotify(DemoTextScope oldWidget) => oldWidget.text.locale != text.locale;
}
