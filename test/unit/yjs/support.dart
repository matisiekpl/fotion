import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:fotion/src/collaboration/yjs/yjs.dart';

class YjsFixtures {
  static const String directory = 'test/fixtures/yjs';
  static const DeepCollectionEquality equality = DeepCollectionEquality();

  static Uint8List bytes(String name) => File('$directory/$name').readAsBytesSync();

  static Object? json(String name) => jsonDecode(File('$directory/$name').readAsStringSync());

  static Uint8List fromHex(String hex) =>
      Uint8List.fromList([for (var index = 0; index < hex.length; index += 2) int.parse(hex.substring(index, index + 2), radix: 16)]);

  static String toHex(Uint8List bytes) => bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static Object? plain(Object? value) {
    if (value is Uint8List) {
      return {'__bytes': value.toList()};
    }
    if (value is AbstractType) {
      return treeOf(value);
    }
    if (value is List) {
      return [for (final element in value) plain(element)];
    }
    if (value is Map) {
      return {for (final entry in value.entries) entry.key.toString(): plain(entry.value)};
    }
    return value;
  }

  static Map<String, Object?> treeOf(AbstractType type) {
    if (type is YXmlElement) {
      return {
        'type': 'element',
        'nodeName': type.nodeName,
        'attributes': plain(type.getAttributes()),
        'children': [for (final child in type.toArray()) treeOf(child as AbstractType)],
      };
    }
    if (type is YXmlText) {
      return {'type': 'text', 'delta': plain(type.toDelta())};
    }
    if (type is YXmlFragment) {
      return {
        'type': 'fragment',
        'children': [for (final child in type.toArray()) treeOf(child as AbstractType)],
      };
    }
    if (type is YText) {
      return {'type': 'ytext', 'delta': plain(type.toDelta())};
    }
    if (type is YMap) {
      final entries = <String, Object?>{};
      type.forEach((value, key) => entries[key] = plain(value));
      return {'type': 'map', 'entries': entries};
    }
    if (type is YArray) {
      return {'type': 'array', 'values': plain(type.toArray())};
    }
    return {'type': 'unknown'};
  }

  static Map<String, Object?> stateVectorJson(Doc document) => {
    for (final entry in document.store.getStateVector().entries) entry.key.toString(): entry.value,
  };

  static bool sameJson(Object? first, Object? second) =>
      equality.equals(jsonDecode(YJson.stringify(first)), jsonDecode(YJson.stringify(second)));

  static void sync(Doc source, Doc target) {
    YUpdate.applyUpdate(
      target,
      YUpdate.encodeStateAsUpdate(source, YUpdate.encodeStateVector(target)),
      'remote',
    );
  }

  static Doc documentFrom(Uint8List update, {int? clientID}) {
    final document = Doc(clientID: clientID);
    YUpdate.applyUpdate(document, update);
    return document;
  }
}

class RandomEditor {
  final Random random;

  RandomEditor(this.random);

  static const List<String> words = ['a', 'bc', 'def', '😀', 'ż', ' ', '\n'];

  List<YXmlText> texts(AbstractType type) {
    final result = <YXmlText>[];
    if (type is YXmlText) {
      result.add(type);
    } else if (type is YXmlFragment) {
      for (final child in type.toArray()) {
        result.addAll(texts(child as AbstractType));
      }
    }
    return result;
  }

  List<YXmlFragment> containers(YXmlFragment fragment) {
    final result = <YXmlFragment>[fragment];
    for (final child in fragment.toArray()) {
      if (child is YXmlElement) {
        result.addAll(containers(child));
      }
    }
    return result;
  }

  void edit(Doc document) {
    final fragment = document.getXmlFragment('doc');
    final operation = random.nextInt(8);
    final textList = texts(fragment);
    final containerList = containers(fragment);
    if (operation <= 2 && textList.isNotEmpty) {
      final text = textList[random.nextInt(textList.length)];
      final word = words[random.nextInt(words.length)];
      final attributes = random.nextBool() ? null : <String, Object?>{'bold': random.nextBool() ? true : null};
      text.insert(random.nextInt(text.length + 1), word, attributes);
    } else if (operation == 3 && textList.isNotEmpty) {
      final text = textList[random.nextInt(textList.length)];
      if (text.length > 0) {
        final index = random.nextInt(text.length);
        text.delete(index, min(1 + random.nextInt(3), text.length - index));
      }
    } else if (operation == 4 && textList.isNotEmpty) {
      final text = textList[random.nextInt(textList.length)];
      if (text.length > 0) {
        final index = random.nextInt(text.length);
        text.format(index, min(1 + random.nextInt(4), text.length - index), {
          'link': random.nextBool() ? {'href': 'https://example.dev/${random.nextInt(9)}'} : null,
        });
      }
    } else if (operation == 5) {
      final container = containerList[random.nextInt(containerList.length)];
      final element = YXmlElement(random.nextBool() ? 'paragraph' : 'blockquote');
      element.setAttribute('id', random.nextInt(1000));
      element.insert(0, [YXmlText('new')]);
      container.insert(random.nextInt(container.length + 1), [element]);
    } else if (operation == 6) {
      final container = containerList[random.nextInt(containerList.length)];
      if (container.length > 0) {
        container.delete(random.nextInt(container.length));
      }
    } else {
      final elements = containerList.whereType<YXmlElement>().toList();
      if (elements.isNotEmpty) {
        elements[random.nextInt(elements.length)].setAttribute('level', random.nextInt(4));
      }
    }
  }
}
