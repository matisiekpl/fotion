import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/input/rules.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/state.dart';

import '../support/schema.dart';
import '../support/state.dart';

class RuleHarness {
  final Plugin<InputRuleUndoable?> plugin;
  final List<InputRule> rules;
  final TestView view;

  RuleHarness(this.rules, this.plugin, this.view);

  factory RuleHarness.create(Node document, List<InputRule> rules, {bool composing = false}) {
    final plugin = InputRules.plugin(rules);
    final state = StateTesting.stateFor(document, plugins: [plugin]);
    return RuleHarness(rules, plugin, TestView(state, composing: composing));
  }

  bool type(String text) {
    final selection = view.state.selection;
    final handled = plugin.props.handleTextInput!(view, selection.from, selection.to, text);
    if (!handled) view.dispatch(view.state.transaction.insertText(text, selection.from, selection.to));
    return handled;
  }

  Node get doc => view.state.doc;

  bool undo() => InputRules.undoInputRule(view.state, view.dispatch, view);
}

void main() {
  final blockquoteRule = InputRuleBuilders.wrappingInputRule(RegExp(r'^\s*>\s$'), schema.nodes['blockquote']!);
  final bulletRule = InputRuleBuilders.wrappingInputRule(RegExp(r'^\s*([-+*])\s$'), schema.nodes['bullet_list']!);
  final orderedRule = InputRuleBuilders.wrappingInputRule(
    RegExp(r'^(\d+)\.\s$'),
    schema.nodes['ordered_list']!,
    getAttrs: (RegExpMatch match) => <String, Object?>{'order': int.parse(match.group(1)!)},
    joinPredicate: (match, node) => node.childCount + (node.attrs['order'] as int) == int.parse(match.group(1)!),
  );
  final headingRule = InputRuleBuilders.textblockTypeInputRule(
    RegExp(r'^(#{1,3})\s$'),
    schema.nodes['heading']!,
    getAttrs: (RegExpMatch match) => <String, Object?>{'level': match.group(1)!.length},
  );
  final codeBlockRule = InputRuleBuilders.textblockTypeInputRule(RegExp(r'^```$'), schema.nodes['code_block']!);

  group('string rules', () {
    test('replaces an em dash', () {
      final harness = RuleHarness.create(doc(p('foo-<a>')), [InputRuleBuilders.emDash]);
      expect(harness.type('-'), isTrue);
      expect(harness.doc, equalsNode(doc(p('foo—'))));
      expect(harness.view.state.selection.head, 5);
    });

    test('replaces an ellipsis', () {
      final harness = RuleHarness.create(doc(p('wait..<a>')), [InputRuleBuilders.ellipsis]);
      harness.type('.');
      expect(harness.doc, equalsNode(doc(p('wait…'))));
    });

    test('does nothing when no rule matches', () {
      final harness = RuleHarness.create(doc(p('foo<a>')), [InputRuleBuilders.emDash]);
      expect(harness.type('-'), isFalse);
      expect(harness.doc, equalsNode(doc(p('foo-'))));
    });

    test('opens a double quote at the start of a textblock', () {
      final harness = RuleHarness.create(doc(p('<a>')), InputRuleBuilders.smartQuotes);
      harness.type('"');
      expect(harness.doc, equalsNode(doc(p('“'))));
    });

    test('opens a quote after whitespace keeping the whitespace', () {
      final harness = RuleHarness.create(doc(p('foo <a>')), InputRuleBuilders.smartQuotes);
      harness.type("'");
      expect(harness.doc, equalsNode(doc(p('foo ‘'))));
    });

    test('closes quotes after a word', () {
      final harness = RuleHarness.create(doc(p('foo<a>')), InputRuleBuilders.smartQuotes);
      harness.type('"');
      expect(harness.doc, equalsNode(doc(p('foo”'))));
      harness.type("'");
      expect(harness.doc, equalsNode(doc(p('foo”’'))));
    });

    test('keeps the text after the group', () {
      final rule = InputRuleBuilders.textInputRule(RegExp(r'(a)bc$'), 'X');
      final harness = RuleHarness.create(doc(p('zab<a>')), [rule]);
      harness.type('c');
      expect(harness.doc, equalsNode(doc(p('zXbc'))));
    });

    test('keeps the typed text before a group that starts inside the input', () {
      final rule = InputRule.text(RegExp(r'x(yz)$'), 'Q');
      final harness = RuleHarness.create(doc(p('<a>')), [rule]);
      harness.type('xyz');
      expect(harness.doc, equalsNode(doc(p('xQ'))));
    });

    test('treats leaf nodes as object replacement characters', () {
      final rule = InputRule.text(RegExp('￼!\$'), 'IMG');
      final harness = RuleHarness.create(doc(p('a', img(), '<a>')), [rule]);
      harness.type('!');
      expect(harness.doc, equalsNode(doc(p('aIMG'))));
    });

    test('replaces a selection range', () {
      final harness = RuleHarness.create(doc(p('a-<a>bc<b>')), [InputRuleBuilders.emDash]);
      harness.type('-');
      expect(harness.doc, equalsNode(doc(p('a—'))));
    });
  });

  group('wrapping rules', () {
    test('wraps in a blockquote', () {
      final harness = RuleHarness.create(doc(p('><a>')), [blockquoteRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(blockquote(p()))));
      expect(harness.view.state.selection.head, 2);
    });

    test('wraps in a bullet list', () {
      final harness = RuleHarness.create(doc(p('*<a>')), [bulletRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(ul(li(p())))));
    });

    test('keeps content after the cursor', () {
      final harness = RuleHarness.create(doc(p('-<a>foo')), [bulletRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(ul(li(p('foo'))))));
    });

    test('uses attributes from the match', () {
      final harness = RuleHarness.create(doc(p('3.<a>')), [orderedRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(ol({'order': 3}, li(p())))));
    });

    test('joins with a preceding list when the predicate allows', () {
      final harness = RuleHarness.create(doc(ol(li(p('a'))), p('2.<a>')), [orderedRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(ol(li(p('a')), li(p())))));
    });

    test('does not join when the predicate refuses', () {
      final harness = RuleHarness.create(doc(ol(li(p('a'))), p('5.<a>')), [orderedRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(ol(li(p('a'))), ol({'order': 5}, li(p())))));
    });

    test('joins bullet lists without a predicate', () {
      final harness = RuleHarness.create(doc(ul(li(p('a'))), p('*<a>')), [bulletRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(ul(li(p('a')), li(p())))));
    });
  });

  group('textblock type rules', () {
    test('creates a heading with a level', () {
      final harness = RuleHarness.create(doc(p('##<a>')), [headingRule]);
      harness.type(' ');
      expect(harness.doc, equalsNode(doc(h2())));
    });

    test('creates a code block', () {
      final harness = RuleHarness.create(doc(p('``<a>')), [codeBlockRule]);
      harness.type('`');
      expect(harness.doc, equalsNode(doc(pre())));
    });

    test('refuses when the parent does not allow the type', () {
      final rule = InputRuleBuilders.textblockTypeInputRule(RegExp(r'^```$'), schema.nodes['code_block']!);
      final custom = Schema(SchemaSpec(
        nodes: {
          'doc': const NodeSpec(content: 'paragraph+'),
          'paragraph': const NodeSpec(content: 'text*'),
          'code_block': const NodeSpec(content: 'text*', code: true),
          'text': const NodeSpec(),
        },
      ));
      final document = custom.node('doc', null, [custom.node('paragraph', null, [custom.text('``')])]);
      final customRule = InputRuleBuilders.textblockTypeInputRule(RegExp(r'^```$'), custom.nodes['code_block']!);
      final plugin = InputRules.plugin([customRule]);
      final view = TestView(EditorState.create(EditorStateConfig(
        doc: document,
        selection: TextSelection.create(document, 3),
        plugins: [plugin],
      )));
      expect(plugin.props.handleTextInput!(view, 3, 3, '`'), isFalse);
      expect(rule.undoable, isTrue);
    });
  });

  group('code handling', () {
    test('skips rules inside code blocks by default', () {
      final harness = RuleHarness.create(doc(pre('a-<a>')), [InputRuleBuilders.emDash]);
      expect(harness.type('-'), isFalse);
      expect(harness.doc, equalsNode(doc(pre('a--'))));
    });

    test('runs rules allowed in code', () {
      final rule = InputRule.text(RegExp(r'--$'), '—', inCode: InputRuleCodeMode.allowed);
      final harness = RuleHarness.create(doc(pre('a-<a>')), [rule]);
      expect(harness.type('-'), isTrue);
      expect(harness.doc, equalsNode(doc(pre('a—'))));
    });

    test('runs code-only rules only in code', () {
      final rule = InputRule.text(RegExp(r'--$'), '—', inCode: InputRuleCodeMode.only);
      final paragraphHarness = RuleHarness.create(doc(p('a-<a>')), [rule]);
      expect(paragraphHarness.type('-'), isFalse);
      final codeHarness = RuleHarness.create(doc(pre('a-<a>')), [rule]);
      expect(codeHarness.type('-'), isTrue);
    });

    test('skips rules with inCodeMark false inside code marks', () {
      final harness = RuleHarness.create(doc(p(code('a-<a>'))), [InputRuleBuilders.emDash]);
      expect(harness.type('-'), isFalse);
      expect(harness.doc, equalsNode(doc(p(code('a--')))));
    });

    test('runs default rules inside code marks', () {
      final rule = InputRule.text(RegExp(r'--$'), '—');
      final harness = RuleHarness.create(doc(p(code('a-<a>'))), [rule]);
      expect(harness.type('-'), isTrue);
      expect(harness.doc, equalsNode(doc(p(code('a—')))));
    });

    test('skips inCodeMark false rules when the matched range has code marks', () {
      final harness = RuleHarness.create(doc(p(code('a-'), '<a>')), [InputRuleBuilders.emDash]);
      harness.view.dispatch(harness.view.state.transaction.setStoredMarks([]));
      expect(harness.type('-'), isFalse);
    });
  });

  group('undoInputRule', () {
    test('restores the typed text', () {
      final harness = RuleHarness.create(doc(p('foo-<a>')), [InputRuleBuilders.emDash]);
      harness.type('-');
      expect(harness.undo(), isTrue);
      expect(harness.doc, equalsNode(doc(p('foo--'))));
    });

    test('undoes a wrapping rule', () {
      final harness = RuleHarness.create(doc(p('*<a>')), [bulletRule]);
      harness.type(' ');
      expect(harness.undo(), isTrue);
      expect(harness.doc, equalsNode(doc(p('* '))));
    });

    test('is not available after another change', () {
      final harness = RuleHarness.create(doc(p('foo-<a>')), [InputRuleBuilders.emDash]);
      harness.type('-');
      harness.view.dispatch(harness.view.state.transaction.insertText('x'));
      expect(harness.undo(), isFalse);
    });

    test('is not available for non-undoable rules', () {
      final rule = InputRule.text(RegExp(r'--$'), '—', undoable: false);
      final harness = RuleHarness.create(doc(p('foo-<a>')), [rule]);
      harness.type('-');
      expect(harness.undo(), isFalse);
    });

    test('keeps state through meta-free selection-less transactions', () {
      final harness = RuleHarness.create(doc(p('foo-<a>')), [InputRuleBuilders.emDash]);
      harness.type('-');
      harness.view.dispatch(harness.view.state.transaction.setMeta('unrelated', true));
      expect(harness.plugin.getState(harness.view.state), isNotNull);
      expect(InputRules.undoInputRule(harness.view.state, null, null), isTrue);
    });
  });

  group('runner', () {
    test('does not run while composing', () {
      final harness = RuleHarness.create(doc(p('foo-<a>')), [InputRuleBuilders.emDash], composing: true);
      expect(harness.plugin.props.handleTextInput!(harness.view, 5, 5, '-'), isFalse);
    });

    test('runs rules on composition end', () {
      final harness = RuleHarness.create(doc(p('foo--<a>')), [InputRuleBuilders.emDash]);
      expect(InputRules.runOnCompositionEnd(harness.view, harness.rules, harness.plugin), isTrue);
      expect(harness.doc, equalsNode(doc(p('foo—'))));
    });

    test('falls through to the next rule when a handler returns null', () {
      final failing = InputRule(RegExp(r'--$'), (state, match, start, end, text) => null);
      final harness = RuleHarness.create(doc(p('foo-<a>')), [failing, InputRuleBuilders.emDash]);
      expect(harness.type('-'), isTrue);
      expect(harness.doc, equalsNode(doc(p('foo—'))));
    });

    test('looks back at most maxMatch characters', () {
      final long = 'x' * 600;
      final reachable = InputRule.text(RegExp('^x{${InputRules.maxMatch}}y\$'), 'Z');
      final harness = RuleHarness.create(doc(p('$long<a>')), [reachable]);
      expect(harness.type('y'), isTrue);
      expect(harness.doc, equalsNode(doc(p('${'x' * 100}Z'))));

      final unreachable = InputRule.text(RegExp('^x{${InputRules.maxMatch + 1}}y\$'), 'Z');
      final second = RuleHarness.create(doc(p('$long<a>')), [unreachable]);
      expect(second.type('y'), isFalse);
    });

    test('marks the plugin as an input rules plugin', () {
      expect(InputRules.plugin(const []).spec.extra['isInputRules'], isTrue);
    });
  });
}
