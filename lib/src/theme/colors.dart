import '../i18n/labels.dart';

enum ColorToken {
  defaultColor('default', LabelKey.colorDefault),
  gray('gray', LabelKey.colorGray),
  brown('brown', LabelKey.colorBrown),
  orange('orange', LabelKey.colorOrange),
  yellow('yellow', LabelKey.colorYellow),
  green('green', LabelKey.colorGreen),
  blue('blue', LabelKey.colorBlue),
  purple('purple', LabelKey.colorPurple),
  pink('pink', LabelKey.colorPink),
  red('red', LabelKey.colorRed);

  const ColorToken(this.value, this.label);

  final String value;
  final LabelKey label;

  static bool isColorToken(Object? value) => values.any((token) => token.value == value);

  static ColorToken? parse(Object? value) {
    for (final token in values) {
      if (token.value == value) return token;
    }
    return null;
  }
}
