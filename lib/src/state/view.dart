import 'state.dart';

abstract class EditorViewInterface {
  EditorState get state;

  void dispatch(Transaction transaction);

  bool get editable;

  bool get composing;

  bool endOfTextblock(String direction);
}

class EditorKeyEvent {
  final String key;
  final bool shiftKey;
  final bool altKey;
  final bool ctrlKey;
  final bool metaKey;
  final String? baseKey;

  const EditorKeyEvent(
    this.key, {
    this.shiftKey = false,
    this.altKey = false,
    this.ctrlKey = false,
    this.metaKey = false,
    this.baseKey,
  });
}
