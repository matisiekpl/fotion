class DeepEquality {
  static bool equal(Object? first, Object? second) {
    if (identical(first, second) || first == second) return true;
    if (first is List && second is List) {
      if (first.length != second.length) return false;
      for (var index = 0; index < first.length; index++) {
        if (!equal(first[index], second[index])) return false;
      }
      return true;
    }
    if (first is Map && second is Map) {
      for (final key in first.keys) {
        if (!second.containsKey(key) || !equal(first[key], second[key])) return false;
      }
      for (final key in second.keys) {
        if (!first.containsKey(key)) return false;
      }
      return true;
    }
    return false;
  }
}
