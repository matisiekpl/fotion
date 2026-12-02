import 'compare.dart';
import 'schema.dart';

class Mark {
  final MarkType type;
  final Attrs attrs;

  Mark(this.type, this.attrs);

  static const List<Mark> none = <Mark>[];

  List<Mark> addToSet(List<Mark> set) {
    List<Mark>? copy;
    var placed = false;
    for (var index = 0; index < set.length; index++) {
      final other = set[index];
      if (eq(other)) return set;
      if (type.excludes(other.type)) {
        copy ??= set.sublist(0, index);
      } else if (other.type.excludes(type)) {
        return set;
      } else {
        if (!placed && other.type.rank > type.rank) {
          copy ??= set.sublist(0, index);
          copy.add(this);
          placed = true;
        }
        if (copy != null) copy.add(other);
      }
    }
    copy ??= List.of(set);
    if (!placed) copy.add(this);
    return copy;
  }

  List<Mark> removeFromSet(List<Mark> set) {
    for (var index = 0; index < set.length; index++) {
      if (eq(set[index])) {
        return [...set.sublist(0, index), ...set.sublist(index + 1)];
      }
    }
    return set;
  }

  bool isInSet(List<Mark> set) {
    for (var index = 0; index < set.length; index++) {
      if (eq(set[index])) return true;
    }
    return false;
  }

  bool eq(Mark other) {
    return identical(this, other) || (identical(type, other.type) && DeepEquality.equal(attrs, other.attrs));
  }

  Map<String, Object?> toJson() {
    final result = <String, Object?>{'type': type.name};
    if (attrs.isNotEmpty) result['attrs'] = Map<String, Object?>.of(attrs);
    return result;
  }

  static Mark fromJson(Schema schema, Object? json) {
    if (json is! Map) throw RangeError('Invalid input for Mark.fromJSON');
    final type = schema.marks[json['type']];
    if (type == null) throw RangeError('There is no mark type ${json['type']} in this schema');
    final attributes = json['attrs'];
    return type.create(attributes is Map ? attributes.cast<String, Object?>() : null);
  }

  static bool sameSet(List<Mark> first, List<Mark> second) {
    if (identical(first, second)) return true;
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (!first[index].eq(second[index])) return false;
    }
    return true;
  }

  static List<Mark> setFrom(Object? marks) {
    if (marks == null || (marks is List && marks.isEmpty)) return Mark.none;
    if (marks is Mark) return [marks];
    final copy = List<Mark>.of(marks as List<Mark>);
    copy.sort((first, second) => first.type.rank - second.type.rank);
    return copy;
  }

  @override
  String toString() => type.name;
}
