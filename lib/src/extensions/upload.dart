import 'dart:async';

import '../core/cancellation.dart';
import '../core/decoration.dart';
import '../core/editor.dart';
import '../core/extension.dart';
import '../core/origin.dart';
import '../state/state.dart';
import 'ui.dart';

enum UploadErrorReason { notAccepted, tooLarge, aborted, failed }

class UploadLimits {
  final int? maxImageSize;
  final int? maxVideoSize;
  final int? maxFileSize;
  final List<String>? acceptImage;
  final List<String>? acceptVideo;
  final List<String>? acceptFile;

  const UploadLimits({this.maxImageSize, this.maxVideoSize, this.maxFileSize, this.acceptImage, this.acceptVideo, this.acceptFile});

  static const int defaultImageSize = 20 * 1024 * 1024;
  static const int defaultVideoSize = 500 * 1024 * 1024;
  static const int defaultFileSize = 100 * 1024 * 1024;

  int maximum(UploadKind kind) => switch (kind) {
        UploadKind.image => maxImageSize ?? defaultImageSize,
        UploadKind.video => maxVideoSize ?? defaultVideoSize,
        _ => maxFileSize ?? defaultFileSize,
      };

  List<String> accepted(UploadKind kind) => switch (kind) {
        UploadKind.image => acceptImage ?? const ['image/*'],
        UploadKind.video => acceptVideo ?? const ['video/*'],
        _ => acceptFile ?? const ['*/*'],
      };

  static bool matches(String mimeType, List<String> patterns) {
    return patterns.any((pattern) {
      if (pattern == '*/*' || pattern == '*') return true;
      if (pattern.endsWith('/*')) return mimeType.startsWith(pattern.substring(0, pattern.length - 1));
      return mimeType == pattern;
    });
  }
}

class UploadResult {
  final String src;
  final String? name;
  final int? size;
  final String? mimeType;
  final num? width;
  final num? height;

  const UploadResult({required this.src, this.name, this.size, this.mimeType, this.width, this.height});
}

class UploadContext {
  final UploadKind kind;
  final CancellationToken signal;
  final void Function(double fraction) onProgress;

  const UploadContext(this.kind, this.signal, this.onProgress);
}

typedef UploadHandler = Future<UploadResult> Function(UploadFile file, UploadContext context);

class UploadError {
  final UploadFile file;
  final UploadKind kind;
  final UploadErrorReason reason;
  final Object? error;

  const UploadError(this.file, this.kind, this.reason, [this.error]);
}

class UploadRejected implements Exception {
  final String message;

  const UploadRejected(this.message);

  @override
  String toString() => 'fotion: $message';
}

class UploadTask {
  final CancellationToken signal = CancellationToken();
  final List<void Function(double progress)> listeners = [];
  late final Future<UploadResult> future;
  double progress = 0;

  void report(double value) {
    progress = value.clamp(0.0, 1.0);
    for (final listener in List.of(listeners)) {
      listener(progress);
    }
  }

  void abort() => signal.cancel();
}

class UploadPlaceholder {
  final String id;
  final int position;
  final UploadFile file;
  final UploadKind kind;
  final UploadTask task;

  const UploadPlaceholder(this.id, this.position, this.file, this.kind, this.task);

  UploadPlaceholder moved(int position) => UploadPlaceholder(id, position, file, kind, task);
}

class Uploader {
  static final PluginKey<List<UploadPlaceholder>> key = PluginKey<List<UploadPlaceholder>>('fotionUpload');
  static const String name = 'upload';
  static int counter = 0;

  final EditorCore editor;
  UploadHandler? handler;
  UploadLimits limits;
  final void Function(UploadError error) onError;

  Uploader(this.editor, {this.handler, this.limits = const UploadLimits(), void Function(UploadError error)? onError}) : onError = onError ?? ((error) {});

  static Uploader of(EditorCore editor) {
    final uploader = editor.storageOf<Uploader>(name);
    if (uploader == null) throw StateError('fotion: upload extension is not registered');
    return uploader;
  }

  static List<UploadPlaceholder> placeholders(EditorState state) => key.getState(state) ?? const [];

  static UploadPlaceholder? findPlaceholder(EditorState state, String id) {
    for (final placeholder in placeholders(state)) {
      if (placeholder.id == id) return placeholder;
    }
    return null;
  }

  bool get enabled => handler != null;

  void configure({UploadHandler? handler, UploadLimits? limits}) {
    this.handler = handler;
    if (limits != null) this.limits = limits;
    UiStorage.of(editor).uploadEnabled = handler != null;
  }

  UploadKind resolveKind(UploadFile file) {
    final type = file.mimeType;
    if (type.startsWith('image/') && UploadLimits.matches(type, limits.accepted(UploadKind.image))) return UploadKind.image;
    if (type.startsWith('video/') && UploadLimits.matches(type, limits.accepted(UploadKind.video))) return UploadKind.video;
    return UploadKind.file;
  }

  UploadError? validate(UploadFile file, UploadKind kind) {
    final type = file.mimeType.isEmpty ? 'application/octet-stream' : file.mimeType;
    if (!UploadLimits.matches(type, limits.accepted(kind))) return UploadError(file, kind, UploadErrorReason.notAccepted);
    if (file.size > limits.maximum(kind)) return UploadError(file, kind, UploadErrorReason.tooLarge);
    return null;
  }

  UploadTask start(UploadFile file, UploadKind kind) {
    final task = UploadTask();
    final current = handler;
    final invalid = validate(file, kind);
    Future<UploadResult> run() async {
      if (current == null) throw const UploadRejected('no upload handler configured');
      if (invalid != null) {
        onError(invalid);
        throw UploadRejected('upload rejected (${invalid.reason.name})');
      }
      try {
        final result = await current(file, UploadContext(kind, task.signal, task.report));
        task.report(1);
        return result;
      } catch (error) {
        onError(UploadError(file, kind, task.signal.cancelled ? UploadErrorReason.aborted : UploadErrorReason.failed, error));
        rethrow;
      }
    }

    task.future = run();
    task.future.ignore();
    return task;
  }

  void insertFiles(List<UploadFile> files, int position) {
    for (final file in files) {
      insertFile(file, position);
    }
  }

  void insertFile(UploadFile file, int position) {
    final kind = resolveKind(file);
    final invalid = validate(file, kind);
    if (invalid != null) {
      onError(invalid);
      return;
    }
    counter += 1;
    final id = 'upload-$counter';
    final task = start(file, kind);
    dispatchPlaceholder({'add': UploadPlaceholder(id, position, file, kind, task)});
    task.future.then((result) => finish(id, kind, file, result), onError: (Object error) => dispatchPlaceholder({'remove': id}));
  }

  Map<String, Object?> createContent(UploadKind kind, UploadResult result, [UploadFile? file]) {
    final name = result.name ?? file?.name ?? result.src.split(RegExp('[?#]')).first.split('/').last;
    final mimeType = result.mimeType ?? (file != null ? (file.mimeType.isEmpty ? 'application/octet-stream' : file.mimeType) : null);
    switch (kind) {
      case UploadKind.image:
        return {'type': 'image', 'attrs': {'src': result.src, 'alt': name, 'width': result.width, 'height': result.height}};
      case UploadKind.video:
        return {'type': 'video', 'attrs': {'src': result.src, 'name': name, 'mimeType': mimeType}};
      default:
        return {'type': 'file', 'attrs': {'src': result.src, 'name': name, 'size': result.size ?? file?.size, 'mimeType': mimeType}};
    }
  }

  void dispatchPlaceholder(Map<String, Object?> action) {
    if (editor.destroyed) return;
    editor.dispatch(editor.state.transaction.setMeta(key, action).setMeta(EditorMeta.addToHistory, false));
  }

  void finish(String id, UploadKind kind, UploadFile file, UploadResult result) {
    if (editor.destroyed) return;
    final state = editor.state;
    final size = state.doc.content.size;
    final mapped = findPlaceholder(state, id)?.position ?? size;
    final position = mapped < size ? mapped : size;
    final content = createContent(kind, result, file);
    final resolved = state.doc.resolve(position);
    final parent = resolved.parent;
    Object range = position;
    if (resolved.depth > 0 && parent.isTextblock) {
      if (parent.content.size == 0) {
        range = (from: resolved.before(), to: resolved.after());
      } else if (resolved.parentOffset == parent.content.size) {
        range = resolved.after();
      } else if (resolved.parentOffset == 0) {
        range = resolved.before();
      }
    }
    editor.chain().command((transaction) {
      transaction.setMeta(key, {'remove': id});
      return true;
    }).insertContentAt(range, content, updateSelection: false).run();
  }

  static FotionExtension extension({UploadHandler? handler, UploadLimits limits = const UploadLimits(), void Function(UploadError error)? onError}) {
    return FotionExtension(
      name: name,
      storage: (editor) => Uploader(editor, handler: handler, limits: limits, onError: onError),
      onCreate: (editor) => UiStorage.of(editor).uploadEnabled = handler != null,
      handlePaste: (editor, event, slice) {
        final uploader = Uploader.of(editor);
        if (!uploader.enabled || event.files.isEmpty || event.hasText) return false;
        uploader.insertFiles(event.files, editor.state.selection.from);
        return true;
      },
      handleDrop: (editor, event) {
        final uploader = Uploader.of(editor);
        if (event.moved || !uploader.enabled || event.files.isEmpty) return false;
        uploader.insertFiles(event.files, event.position);
        return true;
      },
      plugins: (editor) => [
        Plugin<List<UploadPlaceholder>>(PluginSpec<List<UploadPlaceholder>>(
          key: key,
          state: StateField<List<UploadPlaceholder>>(
            init: (config, instance) => const [],
            apply: (transaction, placeholders, oldState, newState) {
              var next = [for (final placeholder in placeholders) placeholder.moved(transaction.mapping.map(placeholder.position))];
              final action = transaction.getMeta(key);
              if (action is Map && action['add'] is UploadPlaceholder) next = [...next, action['add'] as UploadPlaceholder];
              if (action is Map && action['remove'] is String) next = [for (final placeholder in next) if (placeholder.id != action['remove']) placeholder];
              return next;
            },
          ),
          props: PluginProps(
            decorations: (state) {
              final current = key.getState(state) ?? const [];
              if (current.isEmpty) return DecorationSet.empty;
              final size = state.doc.content.size;
              return DecorationSet.create(state.doc, [
                for (final placeholder in current)
                  Decoration.widget(placeholder.position < size ? placeholder.position : size, key: placeholder.id, side: -1, payload: placeholder),
              ]);
            },
          ),
        )),
      ],
    );
  }
}
