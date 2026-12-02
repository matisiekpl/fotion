import 'dart:typed_data';

import 'content.dart';
import 'decoding.dart';
import 'doc.dart';
import 'encoding.dart';
import 'id.dart';
import 'item.dart';
import 'types/abstract.dart';

class AbsolutePosition {
  final AbstractType type;
  final int index;
  final int assoc;

  AbsolutePosition(this.type, this.index, [this.assoc = 0]);
}

class RelativePosition {
  final ID? type;
  final String? tname;
  final ID? item;
  final int assoc;

  RelativePosition(this.type, this.tname, this.item, [this.assoc = 0]);

  Map<String, Object?> toJson() {
    final json = <String, Object?>{};
    if (type != null) {
      json['type'] = type!.toJson();
    }
    if (tname != null && tname!.isNotEmpty) {
      json['tname'] = tname;
    }
    if (item != null) {
      json['item'] = item!.toJson();
    }
    json['assoc'] = assoc;
    return json;
  }

  static ID? idFromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    return ID((value['client'] as num).toInt(), (value['clock'] as num).toInt());
  }

  static RelativePosition fromJson(Map<String, Object?> json) => RelativePosition(
    idFromJson(json['type']),
    json['tname'] as String?,
    idFromJson(json['item']),
    (json['assoc'] as num?)?.toInt() ?? 0,
  );

  static RelativePosition create(AbstractType type, ID? item, [int assoc = 0]) {
    ID? typeId;
    String? tname;
    final typeItem = type.item;
    if (typeItem == null) {
      tname = type.document!.findRootTypeKey(type);
    } else {
      typeId = ID(typeItem.id.client, typeItem.id.clock);
    }
    return RelativePosition(typeId, tname, item, assoc);
  }

  static RelativePosition createRelativePositionFromTypeIndex(AbstractType type, int index, [int assoc = 0]) {
    var remaining = index;
    var current = type.start;
    if (assoc < 0) {
      if (remaining == 0) {
        return create(type, null, assoc);
      }
      remaining--;
    }
    while (current != null) {
      if (!current.deleted && current.countable) {
        if (current.length > remaining) {
          return create(type, ID(current.id.client, current.id.clock + remaining), assoc);
        }
        remaining -= current.length;
      }
      if (current.right == null && assoc < 0) {
        return create(type, current.lastId, assoc);
      }
      current = current.right;
    }
    return create(type, null, assoc);
  }

  void write(Encoder encoder) {
    if (item != null) {
      encoder.writeVarUint(0);
      item!.write(encoder);
    } else if (tname != null) {
      encoder.writeUint8(1);
      encoder.writeVarString(tname!);
    } else if (type != null) {
      encoder.writeUint8(2);
      type!.write(encoder);
    } else {
      throw StateError('Unexpected case');
    }
    encoder.writeVarInt(assoc);
  }

  Uint8List encode() {
    final encoder = Encoder();
    write(encoder);
    return encoder.toBytes();
  }

  static RelativePosition read(Decoder decoder) {
    ID? type;
    String? tname;
    ID? itemId;
    switch (decoder.readVarUint()) {
      case 0:
        itemId = ID.read(decoder);
      case 1:
        tname = decoder.readVarString();
      case 2:
        type = ID.read(decoder);
    }
    final assoc = decoder.hasContent ? decoder.readVarInt() : 0;
    return RelativePosition(type, tname, itemId, assoc);
  }

  static RelativePosition decode(Uint8List bytes) => read(Decoder(bytes));

  static AbsolutePosition? createAbsolutePositionFromRelativePosition(
    RelativePosition position,
    Doc document, [
    bool followUndoneDeletions = true,
  ]) {
    final store = document.store;
    final rightId = position.item;
    final typeId = position.type;
    final tname = position.tname;
    final assoc = position.assoc;
    AbstractType? type;
    var index = 0;
    if (rightId != null) {
      if (store.getState(rightId.client) <= rightId.clock) {
        return null;
      }
      final result = followUndoneDeletions
          ? Item.followRedone(store, rightId)
          : RedoneResult(store.find(rightId), rightId.clock - store.find(rightId).id.clock);
      final right = result.item;
      if (right is! Item) {
        return null;
      }
      type = right.parentType;
      if (type.item == null || !type.item!.deleted) {
        index = (right.deleted || !right.countable) ? 0 : (result.difference + (assoc >= 0 ? 0 : 1));
        var current = right.left;
        while (current != null) {
          if (!current.deleted && current.countable) {
            index += current.length;
          }
          current = current.left;
        }
      }
    } else {
      if (tname != null) {
        type = document.getType(tname);
      } else if (typeId != null) {
        if (store.getState(typeId.client) <= typeId.clock) {
          return null;
        }
        final typeItem = followUndoneDeletions ? Item.followRedone(store, typeId).item : store.find(typeId);
        if (typeItem is Item && typeItem.content is ContentType) {
          type = (typeItem.content as ContentType).type;
        } else {
          return null;
        }
      } else {
        throw StateError('Unexpected case');
      }
      index = assoc >= 0 ? type.typeLength : 0;
    }
    return AbsolutePosition(type, index, position.assoc);
  }

  static bool compare(RelativePosition? first, RelativePosition? second) =>
      identical(first, second) ||
      (first != null &&
          second != null &&
          first.tname == second.tname &&
          ID.compare(first.item, second.item) &&
          ID.compare(first.type, second.type) &&
          first.assoc == second.assoc);
}
