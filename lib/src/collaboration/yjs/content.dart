import 'dart:typed_data';

import 'coder.dart';
import 'item.dart';
import 'json.dart';
import 'store.dart';
import 'transaction.dart';
import 'types/abstract.dart';
import 'types/array.dart';
import 'types/element.dart';
import 'types/fragment.dart';
import 'types/hook.dart';
import 'types/map.dart';
import 'types/text.dart';
import 'types/xml_text.dart';

abstract class AbstractContent {
  int getLength();

  List<Object?> getContent();

  bool isCountable();

  AbstractContent copy();

  AbstractContent splice(int offset);

  bool mergeWith(AbstractContent right);

  void integrate(Transaction transaction, Item item) {}

  void delete(Transaction transaction) {}

  void gc(StructStore store) {}

  void write(UpdateEncoder encoder, int offset);

  int getRef();

  static AbstractContent read(UpdateDecoder decoder, int info) {
    switch (info & 0x1f) {
      case 1:
        return ContentDeleted(decoder.readLength());
      case 2:
        return ContentJSON.read(decoder);
      case 3:
        return ContentBinary(decoder.readBuffer());
      case 4:
        return ContentString(decoder.readString());
      case 5:
        return ContentEmbed(decoder.readJson());
      case 6:
        return ContentFormat(decoder.readKey(), decoder.readJson());
      case 7:
        return ContentType(ContentType.readType(decoder));
      case 8:
        return ContentAny.read(decoder);
      case 9:
        final guid = decoder.readString();
        final options = decoder.readAny();
        return ContentDoc(guid, options is Map<String, Object?> ? options : <String, Object?>{});
      default:
        throw StateError('Unexpected content type ${info & 0x1f}');
    }
  }
}

class ContentDeleted extends AbstractContent {
  int length;

  ContentDeleted(this.length);

  @override
  int getLength() => length;

  @override
  List<Object?> getContent() => const [];

  @override
  bool isCountable() => false;

  @override
  AbstractContent copy() => ContentDeleted(length);

  @override
  AbstractContent splice(int offset) {
    final right = ContentDeleted(length - offset);
    length = offset;
    return right;
  }

  @override
  bool mergeWith(AbstractContent right) {
    length += (right as ContentDeleted).length;
    return true;
  }

  @override
  void integrate(Transaction transaction, Item item) {
    transaction.deleteSet.add(item.id.client, item.id.clock, length);
    item.markDeleted();
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeLength(length - offset);
  }

  @override
  int getRef() => 1;
}

class ContentJSON extends AbstractContent {
  List<Object?> array;

  ContentJSON(this.array);

  static ContentJSON read(UpdateDecoder decoder) {
    final length = decoder.readLength();
    final values = <Object?>[];
    for (var index = 0; index < length; index++) {
      final value = decoder.readString();
      values.add(value == 'undefined' ? null : YJson.parse(value));
    }
    return ContentJSON(values);
  }

  @override
  int getLength() => array.length;

  @override
  List<Object?> getContent() => array;

  @override
  bool isCountable() => true;

  @override
  AbstractContent copy() => ContentJSON(array);

  @override
  AbstractContent splice(int offset) {
    final right = ContentJSON(array.sublist(offset));
    array = array.sublist(0, offset);
    return right;
  }

  @override
  bool mergeWith(AbstractContent right) {
    array = [...array, ...(right as ContentJSON).array];
    return true;
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeLength(array.length - offset);
    for (var index = offset; index < array.length; index++) {
      encoder.writeString(YJson.stringify(array[index]));
    }
  }

  @override
  int getRef() => 2;
}

class ContentBinary extends AbstractContent {
  Uint8List content;

  ContentBinary(this.content);

  @override
  int getLength() => 1;

  @override
  List<Object?> getContent() => [content];

  @override
  bool isCountable() => true;

  @override
  AbstractContent copy() => ContentBinary(content);

  @override
  AbstractContent splice(int offset) => throw UnimplementedError();

  @override
  bool mergeWith(AbstractContent right) => false;

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeBuffer(content);
  }

  @override
  int getRef() => 3;
}

class ContentString extends AbstractContent {
  String string;

  ContentString(this.string);

  @override
  int getLength() => string.length;

  @override
  List<Object?> getContent() => string.split('');

  @override
  bool isCountable() => true;

  @override
  AbstractContent copy() => ContentString(string);

  @override
  AbstractContent splice(int offset) {
    final right = ContentString(string.substring(offset));
    string = string.substring(0, offset);
    final firstCharacterCode = string.codeUnitAt(offset - 1);
    if (firstCharacterCode >= 0xD800 && firstCharacterCode <= 0xDBFF) {
      string = '${string.substring(0, offset - 1)}�';
      right.string = '�${right.string.substring(1)}';
    }
    return right;
  }

  @override
  bool mergeWith(AbstractContent right) {
    string += (right as ContentString).string;
    return true;
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeString(offset == 0 ? string : string.substring(offset));
  }

  @override
  int getRef() => 4;
}

class ContentEmbed extends AbstractContent {
  Object? embed;

  ContentEmbed(this.embed);

  @override
  int getLength() => 1;

  @override
  List<Object?> getContent() => [embed];

  @override
  bool isCountable() => true;

  @override
  AbstractContent copy() => ContentEmbed(embed);

  @override
  AbstractContent splice(int offset) => throw UnimplementedError();

  @override
  bool mergeWith(AbstractContent right) => false;

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeJson(embed);
  }

  @override
  int getRef() => 5;
}

class ContentFormat extends AbstractContent {
  String key;
  Object? value;

  ContentFormat(this.key, this.value);

  @override
  int getLength() => 1;

  @override
  List<Object?> getContent() => const [];

  @override
  bool isCountable() => false;

  @override
  AbstractContent copy() => ContentFormat(key, value);

  @override
  AbstractContent splice(int offset) => throw UnimplementedError();

  @override
  bool mergeWith(AbstractContent right) => false;

  @override
  void integrate(Transaction transaction, Item item) {
    final parent = item.parent;
    if (parent is YText) {
      parent.hasFormatting = true;
    }
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeKey(key);
    encoder.writeJson(value);
  }

  @override
  int getRef() => 6;
}

class ContentType extends AbstractContent {
  static const int arrayRefID = 0;
  static const int mapRefID = 1;
  static const int textRefID = 2;
  static const int xmlElementRefID = 3;
  static const int xmlFragmentRefID = 4;
  static const int xmlHookRefID = 5;
  static const int xmlTextRefID = 6;

  final AbstractType type;

  ContentType(this.type);

  static AbstractType readType(UpdateDecoder decoder) {
    final typeRef = decoder.readTypeRef();
    switch (typeRef) {
      case arrayRefID:
        return YArray();
      case mapRefID:
        return YMap();
      case textRefID:
        return YText();
      case xmlElementRefID:
        return YXmlElement(decoder.readKey());
      case xmlFragmentRefID:
        return YXmlFragment();
      case xmlHookRefID:
        return YXmlHook(decoder.readKey());
      case xmlTextRefID:
        return YXmlText();
      default:
        throw StateError('Unexpected type ref $typeRef');
    }
  }

  @override
  int getLength() => 1;

  @override
  List<Object?> getContent() => [type];

  @override
  bool isCountable() => true;

  @override
  AbstractContent copy() => ContentType(type.copy());

  @override
  AbstractContent splice(int offset) => throw UnimplementedError();

  @override
  bool mergeWith(AbstractContent right) => false;

  @override
  void integrate(Transaction transaction, Item item) {
    type.integrate(transaction.document, item);
  }

  @override
  void delete(Transaction transaction) {
    var item = type.start;
    while (item != null) {
      if (!item.deleted) {
        item.delete(transaction);
      } else if (item.id.clock < (transaction.beforeState[item.id.client] ?? 0)) {
        transaction.mergeStructs.add(item);
      }
      item = item.right;
    }
    for (final mapItem in type.typeMap.values) {
      if (!mapItem.deleted) {
        mapItem.delete(transaction);
      } else if (mapItem.id.clock < (transaction.beforeState[mapItem.id.client] ?? 0)) {
        transaction.mergeStructs.add(mapItem);
      }
    }
    transaction.changed.remove(type);
  }

  @override
  void gc(StructStore store) {
    var item = type.start;
    while (item != null) {
      item.gc(store, true);
      item = item.right;
    }
    type.start = null;
    for (final mapItem in type.typeMap.values) {
      Item? current = mapItem;
      while (current != null) {
        current.gc(store, true);
        current = current.left;
      }
    }
    type.typeMap = {};
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    type.write(encoder);
  }

  @override
  int getRef() => 7;
}

class ContentAny extends AbstractContent {
  List<Object?> array;

  ContentAny(this.array);

  static ContentAny read(UpdateDecoder decoder) {
    final length = decoder.readLength();
    final values = <Object?>[];
    for (var index = 0; index < length; index++) {
      values.add(decoder.readAny());
    }
    return ContentAny(values);
  }

  @override
  int getLength() => array.length;

  @override
  List<Object?> getContent() => array;

  @override
  bool isCountable() => true;

  @override
  AbstractContent copy() => ContentAny(array);

  @override
  AbstractContent splice(int offset) {
    final right = ContentAny(array.sublist(offset));
    array = array.sublist(0, offset);
    return right;
  }

  @override
  bool mergeWith(AbstractContent right) {
    array = [...array, ...(right as ContentAny).array];
    return true;
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeLength(array.length - offset);
    for (var index = offset; index < array.length; index++) {
      encoder.writeAny(array[index]);
    }
  }

  @override
  int getRef() => 8;
}

class ContentDoc extends AbstractContent {
  final String guid;
  final Map<String, Object?> options;

  ContentDoc(this.guid, this.options);

  @override
  int getLength() => 1;

  @override
  List<Object?> getContent() => [this];

  @override
  bool isCountable() => true;

  @override
  AbstractContent copy() => ContentDoc(guid, options);

  @override
  AbstractContent splice(int offset) => throw UnimplementedError();

  @override
  bool mergeWith(AbstractContent right) => false;

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeString(guid);
    encoder.writeAny(options);
  }

  @override
  int getRef() => 9;
}
