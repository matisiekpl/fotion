import 'package:collection/collection.dart';

import 'en.dart';
import 'key.dart';
import 'pl.dart';

export 'key.dart';

enum FotionLocale {
  en,
  pl;

  Map<LabelKey, String> get defaults => switch (this) {
    FotionLocale.en => enLabels,
    FotionLocale.pl => plLabels,
  };

  String get languageTag => name;
}

class FotionLabels {
  const FotionLabels.of(this.locale, [this.overrides = const {}]);

  final FotionLocale locale;
  final Map<LabelKey, String> overrides;

  String operator [](LabelKey key) => overrides[key] ?? locale.defaults[key]!;

  @override
  bool operator ==(Object other) =>
      other is FotionLabels && other.locale == locale && const MapEquality<LabelKey, String>().equals(other.overrides, overrides);

  @override
  int get hashCode => Object.hash(locale, const MapEquality<LabelKey, String>().hash(overrides));
}
