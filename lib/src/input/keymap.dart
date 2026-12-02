import '../state/state.dart';
import 'platform.dart';

typedef KeyDownHandler = bool Function(EditorViewInterface view, EditorKeyEvent event);

class Keymap {
  static final RegExp separator = RegExp(r'-(?!$)');
  static final RegExp metaModifier = RegExp(r'^(cmd|meta|m)$', caseSensitive: false);
  static final RegExp altModifier = RegExp(r'^a(lt)?$', caseSensitive: false);
  static final RegExp ctrlModifier = RegExp(r'^(c|ctrl|control)$', caseSensitive: false);
  static final RegExp shiftModifier = RegExp(r'^s(hift)?$', caseSensitive: false);
  static final RegExp modModifier = RegExp(r'^mod$', caseSensitive: false);

  static const Map<String, String> keyNameAliases = {
    'Esc': 'Escape',
    'Del': 'Delete',
    'Left': 'ArrowLeft',
    'Up': 'ArrowUp',
    'Right': 'ArrowRight',
    'Down': 'ArrowDown',
  };

  static String normalizeKeyName(String name, [KeyboardPlatform? platform]) {
    final apple = (platform ?? KeyboardPlatformSettings.current) == KeyboardPlatform.apple;
    final parts = name.split(separator);
    var result = parts[parts.length - 1];
    if (result == 'Space') result = ' ';
    var alt = false;
    var ctrl = false;
    var shift = false;
    var meta = false;
    for (var index = 0; index < parts.length - 1; index++) {
      final modifier = parts[index];
      if (metaModifier.hasMatch(modifier)) {
        meta = true;
      } else if (altModifier.hasMatch(modifier)) {
        alt = true;
      } else if (ctrlModifier.hasMatch(modifier)) {
        ctrl = true;
      } else if (shiftModifier.hasMatch(modifier)) {
        shift = true;
      } else if (modModifier.hasMatch(modifier)) {
        if (apple) {
          meta = true;
        } else {
          ctrl = true;
        }
      } else {
        throw ArgumentError('Unrecognized modifier name: $modifier');
      }
    }
    if (alt) result = 'Alt-$result';
    if (ctrl) result = 'Ctrl-$result';
    if (meta) result = 'Meta-$result';
    if (shift) result = 'Shift-$result';
    return result;
  }

  static Map<String, Command> normalize(Map<String, Command> bindings, [KeyboardPlatform? platform]) {
    return {for (final entry in bindings.entries) normalizeKeyName(entry.key, platform): entry.value};
  }

  static String modifiers(String name, EditorKeyEvent event, [bool shift = true]) {
    var result = name;
    if (event.altKey) result = 'Alt-$result';
    if (event.ctrlKey) result = 'Ctrl-$result';
    if (event.metaKey) result = 'Meta-$result';
    if (shift && event.shiftKey) result = 'Shift-$result';
    return result;
  }

  static String keyName(EditorKeyEvent event) {
    var name = event.key;
    if (name.isEmpty || name == 'Unidentified') name = event.baseKey ?? (event.key.isEmpty ? 'Unidentified' : event.key);
    return keyNameAliases[name] ?? name;
  }

  static KeyDownHandler keydownHandler(Map<String, Command> bindings, [KeyboardPlatform? platform]) {
    final resolvedPlatform = platform ?? KeyboardPlatformSettings.current;
    final map = normalize(bindings, resolvedPlatform);
    return (view, event) {
      final name = keyName(event);
      final direct = map[modifiers(name, event)];
      if (direct != null && direct(view.state, view.dispatch, view)) return true;
      if (name.length == 1 && name != ' ') {
        if (event.shiftKey) {
          final noShift = map[modifiers(name, event, false)];
          if (noShift != null && noShift(view.state, view.dispatch, view)) return true;
        }
        final baseName = event.baseKey;
        if ((event.altKey || event.metaKey || event.ctrlKey) &&
            !(resolvedPlatform == KeyboardPlatform.windows && event.ctrlKey && event.altKey) &&
            baseName != null &&
            baseName != name) {
          final fromCode = map[modifiers(baseName, event)];
          if (fromCode != null && fromCode(view.state, view.dispatch, view)) return true;
        }
      }
      return false;
    };
  }

  static Plugin keymap(Map<String, Command> bindings, [KeyboardPlatform? platform]) {
    return Plugin(PluginSpec(props: PluginProps(handleKeyDown: keydownHandler(bindings, platform))));
  }
}
