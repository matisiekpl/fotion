import '../model/model.dart';
import '../transform/transform.dart';

enum DecorationKind { widget, inline, node }

class Decoration {
  final DecorationKind kind;
  final int from;
  final int to;
  final String? key;
  final int side;
  final Map<String, String> attributes;
  final Object? payload;

  const Decoration({
    required this.kind,
    required this.from,
    required this.to,
    this.key,
    this.side = 0,
    this.attributes = const {},
    this.payload,
  });

  factory Decoration.widget(int position, {String? key, int side = 0, Object? payload, Map<String, String> attributes = const {}}) {
    return Decoration(kind: DecorationKind.widget, from: position, to: position, key: key, side: side, payload: payload, attributes: attributes);
  }

  factory Decoration.inline(int from, int to, {String? key, Map<String, String> attributes = const {}, Object? payload}) {
    return Decoration(kind: DecorationKind.inline, from: from, to: to, key: key, attributes: attributes, payload: payload);
  }

  factory Decoration.node(int from, int to, {String? key, Map<String, String> attributes = const {}, Object? payload}) {
    return Decoration(kind: DecorationKind.node, from: from, to: to, key: key, attributes: attributes, payload: payload);
  }

  List<String> get classes {
    final value = attributes['class'];
    if (value == null || value.trim().isEmpty) return const [];
    return value.trim().split(RegExp(r'\s+'));
  }

  bool hasClass(String name) => classes.contains(name);

  Decoration? map(Mappable mapping) {
    switch (kind) {
      case DecorationKind.widget:
        final result = mapping.mapResult(from, side < 0 ? -1 : 1);
        if (result.deleted) return null;
        return Decoration(kind: kind, from: result.pos, to: result.pos, key: key, side: side, attributes: attributes, payload: payload);
      case DecorationKind.inline:
        final start = mapping.map(from, 1);
        final end = mapping.map(to, -1);
        if (start >= end) return null;
        return Decoration(kind: kind, from: start, to: end, key: key, attributes: attributes, payload: payload);
      case DecorationKind.node:
        final start = mapping.mapResult(from, 1);
        final end = mapping.mapResult(to, -1);
        if (start.deleted && end.deleted || start.pos >= end.pos) return null;
        return Decoration(kind: kind, from: start.pos, to: end.pos, key: key, attributes: attributes, payload: payload);
    }
  }
}

class DecorationSet {
  final List<Decoration> decorations;

  const DecorationSet(this.decorations);

  static const DecorationSet empty = DecorationSet([]);

  static DecorationSet create(Node document, List<Decoration> decorations) {
    final size = document.content.size;
    return DecorationSet([
      for (final decoration in decorations)
        if (decoration.from >= 0 && decoration.to <= size) decoration,
    ]);
  }

  bool get isEmpty => decorations.isEmpty;

  DecorationSet map(Mappable mapping, Node document) {
    final mapped = <Decoration>[];
    for (final decoration in decorations) {
      final result = decoration.map(mapping);
      if (result != null) mapped.add(result);
    }
    return DecorationSet.create(document, mapped);
  }

  DecorationSet add(Node document, List<Decoration> added) => DecorationSet.create(document, [...decorations, ...added]);

  DecorationSet remove(bool Function(Decoration decoration) predicate) {
    return DecorationSet([for (final decoration in decorations) if (!predicate(decoration)) decoration]);
  }

  List<Decoration> find([int? from, int? to, bool Function(Decoration decoration)? predicate]) {
    return [
      for (final decoration in decorations)
        if ((from == null || decoration.to >= from) && (to == null || decoration.from <= to) && (predicate == null || predicate(decoration)))
          decoration,
    ];
  }

  List<Decoration> ofKind(DecorationKind kind) => [for (final decoration in decorations) if (decoration.kind == kind) decoration];

  static DecorationSet merge(Iterable<DecorationSet> sets) {
    return DecorationSet([for (final set in sets) ...set.decorations]);
  }
}
