import 'package:flutter/foundation.dart';

import '../commands/registry.dart';
import '../core/editor.dart';
import '../i18n/labels.dart';
import '../state/state.dart' as pm;
import '../theme/colors.dart';
import '../view/editor_view.dart';
import '../view/services.dart';

class MenuContext {
  final EditorCore editor;
  final EditorViewState view;
  final FotionLabels labels;
  final List<CommandItem> commands;
  final List<ColorToken> textColors;
  final List<ColorToken> highlightColors;
  final FotionServices services;
  final String locale;
  final DateTime Function() today;

  const MenuContext({
    required this.editor,
    required this.view,
    required this.labels,
    required this.commands,
    required this.textColors,
    required this.highlightColors,
    required this.services,
    required this.locale,
    required this.today,
  });

  List<CommandItem> get turnIntoItems => [for (final item in commands) if (item.turnInto) item];

  bool get apple => defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;

  bool get mobile => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  void refocus() {
    if (!mobile) view.requestFocus();
  }

  void select(pm.Selection selection) => editor.dispatch(editor.state.transaction.setSelection(selection));

  static String colorLabel(FotionLabels labels, ColorToken token) => labels[token.label];
}
