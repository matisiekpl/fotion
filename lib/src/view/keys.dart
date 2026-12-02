import 'package:flutter/widgets.dart';

class FotionKeys {
  static const ValueKey<String> content = ValueKey('fotion-content');
  static const ValueKey<String> header = ValueKey('fotion-header');
  static const ValueKey<String> gapCursor = ValueKey('fotion-gap-cursor');
  static const ValueKey<String> dropCursor = ValueKey('fotion-drop-cursor');
  static const ValueKey<String> uploadPlaceholder = ValueKey('fotion-upload');
  static const ValueKey<String> uploadCancel = ValueKey('fotion-upload-cancel');
  static const ValueKey<String> uploadProgress = ValueKey('fotion-upload-progress');
  static const ValueKey<String> selectionHandleStart = ValueKey('fotion-selection-handle-start');
  static const ValueKey<String> selectionHandleEnd = ValueKey('fotion-selection-handle-end');
  static const ValueKey<String> nodePopover = ValueKey('fotion-node-popover');
  static const ValueKey<String> queryHint = ValueKey('fotion-query-hint');
  static const ValueKey<String> empty = ValueKey('fotion-empty');
  static const ValueKey<String> toolbar = ValueKey('fotion-toolbar');

  static ValueKey<String> block(String id) => ValueKey('fotion-block-$id');

  static ValueKey<String> checkbox(String id) => ValueKey('fotion-checkbox-$id');

  static ValueKey<String> toggle(String id) => ValueKey('fotion-toggle-$id');

  static ValueKey<String> calloutIcon(String id) => ValueKey('fotion-callout-icon-$id');

  static ValueKey<String> fileDownload(String id) => ValueKey('fotion-file-download-$id');

  static ValueKey<String> youtubePlay(String id) => ValueKey('fotion-youtube-play-$id');

  static ValueKey<String> mediaUploadCancel(String id) => ValueKey('fotion-media-upload-cancel-$id');

  static ValueKey<String> resizeHandle(String side) => ValueKey('fotion-resize-$side');

  static ValueKey<String> selectionOverlay(String id) => ValueKey('fotion-selection-overlay-$id');

  static ValueKey<String> remoteCaret(int clientId) => ValueKey('fotion-remote-caret-$clientId');

  static ValueKey<String> dateChip(int position) => ValueKey('fotion-date-$position');

  static const ValueKey<String> bubbleMenu = ValueKey('fotion-bubble-menu');
  static const ValueKey<String> turnIntoPanel = ValueKey('fotion-turn-into');
  static const ValueKey<String> linkPopover = ValueKey('fotion-link-popover');
  static const ValueKey<String> linkInput = ValueKey('fotion-link-input');
  static const ValueKey<String> linkApply = ValueKey('fotion-link-apply');
  static const ValueKey<String> linkOpen = ValueKey('fotion-link-open');
  static const ValueKey<String> linkRemove = ValueKey('fotion-link-remove');
  static const ValueKey<String> colorPicker = ValueKey('fotion-color-picker');
  static const ValueKey<String> slashMenu = ValueKey('fotion-slash-menu');
  static const ValueKey<String> slashFooter = ValueKey('fotion-slash-footer');
  static const ValueKey<String> menuEmpty = ValueKey('fotion-menu-empty');
  static const ValueKey<String> mentionList = ValueKey('fotion-mention-list');
  static const ValueKey<String> blockHandle = ValueKey('fotion-block-handle');
  static const ValueKey<String> handleAdd = ValueKey('fotion-handle-add');
  static const ValueKey<String> handleGrip = ValueKey('fotion-handle-grip');
  static const ValueKey<String> blockMenu = ValueKey('fotion-block-menu');
  static const ValueKey<String> blockMenuSearch = ValueKey('fotion-block-menu-search');
  static const ValueKey<String> blockSubmenu = ValueKey('fotion-block-submenu');
  static const ValueKey<String> emojiPicker = ValueKey('fotion-emoji-picker');
  static const ValueKey<String> emojiSearch = ValueKey('fotion-emoji-search');
  static const ValueKey<String> emojiEmpty = ValueKey('fotion-emoji-empty');
  static const ValueKey<String> datePicker = ValueKey('fotion-date-picker');
  static const ValueKey<String> dateInput = ValueKey('fotion-date-input');
  static const ValueKey<String> dateToday = ValueKey('fotion-date-today');
  static const ValueKey<String> datePrevious = ValueKey('fotion-date-previous');
  static const ValueKey<String> dateNext = ValueKey('fotion-date-next');
  static const ValueKey<String> dateTimeSwitch = ValueKey('fotion-date-time-switch');
  static const ValueKey<String> dateTimeInput = ValueKey('fotion-date-time-input');
  static const ValueKey<String> dateClear = ValueKey('fotion-date-clear');
  static const ValueKey<String> mediaPopover = ValueKey('fotion-media-popover');
  static const ValueKey<String> mediaChoose = ValueKey('fotion-media-choose');
  static const ValueKey<String> mediaLink = ValueKey('fotion-media-link');
  static const ValueKey<String> mediaEmbed = ValueKey('fotion-media-embed');
  static const ValueKey<String> mediaError = ValueKey('fotion-media-error');
  static const ValueKey<String> mobileToolbar = ValueKey('fotion-mobile-toolbar');
  static const ValueKey<String> contextMenu = ValueKey('fotion-context-menu');
  static const ValueKey<String> tooltip = ValueKey('fotion-tooltip');

  static ValueKey<String> bubbleButton(String name) => ValueKey('fotion-bubble-$name');

  static ValueKey<String> command(String id) => ValueKey('fotion-command-$id');

  static ValueKey<String> colorOption(String kind, String token) => ValueKey('fotion-color-$kind-$token');

  static ValueKey<String> mentionItem(String id) => ValueKey('fotion-mention-$id');

  static ValueKey<String> blockAction(String id) => ValueKey('fotion-action-$id');

  static ValueKey<String> emoji(String name) => ValueKey('fotion-emoji-$name');

  static ValueKey<String> emojiTab(String category) => ValueKey('fotion-emoji-tab-$category');

  static ValueKey<String> emojiSection(String category) => ValueKey('fotion-emoji-section-$category');

  static ValueKey<String> dateCell(String value) => ValueKey('fotion-date-cell-$value');

  static ValueKey<String> toolbarButton(String name) => ValueKey('fotion-toolbar-$name');

  static const ValueKey<String> toolbarPanel = ValueKey('fotion-toolbar-panel');

  static ValueKey<String> insertItem(String id) => ValueKey('fotion-insert-$id');

  static ValueKey<String> contextAction(String name) => ValueKey('fotion-context-$name');
}
