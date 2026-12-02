import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/editor.dart';
import '../extensions/ui.dart';

class FotionClipboardData {
  final String html;
  final String text;
  final List<UploadFile> files;

  const FotionClipboardData({this.html = '', this.text = '', this.files = const []});
}

class FotionVideoInfo {
  final String? src;
  final String? name;
  final String? mimeType;

  const FotionVideoInfo(this.src, this.name, this.mimeType);
}

class FotionDropCallbacks {
  final void Function(Offset globalPosition) onUpdate;
  final void Function() onExit;
  final void Function(Offset globalPosition, List<UploadFile> files) onDrop;

  const FotionDropCallbacks({required this.onUpdate, required this.onExit, required this.onDrop});
}

typedef FotionDropTargetBuilder = Widget Function(Widget child, FotionDropCallbacks callbacks);

typedef FotionVideoBuilder = Widget Function(BuildContext context, FotionVideoInfo video);

class FotionServices {
  final Future<void> Function(String url) launcher;
  final ImageProvider Function(String src) imageProvider;
  final ImageProvider? Function(UploadFile file) uploadPreview;
  final FotionVideoBuilder? videoBuilder;
  final Future<FotionClipboardData> Function() clipboardReader;
  final Future<void> Function(FotionClipboardData data) clipboardWriter;
  final Future<List<UploadFile>> Function(UploadKind kind) filePicker;
  final FotionDropTargetBuilder? dropTarget;
  final Future<String> Function(String locale) emojiLoader;
  final FotionPreferences preferences;

  const FotionServices({
    this.launcher = FotionServices.launch,
    this.imageProvider = FotionServices.image,
    this.uploadPreview = FotionServices.preview,
    this.videoBuilder,
    this.clipboardReader = FotionClipboard.read,
    this.clipboardWriter = FotionClipboard.write,
    this.filePicker = FotionServices.pick,
    this.dropTarget,
    this.emojiLoader = FotionServices.loadEmoji,
    this.preferences = const SharedPreferencesStore(),
  });

  static Future<String> loadEmoji(String locale) async {
    final name = locale == 'pl' ? 'pl' : 'en';
    try {
      return await rootBundle.loadString('packages/fotion/assets/emoji/$name.json');
    } catch (error) {
      return rootBundle.loadString('assets/emoji/$name.json');
    }
  }

  static Future<void> launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static ImageProvider image(String src) {
    if (src.startsWith('data:')) {
      final data = UriData.parse(src);
      return MemoryImage(data.contentAsBytes());
    }
    if (src.startsWith('file:')) return FileImage(File.fromUri(Uri.parse(src)));
    return NetworkImage(src);
  }

  static ImageProvider? preview(UploadFile file) {
    final bytes = file.bytes;
    final path = file.path;
    if ((bytes == null || bytes.isEmpty) && path != null) return FileImage(File(path));
    if (bytes == null || bytes.isEmpty) return null;
    return MemoryImage(Uint8List.fromList(bytes));
  }

  static const Map<String, String> mimeTypes = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'svg': 'image/svg+xml',
    'heic': 'image/heic',
    'mp4': 'video/mp4',
    'mov': 'video/quicktime',
    'webm': 'video/webm',
    'pdf': 'application/pdf',
    'zip': 'application/zip',
    'txt': 'text/plain',
    'json': 'application/json',
  };

  static String mimeTypeOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : mimeTypes[name.substring(dot + 1).toLowerCase()] ?? '';
  }

  static Future<List<UploadFile>> pick(UploadKind kind) async {
    final type = switch (kind) {
      UploadKind.image => FileType.image,
      UploadKind.video => FileType.video,
      _ => FileType.any,
    };
    final result = await FilePicker.platform.pickFiles(type: type, allowMultiple: true, withData: kIsWeb);
    if (result == null) return const [];
    return [
      for (final file in result.files)
        UploadFile(
          name: file.name,
          size: file.size,
          mimeType: mimeTypeOf(file.name),
          bytes: file.bytes,
          path: kIsWeb ? null : file.path,
          reader: kIsWeb || file.path == null ? null : File(file.path!).readAsBytes,
        ),
    ];
  }
}

class FotionClipboard {
  static String lastText = '';
  static String lastHtml = '';

  static Future<void> write(FotionClipboardData data) async {
    lastText = data.text;
    lastHtml = data.html;
    await Clipboard.setData(ClipboardData(text: data.text));
  }

  static Future<FotionClipboardData> read() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    return FotionClipboardData(text: text, html: text.isNotEmpty && text == lastText ? lastHtml : '');
  }
}

abstract class FotionPreferences {
  Future<String?> read(String key);

  Future<void> write(String key, String value);
}

class SharedPreferencesStore implements FotionPreferences {
  const SharedPreferencesStore();

  @override
  Future<String?> read(String key) async => (await SharedPreferences.getInstance()).getString(key);

  @override
  Future<void> write(String key, String value) async => (await SharedPreferences.getInstance()).setString(key, value);
}

class MemoryPreferences implements FotionPreferences {
  final Map<String, String> values = {};

  MemoryPreferences();

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
