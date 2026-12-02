import 'dart:convert';

import '../model/model.dart';
import 'digest.dart';
import 'reconcile.dart';
import 'sync.dart';
import 'yjs/yjs.dart';

class BindingMeta {
  final Map<AbstractType, Object> mapping = Map.identity();
  final Map<AbstractType, Node> projected = Map.identity();
  final Map<MarkType, bool> overlapping = Map.identity();
  void Function(Object error)? reportInvalidContent;
  void Function(YXmlText text)? deferTextMerge;

  void deleteMapping(Object? type) {
    if (type is YXmlFragment || type is YText || type is YXmlHook) {
      mapping.remove(type);
      projected.remove(type);
    }
  }

  void clearMapping() {
    mapping.clear();
    projected.clear();
  }

  Node? createNode(YXmlElement element, Schema schema) {
    final cached = mapping[element];
    final cachedNode = cached is Node ? cached : null;
    if (cachedNode != null && identical(projected[element], cachedNode)) return cachedNode;
    final children = <Node>[];
    var hasSkippedChild = false;
    for (final child in element.toArray()) {
      if (child is YXmlElement) {
        final node = createNode(child, schema);
        if (node == null || !identical(mapping[child], node)) hasSkippedChild = true;
        if (node != null) children.add(node);
      } else if (child is YXmlText) {
        final defer = deferTextMerge;
        if (defer != null) {
          defer(child);
        } else {
          YConvert.mergeNextText(child);
        }
        final textNodes = createTextNodes(child, schema);
        if (textNodes == null) hasSkippedChild = true;
        children.addAll(textNodes ?? const []);
      }
    }
    try {
      var node = schema.node(element.nodeName, element.getAttributes(), children);
      if (cachedNode != null && cachedNode.eq(node)) node = cachedNode;
      if (hasSkippedChild && reportInvalidContent != null) {
        deleteMapping(element);
        return node;
      }
      mapping[element] = node;
      projected[element] = node;
      return node;
    } catch (error) {
      deleteMapping(element);
      final report = reportInvalidContent;
      if (report != null) {
        report(error);
        return null;
      }
      YConvert.deleteType(element);
      return null;
    }
  }

  List<Node>? createTextNodes(YXmlText text, Schema schema) {
    try {
      return [
        for (final delta in text.toDelta())
          schema.text(
            delta['insert'] is String ? delta['insert'] as String : throw StateError('Cannot project a Yjs text embed'),
            YConvert.attributesToMarks(delta['attributes'] as Map<String, Object?>?, schema),
          ),
      ];
    } catch (error) {
      final report = reportInvalidContent;
      if (report != null) {
        report(error);
      } else {
        YConvert.deleteType(text);
      }
      return null;
    }
  }

  AbstractType createType(Object content) => content is List<Node> ? createTextType(content) : createElementType(content as Node);

  YXmlElement createElementType(Node node) {
    final type = YXmlElement(node.type.name);
    node.attrs.forEach((key, value) {
      if (value != null && key != 'ychange') type.setAttribute(key, value);
    });
    type.insert(0, [for (final child in YConvert.normalize(node)) createType(child)]);
    mapping[type] = node;
    return type;
  }

  YXmlText createTextType(List<Node> nodes) {
    final type = YXmlText();
    type.applyDelta([
      for (final node in nodes) {'insert': node.text ?? '', 'attributes': marksToAttributes(node.marks)},
    ]);
    mapping[type] = nodes;
    return type;
  }

  Map<String, Object?> marksToAttributes(List<Mark> marks) {
    final attributes = <String, Object?>{};
    for (final mark in marks) {
      if (mark.type.name == 'ychange') continue;
      final isOverlapping = overlapping.putIfAbsent(mark.type, () => !mark.type.excludes(mark.type));
      attributes[isOverlapping ? '${mark.type.name}--${YConvert.hashOfJson(mark.toJson())}' : mark.type.name] = mark.attrs;
    }
    return attributes;
  }
}

class YConvert {
  static final RegExp hashedMarkName = RegExp(r'(.*)(--[a-zA-Z0-9+/=]{8})$');

  static String markName(String attributeName) => hashedMarkName.firstMatch(attributeName)?.group(1) ?? attributeName;

  static String hashOfJson(Object? json) {
    final digest = Sha256.digest((Encoder()..writeAny(json)).toBytes());
    for (var index = 6; index < digest.length; index++) {
      digest[index % 6] ^= digest[index];
    }
    return base64Encode(digest.sublist(0, 6));
  }

  static List<Mark> attributesToMarks(Map<String, Object?>? attributes, Schema schema) => [
    for (final entry in (attributes ?? const <String, Object?>{}).entries)
      schema.mark(markName(entry.key), entry.value is Map ? (entry.value as Map).cast<String, Object?>() : null),
  ];

  static List<Object> normalize(Node node) {
    final result = <Object>[];
    List<Node>? texts;
    for (final child in node.children) {
      if (child.isText) {
        if (texts == null) {
          texts = <Node>[];
          result.add(texts);
        }
        texts.add(child);
      } else {
        texts = null;
        result.add(child);
      }
    }
    return result;
  }

  static bool mappedIdentity(Object? mapped, Object content) {
    if (identical(mapped, content)) return true;
    if (mapped is! List<Node> || content is! List<Node> || mapped.length != content.length) return false;
    for (var index = 0; index < mapped.length; index++) {
      if (!identical(mapped[index], content[index])) return false;
    }
    return true;
  }

  static Map<Object?, Object?> entriesOf(Object? value) => value is Map ? value : (value is List ? value.asMap() : const {});

  static bool equalAttributes(Object? first, Object? second) {
    final firstEntries = entriesOf(first);
    final secondEntries = entriesOf(second);
    final keys = firstEntries.keys.where((key) => firstEntries[key] != null).toList();
    if (keys.length != secondEntries.values.where((value) => value != null).length) return false;
    return keys.every((key) {
      final left = firstEntries[key];
      final right = secondEntries[key];
      return key == 'ychange' ||
          left == right ||
          ((left is Map || left is List) && (right is Map || right is List) && equalAttributes(left, right));
    });
  }

  static bool equalText(YText text, List<Node> nodes) {
    final delta = text.toDelta();
    if (delta.length != nodes.length) return false;
    for (var index = 0; index < delta.length; index++) {
      final node = nodes[index];
      final attributes = (delta[index]['attributes'] as Map<String, Object?>?) ?? const <String, Object?>{};
      if (delta[index]['insert'] != node.text || attributes.length != node.marks.length) return false;
      for (final entry in attributes.entries) {
        final name = markName(entry.key);
        final mark = node.marks.where((candidate) => candidate.type.name == name).firstOrNull;
        if (mark == null || !equalAttributes(entry.value, mark.attrs)) return false;
      }
    }
    return true;
  }

  static ({int index, int remove, String insert}) simpleDiff(String first, String second) {
    var left = 0;
    var right = 0;
    while (left < first.length && left < second.length && first.codeUnitAt(left) == second.codeUnitAt(left)) {
      left++;
    }
    if (left > 0 && first.codeUnitAt(left - 1) >= 0xd800 && first.codeUnitAt(left - 1) <= 0xdbff) left--;
    while (right + left < first.length &&
        right + left < second.length &&
        first.codeUnitAt(first.length - right - 1) == second.codeUnitAt(second.length - right - 1)) {
      right++;
    }
    if (right > 0 && first.codeUnitAt(first.length - right) >= 0xdc00 && first.codeUnitAt(first.length - right) <= 0xdfff) right--;
    return (index: left, remove: first.length - left - right, insert: second.substring(left, second.length - right));
  }

  static void mergeNextText(YXmlText text) {
    final content = text.item?.right?.content;
    final next = content is ContentType ? content.type : null;
    if (next is! YText) return;
    final nextItem = next.item;
    final nextDocument = next.document;
    if (nextItem == null || nextDocument == null || nextItem.deleted || nextItem.id.client != nextDocument.clientID) return;
    text.applyDelta([
      {'retain': text.length},
      ...next.toDelta(),
    ]);
    nextDocument.transact((transaction) => nextItem.delete(transaction));
  }

  static void deleteType(AbstractType type) {
    final document = type.document;
    final item = type.item;
    if (document == null || item == null) throw StateError('Unexpected case');
    document.transact((transaction) => item.delete(transaction), SyncPlugin.key);
  }

  static Node fragmentToNode(YXmlFragment fragment, Schema schema) {
    final meta = BindingMeta();
    return schema.topNodeType.create(
      null,
      Fragment.fromArray([
        for (final type in fragment.toArray())
          ?meta.createNode(type is YXmlElement ? type : throw UnsupportedError('Method unimplemented'), schema),
      ]),
    );
  }

  static YXmlFragment jsonToFragment(Schema schema, Object? json, YXmlFragment fragment) {
    BindingMeta().updateFragment(fragment.document, fragment, Node.fromJson(schema, json));
    return fragment;
  }

  static Map<String, Object?> fragmentToJson(YXmlFragment fragment) => {
    'type': 'doc',
    'content': [for (final item in fragment.toArray()) ...serialize(item)],
  };

  static List<Map<String, Object?>> serialize(Object? item) {
    if (item is YXmlText) {
      return [
        for (final delta in item.toDelta())
          {
            'type': 'text',
            'text': delta['insert'],
            if (delta['attributes'] case final Map<String, Object?> attributes)
              'marks': [
                for (final entry in attributes.entries)
                  {
                    'type': markName(entry.key),
                    if (entry.value case final Map<Object?, Object?> value when value.isNotEmpty) 'attrs': value,
                  },
              ],
          },
      ];
    }
    if (item is YXmlElement) {
      final attributes = item.getAttributes();
      final children = item.toArray();
      return [
        {
          'type': item.nodeName,
          if (attributes.isNotEmpty) 'attrs': attributes,
          if (children.isNotEmpty) 'content': [for (final child in children) ...serialize(child)],
        },
      ];
    }
    throw StateError('Unexpected case');
  }
}
