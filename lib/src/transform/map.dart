abstract class Mappable {
  int map(int position, [int association = 1]);

  MapResult mapResult(int position, [int association = 1]);
}

class Recovery {
  static const int lower16 = 0xffff;
  static const int factor16 = 65536;

  static int make(int index, int offset) => index + offset * factor16;

  static int index(int value) => value & lower16;

  static int offset(int value) => (value - (value & lower16)) ~/ factor16;
}

class DeletionFlags {
  static const int before = 1;
  static const int after = 2;
  static const int across = 4;
  static const int side = 8;
}

class MapResult {
  final int pos;
  final int deletionInfo;
  final int? recover;

  MapResult(this.pos, this.deletionInfo, this.recover);

  bool get deleted => (deletionInfo & DeletionFlags.side) > 0;

  bool get deletedBefore => (deletionInfo & (DeletionFlags.before | DeletionFlags.across)) > 0;

  bool get deletedAfter => (deletionInfo & (DeletionFlags.after | DeletionFlags.across)) > 0;

  bool get deletedAcross => (deletionInfo & DeletionFlags.across) > 0;
}

class StepMap implements Mappable {
  final List<int> ranges;
  final bool inverted;

  StepMap.raw(this.ranges, [this.inverted = false]);

  factory StepMap(List<int> ranges, [bool inverted = false]) {
    if (ranges.isEmpty) return StepMap.empty;
    return StepMap.raw(ranges, inverted);
  }

  static final StepMap empty = StepMap.raw(const []);

  int recover(int value) {
    var difference = 0;
    final index = Recovery.index(value);
    if (!inverted) {
      for (var rangeIndex = 0; rangeIndex < index; rangeIndex++) {
        difference += ranges[rangeIndex * 3 + 2] - ranges[rangeIndex * 3 + 1];
      }
    }
    return ranges[index * 3] + difference + Recovery.offset(value);
  }

  @override
  MapResult mapResult(int position, [int association = 1]) => mapInternal(position, association, false) as MapResult;

  @override
  int map(int position, [int association = 1]) => mapInternal(position, association, true) as int;

  Object mapInternal(int position, int association, bool simple) {
    var difference = 0;
    final oldIndex = inverted ? 2 : 1;
    final newIndex = inverted ? 1 : 2;
    for (var index = 0; index < ranges.length; index += 3) {
      final start = ranges[index] - (inverted ? difference : 0);
      if (start > position) break;
      final oldSize = ranges[index + oldIndex];
      final newSize = ranges[index + newIndex];
      final end = start + oldSize;
      if (position <= end) {
        final side = oldSize == 0
            ? association
            : position == start
                ? -1
                : position == end
                    ? 1
                    : association;
        final result = start + difference + (side < 0 ? 0 : newSize);
        if (simple) return result;
        final recover = position == (association < 0 ? start : end) ? null : Recovery.make(index ~/ 3, position - start);
        var deletion = 0;
        if (oldSize > 0) {
          deletion |= position == start
              ? DeletionFlags.after
              : position == end
                  ? DeletionFlags.before
                  : DeletionFlags.across;
          if (association < 0 ? position != start : position != end) deletion |= DeletionFlags.side;
        }
        return MapResult(result, deletion, recover);
      }
      difference += newSize - oldSize;
    }
    return simple ? position + difference : MapResult(position + difference, 0, null);
  }

  bool touches(int position, int recover) {
    var difference = 0;
    final index = Recovery.index(recover);
    final oldIndex = inverted ? 2 : 1;
    final newIndex = inverted ? 1 : 2;
    for (var rangeIndex = 0; rangeIndex < ranges.length; rangeIndex += 3) {
      final start = ranges[rangeIndex] - (inverted ? difference : 0);
      if (start > position) break;
      final oldSize = ranges[rangeIndex + oldIndex];
      final end = start + oldSize;
      if (position <= end && rangeIndex == index * 3) return true;
      difference += ranges[rangeIndex + newIndex] - oldSize;
    }
    return false;
  }

  void forEach(void Function(int oldStart, int oldEnd, int newStart, int newEnd) visitor) {
    final oldIndex = inverted ? 2 : 1;
    final newIndex = inverted ? 1 : 2;
    for (var index = 0, difference = 0; index < ranges.length; index += 3) {
      final start = ranges[index];
      final oldStart = start - (inverted ? difference : 0);
      final newStart = start + (inverted ? 0 : difference);
      final oldSize = ranges[index + oldIndex];
      final newSize = ranges[index + newIndex];
      visitor(oldStart, oldStart + oldSize, newStart, newStart + newSize);
      difference += newSize - oldSize;
    }
  }

  StepMap invert() => StepMap(ranges, !inverted);

  @override
  String toString() => '${inverted ? '-' : ''}[${ranges.join(',')}]';

  static StepMap offset(int count) {
    if (count == 0) return StepMap.empty;
    return StepMap(count < 0 ? [0, -count, 0] : [0, 0, count]);
  }
}

class Mapping implements Mappable {
  List<StepMap> mapsList;
  List<int>? mirror;
  int from;
  int to;
  bool ownData;

  Mapping([List<StepMap>? maps, this.mirror, this.from = 0, int? to])
      : mapsList = maps ?? <StepMap>[],
        to = to ?? (maps != null ? maps.length : 0),
        ownData = !(maps != null || mirror != null);

  List<StepMap> get maps => mapsList;

  Mapping slice([int from = 0, int? to]) {
    return Mapping(mapsList, mirror, from, to ?? mapsList.length);
  }

  void appendMap(StepMap map, [int? mirrors]) {
    if (!ownData) {
      mapsList = List.of(mapsList);
      mirror = mirror != null ? List.of(mirror!) : null;
      ownData = true;
    }
    mapsList.add(map);
    to = mapsList.length;
    if (mirrors != null) setMirror(mapsList.length - 1, mirrors);
  }

  void appendMapping(Mapping mapping) {
    for (var index = mapping.from, startSize = mapsList.length; index < mapping.to; index++) {
      var mirrorIndex = mapping.getMirror(index);
      if (mirrorIndex != null) {
        mirrorIndex = mirrorIndex < index && mirrorIndex >= mapping.from ? startSize + (mirrorIndex - mapping.from) : null;
      }
      appendMap(mapping.mapsList[index], mirrorIndex);
    }
  }

  int? getMirror(int number) {
    final mirrors = mirror;
    if (mirrors != null) {
      for (var index = 0; index < mirrors.length; index++) {
        if (mirrors[index] == number) return mirrors[index + (index % 2 == 1 ? -1 : 1)];
      }
    }
    return null;
  }

  void setMirror(int number, int mirrorNumber) {
    mirror ??= [];
    mirror!.addAll([number, mirrorNumber]);
  }

  void appendMappingInverted(Mapping mapping) {
    for (var index = mapping.to - 1, totalSize = mapsList.length + mapping.mapsList.length; index >= mapping.from; index--) {
      var mirrorIndex = mapping.getMirror(index);
      if (mirrorIndex != null) {
        mirrorIndex = mirrorIndex > index && mirrorIndex < mapping.to ? totalSize - (mirrorIndex - mapping.from) - 1 : null;
      }
      appendMap(mapping.mapsList[index].invert(), mirrorIndex);
    }
  }

  Mapping invert() {
    final inverse = Mapping();
    inverse.appendMappingInverted(this);
    return inverse;
  }

  @override
  int map(int position, [int association = 1]) {
    if (mirror != null) return mapInternal(position, association, true) as int;
    var current = position;
    for (var index = from; index < to; index++) {
      current = mapsList[index].map(current, association);
    }
    return current;
  }

  @override
  MapResult mapResult(int position, [int association = 1]) => mapInternal(position, association, false) as MapResult;

  Object mapInternal(int position, int association, bool simple) {
    var deletion = 0;
    for (var index = from; index < to; index++) {
      final map = mapsList[index];
      final result = map.mapResult(position, association);
      if (result.recover != null) {
        final correspondence = getMirror(index);
        if (correspondence != null && correspondence > index && correspondence < to) {
          index = correspondence;
          position = mapsList[correspondence].recover(result.recover!);
          continue;
        }
      }
      deletion |= result.deletionInfo;
      position = result.pos;
    }
    return simple ? position : MapResult(position, deletion, null);
  }
}
