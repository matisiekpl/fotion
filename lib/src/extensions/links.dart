import '../core/editor.dart';
import '../core/origin.dart';
import '../model/model.dart';
import '../state/state.dart';

enum LinkClickAction { ignore, prevented, open, placeCaret }

class LinkSupport {
  static final RegExp urlPattern = RegExp(r'^(?:(?:https?:\/\/)|(?:www\.))?(?:[\w-]+\.)+[a-z]{2,}(?::\d+)?(?:[\/?#]\S*)?$', caseSensitive: false);
  static final RegExp protocolPattern = RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false);
  static final RegExp keptPrefixes = RegExp(r'^(https?:|mailto:|tel:|\/|#)', caseSensitive: false);

  static String? hrefFor(String text) {
    final value = text.trim();
    if (value.isEmpty || value.contains(RegExp(r'\s'))) return null;
    if (RegExp(r'^https?:\/\/\S+$', caseSensitive: false).hasMatch(value)) return value;
    if (!urlPattern.hasMatch(value)) return null;
    return protocolPattern.hasMatch(value) ? value : 'https://$value';
  }

  static String normalizeUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return trimmed;
    return keptPrefixes.hasMatch(trimmed) ? trimmed : 'https://$trimmed';
  }

  static LinkClickAction decide({
    required String? href,
    bool primaryButton = true,
    bool editable = true,
    bool modifier = false,
    void Function(String href, void Function() preventDefault)? onLinkClick,
  }) {
    if (!primaryButton || href == null || href.isEmpty) return LinkClickAction.ignore;
    var prevented = false;
    onLinkClick?.call(href, () => prevented = true);
    if (prevented) return LinkClickAction.prevented;
    if (!editable || modifier) return LinkClickAction.open;
    return LinkClickAction.placeCaret;
  }

  static String? hrefAt(EditorState state, int position) {
    final type = state.schema.marks['link'];
    if (type == null) return null;
    final resolved = state.doc.resolve(position.clamp(0, state.doc.content.size));
    final after = resolved.parent.childAfter(resolved.parentOffset).node;
    final mark = after == null ? null : type.isInSet(after.marks);
    return mark?.attrs['href'] as String?;
  }

  static bool handlePaste(EditorCore editor, PasteEvent event, Slice slice) {
    final selection = editor.state.selection;
    if (selection.empty) return false;
    final buffer = StringBuffer();
    slice.content.forEach((node, offset, index) => buffer.write(node.textContent));
    final text = buffer.toString();
    final href = hrefFor(text);
    if (text.isEmpty || href == null || text.trim() != text) return false;
    return editor.chain().setMark('link', {'href': href}).run();
  }

  static Plugin autolink() {
    return Plugin(PluginSpec(
      appendTransaction: (transactions, oldState, newState) {
        final relevant = transactions.where((transaction) =>
            transaction.docChanged &&
            !ChangeOrigin.isRemote(transaction) &&
            transaction.getMeta('preventAutolink') != true &&
            transaction.getMeta(EditorMeta.paste) != true);
        if (relevant.isEmpty) return null;
        final type = newState.schema.marks['link'];
        final selection = newState.selection;
        if (type == null || !selection.empty) return null;
        final resolved = selection.resolvedFrom;
        if (!resolved.parent.isTextblock || resolved.parent.type.spec.code) return null;
        final before = resolved.parent.textBetween(0, resolved.parentOffset, null, '￼');
        if (before.isEmpty || !RegExp(r'\s$').hasMatch(before)) return null;
        final trimmed = before.replaceFirst(RegExp(r'\s+$'), '');
        final start = trimmed.lastIndexOf(RegExp(r'\s')) + 1;
        final word = trimmed.substring(start);
        final href = hrefFor(word);
        if (href == null) return null;
        final from = resolved.start() + start;
        final to = resolved.start() + trimmed.length;
        if (newState.doc.rangeHasMark(from, to, type)) return null;
        var hasCode = false;
        newState.doc.nodesBetween(from, to, (node, position, parent, index) {
          if (node.marks.any((mark) => mark.type.spec.code)) hasCode = true;
          return null;
        });
        if (hasCode) return null;
        return newState.transaction.addMark(from, to, type.create({'href': href})).setMeta('preventAutolink', true);
      },
    ));
  }
}
