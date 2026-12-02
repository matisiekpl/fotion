import 'fragment.dart';
import 'schema.dart';

class MatchEdge {
  final NodeType type;
  final ContentMatch next;

  MatchEdge(this.type, this.next);
}

class ContentMatch {
  final bool validEnd;
  final List<MatchEdge> next = [];
  final List<MapEntry<NodeType, List<NodeType>?>> wrapCache = [];

  ContentMatch(this.validEnd);

  static final ContentMatch empty = ContentMatch(true);

  static ContentMatch parse(String string, Map<String, NodeType> nodeTypes) {
    final stream = TokenStream(string, nodeTypes);
    if (stream.next == null) return ContentMatch.empty;
    final expression = ContentExpression.parseExpression(stream);
    if (stream.next != null) stream.error('Unexpected trailing text');
    final match = Automaton.dfa(Automaton.nfa(expression));
    checkForDeadEnds(match, stream);
    return match;
  }

  ContentMatch? matchType(NodeType type) {
    for (final edge in next) {
      if (identical(edge.type, type)) return edge.next;
    }
    return null;
  }

  ContentMatch? matchFragment(Fragment fragment, [int start = 0, int? end]) {
    final finish = end ?? fragment.childCount;
    ContentMatch? current = this;
    for (var index = start; current != null && index < finish; index++) {
      current = current.matchType(fragment.child(index).type);
    }
    return current;
  }

  bool get inlineContent => next.isNotEmpty && next[0].type.isInline;

  NodeType? get defaultType {
    for (final edge in next) {
      final type = edge.type;
      if (!(type.isText || type.hasRequiredAttrs())) return type;
    }
    return null;
  }

  bool compatible(ContentMatch other) {
    for (final edge in next) {
      for (final otherEdge in other.next) {
        if (identical(edge.type, otherEdge.type)) return true;
      }
    }
    return false;
  }

  Fragment? fillBefore(Fragment after, [bool toEnd = false, int startIndex = 0]) {
    final seen = <ContentMatch>[this];
    Fragment? search(ContentMatch match, List<NodeType> types) {
      final finished = match.matchFragment(after, startIndex);
      if (finished != null && (!toEnd || finished.validEnd)) {
        return Fragment.from([for (final type in types) type.createAndFill()!]);
      }
      for (final edge in match.next) {
        final type = edge.type;
        if (!(type.isText || type.hasRequiredAttrs()) && !seen.contains(edge.next)) {
          seen.add(edge.next);
          final found = search(edge.next, [...types, type]);
          if (found != null) return found;
        }
      }
      return null;
    }

    return search(this, const []);
  }

  List<NodeType>? findWrapping(NodeType target) {
    for (final entry in wrapCache) {
      if (identical(entry.key, target)) return entry.value;
    }
    final computed = computeWrapping(target);
    wrapCache.add(MapEntry(target, computed));
    return computed;
  }

  List<NodeType>? computeWrapping(NodeType target) {
    final seen = <String>{};
    final active = <WrappingStep>[WrappingStep(this, null, null)];
    var cursor = 0;
    while (cursor < active.length) {
      final current = active[cursor++];
      final match = current.match;
      if (match.matchType(target) != null) {
        final result = <NodeType>[];
        for (WrappingStep? step = current; step != null && step.type != null; step = step.via) {
          result.add(step.type!);
        }
        return result.reversed.toList();
      }
      for (final edge in match.next) {
        final type = edge.type;
        if (!type.isLeaf && !type.hasRequiredAttrs() && !seen.contains(type.name) && (current.type == null || edge.next.validEnd)) {
          active.add(WrappingStep(type.contentMatch, type, current));
          seen.add(type.name);
        }
      }
    }
    return null;
  }

  int get edgeCount => next.length;

  MatchEdge edge(int number) {
    if (number >= next.length) throw RangeError("There's no ${number}th edge in this content match");
    return next[number];
  }

  @override
  String toString() {
    final seen = <ContentMatch>[];
    void scan(ContentMatch match) {
      seen.add(match);
      for (final edge in match.next) {
        if (!seen.contains(edge.next)) scan(edge.next);
      }
    }

    scan(this);
    return [
      for (var index = 0; index < seen.length; index++)
        '$index${seen[index].validEnd ? '*' : ' '} ${[for (final edge in seen[index].next) '${edge.type.name}->${seen.indexOf(edge.next)}'].join(', ')}',
    ].join('\n');
  }

  static void checkForDeadEnds(ContentMatch match, TokenStream stream) {
    final work = <ContentMatch>[match];
    for (var index = 0; index < work.length; index++) {
      final state = work[index];
      var dead = !state.validEnd;
      final nodes = <String>[];
      for (final edge in state.next) {
        nodes.add(edge.type.name);
        if (dead && !(edge.type.isText || edge.type.hasRequiredAttrs())) dead = false;
        if (!work.contains(edge.next)) work.add(edge.next);
      }
      if (dead) {
        stream.error(
          'Only non-generatable nodes (${nodes.join(', ')}) in a required position (see https://prosemirror.net/docs/guide/#generatable)',
        );
      }
    }
  }
}

class WrappingStep {
  final ContentMatch match;
  final NodeType? type;
  final WrappingStep? via;

  WrappingStep(this.match, this.type, this.via);
}

class TokenStream {
  final String string;
  final Map<String, NodeType> nodeTypes;
  final List<String> tokens;
  bool? inline;
  int position = 0;

  TokenStream(this.string, this.nodeTypes) : tokens = tokenize(string);

  static final RegExp wordCharacter = RegExp(r'\w');
  static final RegExp whitespace = RegExp(r'\s');

  static List<String> tokenize(String string) {
    final result = <String>[];
    var index = 0;
    while (index < string.length) {
      final character = string[index];
      if (whitespace.hasMatch(character)) {
        index++;
        continue;
      }
      if (wordCharacter.hasMatch(character)) {
        var end = index + 1;
        while (end < string.length && wordCharacter.hasMatch(string[end])) {
          end++;
        }
        result.add(string.substring(index, end));
        index = end;
      } else {
        result.add(character);
        index++;
      }
    }
    return result;
  }

  String? get next => position < tokens.length ? tokens[position] : null;

  bool eat(String token) {
    if (next == token) {
      position++;
      return true;
    }
    return false;
  }

  ContentExpression checkInline(NodeType type) {
    if (inline == null) {
      inline = type.isInline;
    } else if (inline != type.isInline) {
      error('Mixing inline and block content');
    }
    return ContentExpression(ExpressionKind.name, value: type);
  }

  Never error(String message) {
    throw FormatException("$message (in content expression '$string')");
  }
}

enum ExpressionKind { choice, sequence, plus, star, optional, range, name }

class ContentExpression {
  final ExpressionKind kind;
  final List<ContentExpression> expressions;
  final ContentExpression? expression;
  final int minimum;
  final int maximum;
  final NodeType? value;

  ContentExpression(this.kind, {this.expressions = const [], this.expression, this.minimum = 0, this.maximum = 0, this.value});

  static ContentExpression parseExpression(TokenStream stream) {
    final expressions = <ContentExpression>[];
    do {
      expressions.add(parseSequence(stream));
    } while (stream.eat('|'));
    return expressions.length == 1 ? expressions[0] : ContentExpression(ExpressionKind.choice, expressions: expressions);
  }

  static ContentExpression parseSequence(TokenStream stream) {
    final expressions = <ContentExpression>[];
    do {
      expressions.add(parseSubscript(stream));
    } while (stream.next != null && stream.next != ')' && stream.next != '|');
    return expressions.length == 1 ? expressions[0] : ContentExpression(ExpressionKind.sequence, expressions: expressions);
  }

  static ContentExpression parseSubscript(TokenStream stream) {
    var expression = parseAtom(stream);
    for (;;) {
      if (stream.eat('+')) {
        expression = ContentExpression(ExpressionKind.plus, expression: expression);
      } else if (stream.eat('*')) {
        expression = ContentExpression(ExpressionKind.star, expression: expression);
      } else if (stream.eat('?')) {
        expression = ContentExpression(ExpressionKind.optional, expression: expression);
      } else if (stream.eat('{')) {
        expression = parseRange(stream, expression);
      } else {
        break;
      }
    }
    return expression;
  }

  static final RegExp nonDigit = RegExp(r'\D');
  static final RegExp nonWord = RegExp(r'\W');

  static int parseNumber(TokenStream stream) {
    final next = stream.next;
    if (next == null || nonDigit.hasMatch(next)) stream.error("Expected number, got '$next'");
    final result = int.parse(next);
    stream.position++;
    return result;
  }

  static ContentExpression parseRange(TokenStream stream, ContentExpression expression) {
    final minimum = parseNumber(stream);
    var maximum = minimum;
    if (stream.eat(',')) {
      if (stream.next != '}') {
        maximum = parseNumber(stream);
      } else {
        maximum = -1;
      }
    }
    if (!stream.eat('}')) stream.error('Unclosed braced range');
    return ContentExpression(ExpressionKind.range, minimum: minimum, maximum: maximum, expression: expression);
  }

  static List<NodeType> resolveName(TokenStream stream, String name) {
    final types = stream.nodeTypes;
    final type = types[name];
    if (type != null) return [type];
    final result = <NodeType>[];
    for (final candidate in types.values) {
      if (candidate.isInGroup(name)) result.add(candidate);
    }
    if (result.isEmpty) stream.error("No node type or group '$name' found");
    return result;
  }

  static ContentExpression parseAtom(TokenStream stream) {
    if (stream.eat('(')) {
      final expression = parseExpression(stream);
      if (!stream.eat(')')) stream.error('Missing closing paren');
      return expression;
    }
    final next = stream.next;
    if (next != null && !nonWord.hasMatch(next)) {
      final expressions = [
        for (final type in resolveName(stream, next)) stream.checkInline(type),
      ];
      stream.position++;
      return expressions.length == 1 ? expressions[0] : ContentExpression(ExpressionKind.choice, expressions: expressions);
    }
    stream.error("Unexpected token '$next'");
  }
}

class AutomatonEdge {
  final NodeType? term;
  int? to;

  AutomatonEdge(this.term, this.to);
}

class Automaton {
  static List<List<AutomatonEdge>> nfa(ContentExpression expression) {
    final states = <List<AutomatonEdge>>[[]];

    int node() {
      states.add([]);
      return states.length - 1;
    }

    AutomatonEdge edge(int from, [int? to, NodeType? term]) {
      final created = AutomatonEdge(term, to);
      states[from].add(created);
      return created;
    }

    void connect(List<AutomatonEdge> edges, int to) {
      for (final item in edges) {
        item.to = to;
      }
    }

    List<AutomatonEdge> compile(ContentExpression expression, int from) {
      switch (expression.kind) {
        case ExpressionKind.choice:
          return [for (final inner in expression.expressions) ...compile(inner, from)];
        case ExpressionKind.sequence:
          var current = from;
          for (var index = 0;; index++) {
            final next = compile(expression.expressions[index], current);
            if (index == expression.expressions.length - 1) return next;
            current = node();
            connect(next, current);
          }
        case ExpressionKind.star:
          final loop = node();
          edge(from, loop);
          connect(compile(expression.expression!, loop), loop);
          return [edge(loop)];
        case ExpressionKind.plus:
          final loop = node();
          connect(compile(expression.expression!, from), loop);
          connect(compile(expression.expression!, loop), loop);
          return [edge(loop)];
        case ExpressionKind.optional:
          return [edge(from), ...compile(expression.expression!, from)];
        case ExpressionKind.range:
          var current = from;
          for (var index = 0; index < expression.minimum; index++) {
            final next = node();
            connect(compile(expression.expression!, current), next);
            current = next;
          }
          if (expression.maximum == -1) {
            connect(compile(expression.expression!, current), current);
          } else {
            for (var index = expression.minimum; index < expression.maximum; index++) {
              final next = node();
              edge(current, next);
              connect(compile(expression.expression!, current), next);
              current = next;
            }
          }
          return [edge(current)];
        case ExpressionKind.name:
          return [edge(from, null, expression.value)];
      }
    }

    connect(compile(expression, 0), node());
    return states;
  }

  static List<int> nullFrom(List<List<AutomatonEdge>> states, int start) {
    final result = <int>[];
    void scan(int node) {
      final edges = states[node];
      if (edges.length == 1 && edges[0].term == null) {
        scan(edges[0].to!);
        return;
      }
      result.add(node);
      for (final edge in edges) {
        if (edge.term == null && !result.contains(edge.to)) scan(edge.to!);
      }
    }

    scan(start);
    result.sort((first, second) => second - first);
    return result;
  }

  static ContentMatch dfa(List<List<AutomatonEdge>> states) {
    final labeled = <String, ContentMatch>{};

    ContentMatch explore(List<int> stateSet) {
      final out = <MapEntry<NodeType, List<int>>>[];
      for (final node in stateSet) {
        for (final edge in states[node]) {
          final term = edge.term;
          if (term == null) continue;
          List<int>? set;
          for (final entry in out) {
            if (identical(entry.key, term)) set = entry.value;
          }
          for (final reachable in nullFrom(states, edge.to!)) {
            if (set == null) {
              set = <int>[];
              out.add(MapEntry(term, set));
            }
            if (!set.contains(reachable)) set.add(reachable);
          }
        }
      }
      final state = ContentMatch(stateSet.contains(states.length - 1));
      labeled[stateSet.join(',')] = state;
      for (final entry in out) {
        final sorted = entry.value..sort((first, second) => second - first);
        state.next.add(MatchEdge(entry.key, labeled[sorted.join(',')] ?? explore(sorted)));
      }
      return state;
    }

    return explore(nullFrom(states, 0));
  }
}
