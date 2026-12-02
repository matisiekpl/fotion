import 'package:html/dom.dart' as dom;

import '../core/editor.dart';
import '../core/extension.dart';
import '../format/spec.dart';
import '../model/model.dart';

class YoutubeUrls {
  static final RegExp embeddable = RegExp(
    r'^((?:https?:)?\/\/)?((?:www|m|music)\.)?((?:youtube\.com|youtu\.be|youtube-nocookie\.com))(\/(?:[\w-]+\?v=|embed\/|v\/)?)([\w-]+)(\S+)?$',
  );
  static final RegExp linkBox = RegExp(r'^(https?:\/\/)?(www\.|m\.)?(youtube\.com\/(watch\?.*v=|embed\/|shorts\/|live\/)|youtu\.be\/)[\w-]+', caseSensitive: false);

  static bool isValid(String? url) => url != null && url.isNotEmpty && embeddable.hasMatch(url);

  static bool isLinkBoxUrl(String value) => linkBox.hasMatch(value.trim());

  static String normalizeLinkBoxUrl(String value) {
    final trimmed = value.trim();
    return RegExp(r'^https?:\/\/', caseSensitive: false).hasMatch(trimmed) ? trimmed : 'https://$trimmed';
  }

  static String? embedUrl(String? url, {bool nocookie = true, int start = 0, int rel = 1}) {
    if (!isValid(url)) return null;
    final value = url!;
    if (value.contains('/embed/')) return value;
    final base = nocookie ? 'https://www.youtube-nocookie.com/embed/' : 'https://www.youtube.com/embed/';
    if (value.contains('youtu.be')) {
      final id = value.split('/').last;
      return id.isEmpty ? null : '$base$id';
    }
    final match = RegExp(r'(?:(v|list)=|\/(?:shorts|live)\/)([-\w]+)').firstMatch(value);
    if (match == null || match.group(2) == null) return null;
    final playlist = match.group(1) == 'list';
    final output = playlist ? 'https://www.youtube-nocookie.com/embed/videoseries?list=${match.group(2)}' : '$base${match.group(2)}';
    final parameters = [if (start != 0) 'start=$start', 'rel=$rel'];
    return '$output${playlist ? '&' : '?'}${parameters.join('&')}';
  }

  static Attrs? attributesFromEmbed(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;
    final host = uri.host.replaceFirst(RegExp(r'^www\.'), '');
    if (host != 'youtube.com' && host != 'youtube-nocookie.com') return null;
    String source;
    if (uri.path == '/embed/videoseries') {
      final list = uri.queryParameters['list'];
      if (list == null || list.isEmpty) return null;
      source = 'https://www.youtube.com/playlist?list=$list';
    } else {
      final match = RegExp(r'^\/embed\/([\w-]+)$').firstMatch(uri.path);
      if (match == null) return null;
      source = 'https://www.youtube.com/watch?v=${match.group(1)}';
    }
    if (!isValid(source)) return null;
    final start = int.tryParse(uri.queryParameters['start'] ?? '');
    return {'src': source, 'start': ?start};
  }

  static Object? dimension(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return num.tryParse(value.trim()) ?? value.trim();
  }

  static num numberOr(String? value, num fallback) {
    final parsed = value == null ? null : num.tryParse(value.trim());
    return parsed != null && parsed.isFinite ? parsed : fallback;
  }
}

class MediaExtensions {
  static HtmlOutput youtubeHtml(Node node) {
    final id = HtmlOutput.idAttributes(node);
    final start = node.attrs['start'];
    final startNumber = start is num ? start.toInt() : 0;
    return HtmlOutput('div', {
      'data-youtube-video': '',
      'data-src': node.attrs['src']?.toString(),
      'data-start': start?.toString(),
      ...id,
    }, [
      HtmlOutput('iframe', {
        'width': node.attrs['width']?.toString(),
        'height': node.attrs['height']?.toString(),
        'allowfullscreen': 'true',
        'autoplay': 'false',
        'disablekbcontrols': 'false',
        'enableiframeapi': 'false',
        'endtime': '0',
        'ivloadpolicy': '0',
        'loop': 'false',
        'modestbranding': 'false',
        'origin': '',
        'playlist': '',
        'rel': '1',
        ...id,
        'src': YoutubeUrls.embedUrl(node.attrs['src'] as String?, start: startNumber),
        'start': start?.toString(),
      }),
    ]);
  }

  static Attrs youtubeFromDiv(dom.Element element) {
    final frame = element.querySelector('iframe');
    return {
      'src': element.attributes['data-src'] ?? frame?.attributes['src'],
      'start': YoutubeUrls.numberOr(element.attributes['data-start'], 0),
      'width': YoutubeUrls.numberOr(frame?.attributes['width'], 640),
      'height': YoutubeUrls.numberOr(frame?.attributes['height'], 480),
    };
  }

  static Attrs youtubeFromFrame(dom.Element element) {
    final source = element.attributes['src'];
    final parsed = source == null ? null : (YoutubeUrls.attributesFromEmbed(source) ?? {'src': source});
    return {
      if (parsed?['src'] != null) 'src': parsed!['src'],
      if (parsed?['start'] != null) 'start': parsed!['start'],
      if (YoutubeUrls.dimension(element.attributes['width']) != null) 'width': YoutubeUrls.dimension(element.attributes['width']),
      if (YoutubeUrls.dimension(element.attributes['height']) != null) 'height': YoutubeUrls.dimension(element.attributes['height']),
    };
  }

  static bool handleYoutubePaste(EditorCore editor, PasteEvent event, Slice slice) {
    final text = event.text.trim();
    if (event.html.trim().isNotEmpty || !YoutubeUrls.isValid(text)) return false;
    return editor.chain().insertContent({'type': 'youtube', 'attrs': {'src': text}}).run();
  }

  static final FotionExtension youtube = FotionExtension(
    name: 'youtube',
    nodes: {
      'youtube': NodeSpec(
        group: 'block',
        atom: true,
        draggable: true,
        attrs: const {
          'src': AttributeSpec(defaultValue: null),
          'start': AttributeSpec(defaultValue: 0),
          'width': AttributeSpec(defaultValue: 640),
          'height': AttributeSpec(defaultValue: 480),
        },
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: youtubeHtml,
            parseRules: [
              HtmlParseRule('div', matches: (element) => element.attributes.containsKey('data-youtube-video'), attributes: youtubeFromDiv, skipContent: true),
              HtmlParseRule('iframe', matches: (element) => (element.attributes['src'] ?? '').contains('youtube'), attributes: youtubeFromFrame),
            ],
            toMarkdown: (node, serializer, context) => (node.attrs['src'] ?? '').toString(),
          ),
        },
      ),
    },
    handlePaste: handleYoutubePaste,
  );

  static final FotionExtension video = FotionExtension(
    name: 'video',
    nodes: {
      'video': NodeSpec(
        group: 'block',
        atom: true,
        selectable: true,
        draggable: true,
        attrs: const {
          'src': AttributeSpec(defaultValue: null),
          'name': AttributeSpec(defaultValue: null),
          'mimeType': AttributeSpec(defaultValue: null),
        },
        extra: {
          NodeFormat.key: NodeFormat(
            toHtml: (node) => HtmlOutput('video', {
              'controls': 'true',
              'preload': 'metadata',
              ...HtmlOutput.idAttributes(node),
              'src': node.attrs['src']?.toString(),
              if (node.attrs['name'] != null && node.attrs['name'] != '') 'title': node.attrs['name'].toString(),
              if (node.attrs['mimeType'] != null && node.attrs['mimeType'] != '') 'data-mime-type': node.attrs['mimeType'].toString(),
            }),
            parseRules: [
              HtmlParseRule(
                'video',
                skipContent: true,
                attributes: (element) {
                  final source = element.querySelector('source');
                  return {
                    'src': element.attributes['src'] ?? source?.attributes['src'],
                    'name': element.attributes['title'],
                    'mimeType': element.attributes['data-mime-type'] ?? source?.attributes['type'],
                  };
                },
              ),
            ],
            toMarkdown: (node, serializer, context) => '[${node.attrs['name'] ?? 'video'}](${node.attrs['src'] ?? ''})',
            toText: (node) => (node.attrs['name'] ?? '').toString(),
          ),
        },
      ),
    },
  );
}
