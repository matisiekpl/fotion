import '../core/decoration.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../state/state.dart';

enum UploadKind { image, video, file, youtube }

class UiStorage {
  static const String name = 'ui';

  bool uploadEnabled = false;
  void Function(UploadKind kind, ({int from, int to})? range)? pickFiles;
  void Function()? openLink;
  void Function()? openBlockMenu;
  int? Function()? popoverTarget;
  String? pendingUpload;

  static UiStorage of(EditorCore editor) => editor.storageOf<UiStorage>(name) ?? UiStorage();

  int? get popoverPosition => popoverTarget?.call();

  void togglePopover(EditorCore editor, int? Function()? target) {
    if (target == null && popoverTarget == null) return;
    popoverTarget = target;
    editor.dispatch(editor.state.transaction.setMeta(EditorMeta.popover, true).setMeta(EditorMeta.addToHistory, false));
  }

  static final FotionExtension extension = FotionExtension(
    name: name,
    storage: (editor) => UiStorage(),
    keyboardShortcuts: (editor) => {
      'Mod-k': (state, dispatch, view) {
        final storage = UiStorage.of(editor);
        if (storage.openLink == null || state.selection.empty) return false;
        storage.openLink!();
        return true;
      },
      'Mod-/': (state, dispatch, view) {
        final storage = UiStorage.of(editor);
        if (storage.openBlockMenu == null) return false;
        storage.openBlockMenu!();
        return true;
      },
    },
  );
}

class HeaderSlot {
  static const String key = 'header';

  static FotionExtension extension({required bool enabled, required bool afterTitle}) {
    int titleSize(EditorState state) => state.doc.firstChild?.nodeSize ?? 0;
    return FotionExtension(
      name: 'headerSlot',
      keyboardShortcuts: (editor) => {
        'ArrowDown': (state, dispatch, view) {
          final selection = state.selection;
          final head = selection.resolvedHead;
          if (!enabled || !afterTitle || !selection.empty || head.index(0) != 0 || !editor.endOfTextblock('down') || titleSize(state) >= state.doc.content.size) {
            return false;
          }
          return editor.chain().setTextSelection(titleSize(state) + 1).run();
        },
        'ArrowUp': (state, dispatch, view) {
          final selection = state.selection;
          final head = selection.resolvedHead;
          if (!enabled || !afterTitle || !selection.empty || head.index(0) != 1 || head.depth != 1 || !editor.endOfTextblock('up')) return false;
          return editor.chain().setTextSelection(titleSize(state) - 1).run();
        },
      },
      plugins: (editor) => enabled
          ? [
              Plugin(PluginSpec(
                props: PluginProps(
                  decorations: (state) => DecorationSet.create(state.doc, [
                    Decoration.widget(afterTitle ? titleSize(state) : 0, key: key, side: afterTitle ? -1 : 1),
                  ]),
                ),
              )),
            ]
          : const [],
    );
  }
}
