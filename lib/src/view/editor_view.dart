import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/chain.dart';
import '../core/editor.dart';
import '../core/origin.dart';
import '../extensions/block_move.dart';
import '../extensions/block_selection.dart';
import '../extensions/links.dart';
import '../extensions/ui.dart';
import '../extensions/upload.dart';
import '../i18n/labels.dart';
import '../model/model.dart';
import '../state/state.dart' as pm;
import '../theme/theme.dart';
import '../transform/transform.dart';
import 'blocks.dart';
import 'gestures.dart';
import 'input.dart';
import 'keyboard.dart';
import 'keys.dart';
import 'media.dart';
import 'overlay.dart';
import 'render.dart';
import 'scope.dart';
import 'services.dart';

class FotionLongPress {
  final Offset globalPosition;
  final int position;
  final int inside;
  final bool selectsText;

  const FotionLongPress(this.globalPosition, this.position, this.inside, {this.selectsText = true});
}

class FotionNodePopover {
  final FotionBlockController block;
  final VoidCallback close;

  const FotionNodePopover(this.block, this.close);

  Node get node => block.node;

  String get type => block.type;

  Attrs get attrs => block.attrs;

  EditorCore get editor => block.editor;

  bool update(Attrs attributes, {bool history = true}) => block.update(attributes, history: history);

  bool remove() {
    close();
    return block.remove();
  }
}

class FotionViewHooks {
  final void Function(FotionBlockController block, Rect anchor)? onCalloutIcon;
  final void Function(FotionBlockController block, Rect anchor)? onDateChip;
  final void Function(MediaUploadViewState box, Rect anchor)? onMediaUpload;
  final void Function(FotionLongPress details)? onLongPress;
  final void Function(String href, void Function() preventDefault)? onLinkClick;
  final VoidCallback? onBlockDragStart;

  const FotionViewHooks({this.onCalloutIcon, this.onDateChip, this.onMediaUpload, this.onLongPress, this.onLinkClick, this.onBlockDragStart});
}

class BlockDragSession {
  final int from;
  final int to;
  final Slice slice;

  const BlockDragSession(this.from, this.to, this.slice);
}

class HoveredBlock {
  final int position;
  final Node node;
  final Rect rect;

  const HoveredBlock(this.position, this.node, this.rect);
}

class EditorViewScope extends InheritedWidget {
  final EditorViewState view;

  const EditorViewScope({super.key, required this.view, required super.child});

  static EditorViewState? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<EditorViewScope>()?.view;

  static EditorViewState of(BuildContext context) => maybeOf(context)!;

  @override
  bool updateShouldNotify(EditorViewScope oldWidget) => !identical(oldWidget.view, view);
}

class EditorView extends StatefulWidget {
  static bool caretBlinking = true;
  static const Duration blinkInterval = Duration(milliseconds: 500);

  final EditorCore editor;
  final FotionServices services;
  final FotionViewHooks hooks;
  final FotionLabels labels;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool withTitle;
  final WidgetBuilder? headerBuilder;
  final EdgeInsets? padding;
  final bool keyboardAccessory;
  final bool softKeyboard;

  const EditorView({
    super.key,
    required this.editor,
    this.services = const FotionServices(),
    this.hooks = const FotionViewHooks(),
    this.labels = const FotionLabels.of(FotionLocale.en),
    this.focusNode,
    this.autofocus = false,
    this.withTitle = false,
    this.headerBuilder,
    this.padding,
    this.keyboardAccessory = true,
    this.softKeyboard = true,
  });

  @override
  EditorViewState createState() => EditorViewState();
}

class EditorViewState extends State<EditorView> with TickerProviderStateMixin, WidgetsBindingObserver implements pm.EditorViewInterface {
  final ViewRegistry registry = ViewRegistry();
  final GlobalKey stackKey = GlobalKey();
  final ValueNotifier<bool> caretVisible = ValueNotifier(true);
  final ValueNotifier<OverlayGeometry> overlay = ValueNotifier(OverlayGeometry.empty);
  final ValueNotifier<Offset?> hover = ValueNotifier(null);
  final Set<String> openToggles = {};
  final Map<String, MediaUploadViewState> uploadBoxes = {};
  final Set<int> stoppedPointers = {};
  final Set<int> clickStoppedPointers = {};
  final List<bool Function(pm.EditorKeyEvent event)> keyHandlers = [];
  late final FlipAnimation flip = FlipAnimation(AnimationController(vsync: this, duration: FlipAnimation.duration));
  late final EditorKeyboard keyboard = EditorKeyboard(this);
  late final EditorTextInput input = EditorTextInput(this);
  late final EditorGestures gestures = EditorGestures(this);
  final List<StreamSubscription<Object?>> subscriptions = [];
  FocusNode? ownedFocusNode;
  Timer? blinkTimer;
  bool overlayScheduled = false;
  int lastScroll = 0;
  double? goalColumn;
  bool keepGoal = false;
  bool touchSelection = false;
  BlockDragSession? blockDrag;
  Rect? dropIndicator;
  MediaUploadViewState? dragOverBox;

  EditorCore get editor => widget.editor;

  FocusNode get focusNode => widget.focusNode ?? (ownedFocusNode ??= FocusNode(debugLabel: 'fotion'));

  @override
  pm.EditorState get state => editor.state;

  @override
  void dispatch(pm.Transaction transaction) => editor.dispatch(transaction);

  @override
  bool get editable => editor.editable;

  @override
  bool get composing => editor.isComposing;

  bool get readOnly => !editor.editable;

  List<String> get rootClasses => [
        'votion-content',
        ...?editor.attributes['class']?.split(' ').where((name) => name.isNotEmpty),
        if (readOnly) 'votion--readonly',
        if (widget.withTitle) 'votion--with-title',
      ];

  @override
  void initState() {
    super.initState();
    focusNode.addListener(focusChanged);
    accessoryExtent.addListener(insetsChanged);
    keyboardInset.addListener(insetsChanged);
    WidgetsBinding.instance.addObserver(this);
    attach(editor);
    if (focusNode.hasPrimaryFocus) SchedulerBinding.instance.addPostFrameCallback((duration) => mounted ? focusChanged() : null);
    if (widget.autofocus) SchedulerBinding.instance.addPostFrameCallback((duration) => mounted ? focusNode.requestFocus() : null);
  }

  void attach(EditorCore target) {
    target.view = this;
    target.toggleVisibility = isToggleOpenAt;
    target.toggleDetails = toggleDetails;
    UiStorage.of(target).pickFiles = pickFiles;
    subscriptions.add(target.onTransaction.listen(onTransaction));
    lastScroll = target.state.scrollToSelection;
  }

  void detach(EditorCore target) {
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
    subscriptions.clear();
    if (identical(target.view, this)) target.view = null;
    target.toggleVisibility = null;
    target.toggleDetails = null;
  }

  @override
  void didUpdateWidget(EditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.editor, widget.editor)) {
      detach(oldWidget.editor);
      attach(widget.editor);
      if (focusNode.hasPrimaryFocus) widget.editor.focus();
      input.sync(force: true);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? ownedFocusNode)?.removeListener(focusChanged);
      focusNode.addListener(focusChanged);
    }
    if (!widget.editor.editable) {
      input.close();
    } else if (focusNode.hasPrimaryFocus && (!input.attached || oldWidget.softKeyboard != widget.softKeyboard)) {
      input.open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    detach(editor);
    blinkTimer?.cancel();
    input.close();
    focusNode.removeListener(focusChanged);
    ownedFocusNode?.dispose();
    flip.controller.dispose();
    caretVisible.dispose();
    keyboardSuppressed.dispose();
    accessoryExtent.dispose();
    keyboardInset.dispose();
    pendingTimer?.cancel();
    keyboardTicker.dispose();
    keyboardPending.dispose();
    scrollActivity?.removeListener(scrollingChanged);
    pagePosition?.removeListener(pagePulled);
    scrolling.dispose();
    contextMenu.dispose();
    overlay.dispose();
    hover.dispose();
    super.dispose();
  }

  void focusChanged() {
    if (focusNode.hasPrimaryFocus) {
      editor.focus();
      if (editor.editable) input.open();
      if (touchPlatform && editor.editable && widget.softKeyboard && keyboardInset.value == 0 && !keyboardSuppressed.value) {
        keyboardPending.value = true;
        pendingTimer?.cancel();
        pendingTimer = Timer(keyboardWait, () => keyboardPending.value = false);
      }
      startBlink();
    } else {
      blinkTimer?.cancel();
      pendingTimer?.cancel();
      keyboardPending.value = false;
      keyboardSuppressed.value = false;
      input.close();
      editor.blur();
    }
    if (mounted) setState(() {});
  }

  void requestFocus() {
    if (!focusNode.hasPrimaryFocus) focusNode.requestFocus();
  }

  final ValueNotifier<bool> keyboardSuppressed = ValueNotifier(false);
  final ValueNotifier<double> accessoryExtent = ValueNotifier(toolbarHeight);
  final ValueNotifier<double> keyboardInset = ValueNotifier(0);
  final ValueNotifier<bool> keyboardPending = ValueNotifier(false);
  late final Ticker keyboardTicker = createTicker((elapsed) {
    if (++keyboardStillFrames > 12) keyboardTicker.stop();
  });
  int keyboardStillFrames = 0;
  Timer? pendingTimer;
  static const Duration keyboardWait = Duration(milliseconds: 300);
  static const double pullDistance = 24;
  final ValueNotifier<bool> scrolling = ValueNotifier(false);
  final ValueNotifier<bool?> contextMenu = ValueNotifier(null);
  ValueListenable<bool>? scrollActivity;
  ScrollPosition? pagePosition;

  void pagePulled() {
    final position = pagePosition;
    if (position == null || !touchPlatform || !focusNode.hasPrimaryFocus) return;
    if (position.userScrollDirection == ScrollDirection.forward && position.pixels < position.minScrollExtent - pullDistance) focusNode.unfocus();
  }

  void scrollingChanged() {
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      scrolling.value = scrollActivity?.value ?? false;
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((duration) {
      if (mounted) scrolling.value = scrollActivity?.value ?? false;
    });
  }

  void measureKeyboard() {
    if (!mounted) return;
    final flutterView = View.of(context);
    final inset = math.max(MediaQuery.maybeViewInsetsOf(context)?.bottom ?? 0, flutterView.viewInsets.bottom / flutterView.devicePixelRatio);
    if (touchPlatform && inset == 0 && keyboardInset.value > 0 && focusNode.hasPrimaryFocus && !keyboardSuppressed.value) focusNode.unfocus();
    if (inset > 0) keyboardPending.value = false;
    if (touchPlatform && inset != keyboardInset.value) {
      keyboardStillFrames = 0;
      if (!keyboardTicker.isActive) keyboardTicker.start();
    }
    keyboardInset.value = inset;
  }

  @override
  void didChangeMetrics() => measureKeyboard();

  void insetsChanged() {
    if (!mounted) return;
    final idle = SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle;
    final padded = widget.padding == null && editor.editable;
    if (padded && idle) {
      setState(() {});
    } else if (padded) {
      SchedulerBinding.instance.addPostFrameCallback((duration) {
        if (mounted) setState(() {});
      });
    }
    if (!focusNode.hasPrimaryFocus) return;
    if (idle && !padded) {
      scrollToSelection();
    } else {
      SchedulerBinding.instance.addPostFrameCallback((duration) => scrollToSelection());
    }
  }

  void hideKeyboard() {
    keyboardSuppressed.value = true;
    input.hide();
  }

  void showKeyboard() {
    keyboardSuppressed.value = false;
    if (editor.editable && focusNode.hasPrimaryFocus) input.open();
  }

  void startBlink() {
    blinkTimer?.cancel();
    caretVisible.value = true;
    if (EditorView.caretBlinking && focusNode.hasPrimaryFocus) {
      blinkTimer = Timer.periodic(EditorView.blinkInterval, (timer) => caretVisible.value = !caretVisible.value);
    }
  }

  static List<String> blockIds(Node document) {
    final ids = <String>[];
    document.descendants((node, position, parent, index) {
      final id = node.attrs['id'];
      if (id is String && node.isBlock) ids.add(id);
      return !node.isTextblock;
    });
    return ids;
  }

  bool isBlockMove(pm.Transaction transaction) {
    final before = blockIds(transaction.before);
    final after = blockIds(editor.state.doc);
    if (before.length != after.length || before.length < 2) return false;
    var ordered = true;
    for (var index = 0; index < before.length; index++) {
      if (before[index] != after[index]) ordered = false;
    }
    return !ordered && before.toSet().containsAll(after);
  }

  void onTransaction(TransactionEvent event) {
    if (!mounted) return;
    final transaction = event.transaction;
    if (transaction.docChanged && isBlockMove(transaction)) {
      flip.start({
        for (final frame in registry.frames)
          if (frame.attached && frame.hasSize && frame.id != null) frame.id!: frame.localToGlobal(Offset.zero),
      });
    }
    if (!keepGoal) goalColumn = null;
    if (transaction.docChanged || transaction.selectionSet) contextMenu.value = null;
    if (transaction.getMeta(EditorMeta.openToggle) == true) {
      final details = ParentNode.closest(editor.state.selection.resolvedFrom, (node) => node.type.name == 'details');
      if (details != null && !isToggleOpenAt(details.position)) toggleDetails(details.position);
    }
    final ui = UiStorage.of(editor);
    final popover = ui.popoverPosition;
    if (popover != null && (popover >= editor.state.doc.content.size || editor.state.doc.nodeAt(popover) == null)) {
      scheduleMicrotask(() => ui.togglePopover(editor, null));
    }
    setState(() {});
    if (blinkTimer != null) startBlink();
    input.sync();
    final scroll = editor.state.scrollToSelection;
    if (scroll != lastScroll) {
      lastScroll = scroll;
      SchedulerBinding.instance.addPostFrameCallback((duration) => scrollToSelection());
    }
  }

  bool isToggleOpenAt(int position) {
    final node = position < editor.state.doc.content.size ? editor.state.doc.nodeAt(position) : null;
    final id = node?.attrs['id'];
    return openToggles.contains(id is String ? id : 'position-$position');
  }

  void toggleDetails(int position) {
    final node = editor.state.doc.nodeAt(position);
    if (node == null) return;
    final id = node.attrs['id'];
    final key = id is String ? id : 'position-$position';
    setState(() => openToggles.contains(key) ? openToggles.remove(key) : openToggles.add(key));
  }

  void toggleTask(int position) {
    final node = editor.state.doc.nodeAt(position);
    if (node == null || !editor.editable) return;
    editor.dispatch(editor.state.transaction.setNodeMarkup(position, null, {...node.attrs, 'checked': node.attrs['checked'] != true}));
  }

  Future<void> pickFiles(UploadKind kind, ({int from, int to})? range) async {
    final files = await widget.services.filePicker(kind);
    if (!mounted || files.isEmpty) return;
    var position = editor.state.selection.from;
    if (range != null) {
      editor.chain().focus().deleteRange(range.from, range.to).run();
      position = range.from;
    }
    Uploader.of(editor).insertFiles(files, position);
  }

  void stopPointer(int pointer) => stoppedPointers.add(pointer);

  void stopClick(int pointer) => clickStoppedPointers.add(pointer);

  @override
  bool endOfTextblock(String direction) {
    final head = editor.state.selection.resolvedHead;
    if (!head.parent.inlineContent) return true;
    final block = registry.textBlockAt(head.pos);
    final offset = head.parentOffset;
    switch (direction) {
      case 'left' || 'backward':
        return offset == 0;
      case 'right' || 'forward':
        return offset == head.parent.content.size;
      case 'up':
        return block == null || !block.hasSize || block.isFirstLine(offset);
      default:
        return block == null || !block.hasSize || block.isLastLine(offset);
    }
  }

  ({int position, int inside})? posAtCoords(Offset global) => registry.posAtCoords(global);

  Rect? coordsAtPos(int position, {TextAffinity affinity = TextAffinity.downstream}) => registry.coordsAtPos(position, affinity: affinity);

  Rect? nodeRect(int position) => registry.nodeRect(position) ?? inlineRect(position);

  Rect? inlineRect(int position) {
    final block = registry.textBlockAt(position);
    if (block == null || !block.hasSize || position >= block.contentEnd) return null;
    final rects = block.selectionRects(position - block.contentStart, position - block.contentStart + 1);
    return rects.isEmpty ? null : rects.first.shift(block.localToGlobal(Offset.zero));
  }

  Rect? get selectionRect {
    final selection = editor.state.selection;
    if (selection is pm.NodeSelection) return nodeRect(selection.from);
    final start = coordsAtPos(selection.from);
    final end = coordsAtPos(selection.to);
    if (start == null || end == null) return start ?? end;
    return start.expandToInclude(end);
  }

  List<HoveredBlock> get blockRects => [
        for (final frame in registry.frames)
          if (frame.attached && frame.hasSize) HoveredBlock(frame.position, frame.node, frame.globalRect),
      ]..sort((first, second) => first.position.compareTo(second.position));

  static const Set<String> handleSkipped = {'detailsSummary', 'detailsContent', 'bulletList', 'orderedList', 'taskList'};

  bool handleTarget(RenderBlockFrame frame) {
    if (handleSkipped.contains(frame.node.type.name)) return false;
    final document = editor.state.doc;
    if (frame.position > document.content.size || document.nodeAt(frame.position)?.type != frame.node.type) return false;
    final resolved = document.resolve(frame.position);
    for (var depth = resolved.depth; depth > 0; depth--) {
      final ancestor = resolved.node(depth).type.name;
      if (ancestor == 'callout' || ancestor == 'detailsSummary') return false;
    }
    final parent = resolved.parent.type.name;
    if ((parent == 'listItem' || parent == 'taskItem') && resolved.index() == 0) return false;
    return true;
  }

  HoveredBlock? blockAt(Offset global) {
    RenderBlockFrame? found;
    for (final frame in registry.frames) {
      if (!frame.attached || !frame.hasSize || !handleTarget(frame)) continue;
      final rect = frame.globalRect;
      if (global.dy < rect.top || global.dy > rect.bottom) continue;
      if (found == null || frame.nodeDepth > found.nodeDepth) found = frame;
    }
    return found == null ? null : HoveredBlock(found.position, found.node, found.globalRect);
  }

  HoveredBlock? grabAt(Offset global) {
    final hit = posAtCoords(global);
    if (hit == null) return null;
    final document = editor.state.doc;
    if (hit.inside >= 0) {
      final node = document.nodeAt(hit.inside);
      final rect = registry.nodeRect(hit.inside);
      if (node != null && node.isBlock && node.isAtom && rect != null) return HoveredBlock(hit.inside, node, rect);
    }
    final block = blockAt(global);
    final text = registry.textBlockAt(hit.position);
    if (block == null || text == null || !text.hasSize) return null;
    return global.dx < text.globalRect.left ? block : null;
  }

  static bool get touchPlatform => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  static const double toolbarHeight = 66;

  double get obscuredBottom {
    final inset = keyboardInset.value;
    if (!(widget.keyboardAccessory && touchPlatform && editor.editable && focusNode.hasPrimaryFocus)) return inset;
    return math.max(inset + toolbarHeight, accessoryExtent.value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    SchedulerBinding.instance.addPostFrameCallback((duration) => measureKeyboard());
    final position = Scrollable.maybeOf(context)?.position;
    if (position != pagePosition) {
      pagePosition?.removeListener(pagePulled);
      pagePosition = position?..addListener(pagePulled);
    }
    final activity = position?.isScrollingNotifier;
    if (activity != scrollActivity) {
      scrollActivity?.removeListener(scrollingChanged);
      scrollActivity = activity?..addListener(scrollingChanged);
    }
  }

  void revealAbove(double limit, double Function() bottom) {
    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      final overflow = bottom() - limit;
      if (overflow <= 0) return;
      final position = scrollable.position;
      final step = math.min(overflow, position.maxScrollExtent - position.pixels);
      if (step > 0) position.jumpTo(position.pixels + step);
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
  }

  void scrollToSelection() {
    if (!mounted) return;
    final selection = editor.state.selection;
    final block = registry.textBlockAt(selection.head);
    if (block != null && block.hasSize && selection is! pm.NodeSelection) {
      final caret = block.caretRect(selection.head - block.contentStart);
      final reveal = Rect.fromLTRB(caret.left, caret.top, caret.right, math.min(block.size.height, caret.bottom + caret.height * 2)).inflate(4);
      block.showOnScreen(rect: reveal, duration: Duration.zero);
      final screen = MediaQuery.maybeSizeOf(context)?.height;
      if (screen != null) revealAbove(screen - obscuredBottom, () => block.localToGlobal(reveal.bottomLeft).dy);
      return;
    }
    final frame = registry.frameAt(selection.from);
    if (frame != null && frame.hasSize) frame.showOnScreen(duration: Duration.zero);
  }

  int dropPosition(Offset global, Slice? slice) {
    final hit = posAtCoords(global);
    if (hit == null) return editor.state.doc.content.size;
    final document = editor.state.doc;
    var lowerHalf = false;
    if (hit.inside >= 0) {
      final rect = registry.nodeRect(hit.inside);
      lowerHalf = rect != null && global.dy > rect.center.dy;
    }
    final position = AtomPosition.adjust(document, position: hit.position, inside: hit.inside, dragging: true, lowerHalf: lowerHalf);
    if (slice == null) return position;
    return BlockMove.dropBeside(document, Structure.dropPoint(document, position, slice) ?? position, slice, (item) {
      final line = registry.nodeRect(item + 1);
      return line != null && global.dy > line.center.dy;
    });
  }

  Rect? indicatorFor(int position) {
    final document = editor.state.doc;
    final resolved = document.resolve(position.clamp(0, document.content.size));
    if (resolved.parent.inlineContent) return coordsAtPos(position);
    final after = resolved.nodeAfter == null ? null : registry.nodeRect(position);
    if (after != null) return Rect.fromLTWH(after.left, after.top - 2, after.width, 3);
    final before = resolved.nodeBefore;
    if (before != null) {
      final rect = registry.nodeRect(position - before.nodeSize);
      if (rect != null) return Rect.fromLTWH(rect.left, rect.bottom - 1, rect.width, 3);
    }
    return null;
  }

  bool startBlockDrag(int position) {
    final document = editor.state.doc;
    final node = position < document.content.size ? document.nodeAt(position) : null;
    if (node == null || !node.isBlock || BlockMove.isFixed(editor, node) || !editor.editable) return false;
    blockDrag = BlockDragSession(position, position + node.nodeSize, Slice(Fragment.from(node), 0, 0));
    BlockSelection.selectBlock(editor, position);
    return true;
  }

  void updateBlockDrag(Offset global) {
    final session = blockDrag;
    if (session == null) return;
    final target = dropPosition(global, session.slice);
    dropIndicator = target >= session.from && target <= session.to ? null : indicatorFor(target);
    scheduleOverlay(force: true);
  }

  bool endBlockDrag(Offset global) {
    final session = blockDrag;
    blockDrag = null;
    dropIndicator = null;
    scheduleOverlay(force: true);
    if (session == null) return false;
    final target = dropPosition(global, session.slice);
    if (target >= session.from && target <= session.to) return false;
    return editor.handleDrop(DropEvent(position: target, slice: session.slice, moved: true, sourceFrom: session.from, sourceTo: session.to));
  }

  void cancelBlockDrag() {
    blockDrag = null;
    dropIndicator = null;
    scheduleOverlay(force: true);
  }

  MediaUploadViewState? uploadBoxAt(Offset global) {
    final hit = posAtCoords(global);
    if (hit == null || hit.inside < 0) return null;
    final node = editor.state.doc.nodeAt(hit.inside);
    if (node == null || node.type.name != 'mediaUpload') return null;
    return uploadBoxes[node.attrs['id']];
  }

  void updateExternalDrag(Offset global) {
    final box = uploadBoxAt(global);
    if (!identical(box, dragOverBox)) dragOverBox?.dragOver = false;
    dragOverBox = box;
    box?.dragOver = true;
    dropIndicator = box != null ? null : indicatorFor(dropPosition(global, null));
    scheduleOverlay(force: true);
  }

  void exitExternalDrag() {
    dragOverBox?.dragOver = false;
    dragOverBox = null;
    dropIndicator = null;
    scheduleOverlay(force: true);
  }

  bool dropFiles(Offset global, List<UploadFile> files) {
    final box = uploadBoxAt(global);
    exitExternalDrag();
    if (files.isEmpty) return false;
    if (box != null) return box.startUpload(files.first);
    return editor.handleDrop(DropEvent(position: dropPosition(global, null), files: files));
  }

  void openLinkAt(Offset global) {
    final hit = posAtCoords(global);
    if (hit == null) return;
    final state = editor.state;
    final href = LinkSupport.hrefAt(state, hit.position) ?? (hit.position > 0 ? LinkSupport.hrefAt(state, hit.position - 1) : null);
    final keyboard = HardwareKeyboard.instance;
    final action = LinkSupport.decide(
      href: href,
      editable: editor.editable,
      modifier: keyboard.isMetaPressed || keyboard.isControlPressed,
      onLinkClick: widget.hooks.onLinkClick,
    );
    if (action == LinkClickAction.open) widget.services.launcher(href!);
  }

  void scheduleOverlay({bool force = false}) {
    if (overlayScheduled) return;
    overlayScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((duration) {
      overlayScheduled = false;
      if (mounted) updateOverlay();
    });
    if (force) SchedulerBinding.instance.ensureVisualUpdate();
  }

  void updateOverlay() {
    final box = stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final next = OverlayGeometry.compute(this, box);
    if (next != overlay.value) overlay.value = next;
    input.updateGeometry(box);
  }

  double gutter(double width) => width <= FotionThemeData.narrowWidth ? FotionThemeData.narrowGutter : FotionThemeData.gutter;

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    final builder = BlockBuilder(this, theme, editor.decorations.decorations);
    final bottom = editor.editable ? (MediaQuery.maybeSizeOf(context)?.height ?? 0) * 0.3 + obscuredBottom : 8.0;
    scheduleOverlay();
    Widget content = LayoutBuilder(builder: (context, constraints) {
      final horizontal = gutter(constraints.maxWidth);
      return Padding(
        key: FotionKeys.content,
        padding: widget.padding ?? EdgeInsets.fromLTRB(horizontal, 4, horizontal, bottom),
        child: builder.column(builder.children(editor.state.doc, 0, builder.root, topLevel: true)),
      );
    });
    content = DefaultTextStyle(style: builder.baseStyle, child: content);
    content = Stack(key: stackKey, clipBehavior: Clip.none, children: [
      content,
      Positioned.fill(child: EditorOverlay(view: this)),
    ]);
    content = MouseRegion(
      cursor: SystemMouseCursors.text,
      onHover: (event) => hover.value = event.position,
      onExit: (event) => hover.value = null,
      child: content,
    );
    content = RawGestureDetector(behavior: HitTestBehavior.opaque, gestures: gestures.recognizers, child: content);
    content = Listener(behavior: HitTestBehavior.translucent, onPointerDown: gestures.pointerDown, child: content);
    final drop = widget.services.dropTarget;
    if (drop != null) {
      content = drop(content, FotionDropCallbacks(onUpdate: updateExternalDrag, onExit: exitExternalDrag, onDrop: dropFiles));
    }
    return EditorViewScope(
      view: this,
      child: Focus(focusNode: focusNode, onKeyEvent: keyboard.handle, child: content),
    );
  }
}
