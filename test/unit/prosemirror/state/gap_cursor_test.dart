import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/src/model/model.dart';
import 'package:fotion/src/state/gap_cursor.dart';
import 'package:fotion/src/state/state.dart';
import 'package:fotion/src/transform/transform.dart';

import '../support/state.dart';

void main() {
  final schema = Schema(const SchemaSpec(nodes: {
    'doc': NodeSpec(content: 'block+'),
    'text': NodeSpec(group: 'inline'),
    'paragraph': NodeSpec(group: 'block', content: 'inline*'),
    'section': NodeSpec(group: 'block', content: 'block+'),
    'maybe_section': NodeSpec(group: 'block', content: 'block*'),
    'atom_block': NodeSpec(group: 'block', atom: true, selectable: true),
    'hidden_block': NodeSpec(group: 'block', atom: true, selectable: false),
  }));

  Node docWith(List<Node> content) => schema.node('doc', null, content);
  Node atom() => schema.node('atom_block');

  group('GapCursor.valid', () {
    test('allows a gap cursor at the start and end of a document when adjacent to an atom block', () {
      final document = docWith([atom()]);
      expect(GapCursor.valid(document.resolve(0)), isTrue);
      expect(GapCursor.valid(document.resolve(document.content.size)), isTrue);
    });

    test('disallows a gap cursor at the start and end of a document when adjacent to a textblock', () {
      final document = docWith([schema.node('paragraph', null, schema.text('hi'))]);
      expect(GapCursor.valid(document.resolve(0)), isFalse);
      expect(GapCursor.valid(document.resolve(document.content.size)), isFalse);
    });

    test('allows a gap cursor at the start and end of a block when adjacent to an atom block', () {
      final section = schema.node('section', null, [atom()]);
      final document = docWith([section]);
      final sectionStart = document.resolve(1);
      final sectionEnd = document.resolve(1 + section.content.size);
      expect(sectionStart.parent.type.name, 'section');
      expect(sectionEnd.parent.type.name, 'section');
      expect(GapCursor.valid(sectionStart), isTrue);
      expect(GapCursor.valid(sectionEnd), isTrue);
    });

    test('allows a gap cursor in an empty block', () {
      final section = schema.node('maybe_section');
      final document = docWith([section]);
      final maybeSectionStart = document.resolve(1);
      final maybeSectionEnd = document.resolve(1 + section.content.size);
      expect(maybeSectionStart.parent.type.name, 'maybe_section');
      expect(maybeSectionEnd.parent.type.name, 'maybe_section');
      expect(GapCursor.valid(maybeSectionStart), isTrue);
      expect(GapCursor.valid(maybeSectionEnd), isTrue);
    });

    test('respects allowGapCursor overrides', () {
      final custom = Schema(const SchemaSpec(nodes: {
        'doc': NodeSpec(content: 'block+'),
        'text': NodeSpec(group: 'inline'),
        'paragraph': NodeSpec(group: 'block', content: 'inline*'),
        'locked': NodeSpec(group: 'block', content: 'block+', allowGapCursor: false),
        'atom_block': NodeSpec(group: 'block', atom: true),
      }));
      final document = custom.node('doc', null, [
        custom.node('locked', null, [custom.node('atom_block')]),
      ]);
      expect(GapCursor.valid(document.resolve(1)), isFalse);
      expect(GapCursor.valid(document.resolve(0)), isTrue);
    });
  });

  group('findGapCursorFrom', () {
    test('finds a gap between atoms', () {
      final document = docWith([atom(), atom()]);
      expect(GapCursor.findGapCursorFrom(document.resolve(1), 1)!.pos, 1);
      expect(GapCursor.findGapCursorFrom(document.resolve(1), 1, true), isNull);
    });

    test('skips unselectable atoms', () {
      final document = docWith([atom(), schema.node('hidden_block'), atom()]);
      expect(GapCursor.findGapCursorFrom(document.resolve(1), 1, true)!.pos, 2);
      expect(GapCursor.findGapCursorFrom(document.resolve(2), -1, true)!.pos, 1);
    });

    test('descends into nodes', () {
      final document = docWith([atom(), schema.node('section', null, [atom()])]);
      expect(GapCursor.findGapCursorFrom(document.resolve(1), 1, true)!.pos, 2);
    });

    test('does not place a gap next to a textblock', () {
      final document = docWith([schema.node('paragraph', null, schema.text('a')), schema.node('section', null, [atom()])]);
      expect(GapCursor.findGapCursorFrom(document.resolve(3), 1), isNull);
    });
  });

  group('selection behaviour', () {
    test('serializes and deserializes', () {
      GapCursor.register();
      GapCursor.register();
      final document = docWith([atom(), atom()]);
      final cursor = GapCursor(document.resolve(1));
      expect(cursor.toJson(), {'type': 'gapcursor', 'pos': 1});
      final restored = Selection.fromJson(document, cursor.toJson());
      expect(restored, isA<GapCursor>());
      expect(restored.eq(cursor), isTrue);
      expect(cursor.visible, isFalse);
      expect(cursor.content().size, 0);
    });

    test('maps through changes', () {
      final document = docWith([atom(), atom()]);
      final cursor = GapCursor(document.resolve(1));
      final transform = Transform(document).insert(0, atom());
      final mapped = cursor.map(transform.doc, transform.mapping);
      expect(mapped, isA<GapCursor>());
      expect(mapped.head, 2);
      final bookmark = cursor.getBookmark().map(transform.mapping).resolve(transform.doc);
      expect(bookmark, isA<GapCursor>());
      expect(bookmark.head, 2);
    });

    test('falls back to a nearby selection when the gap disappears', () {
      final document = docWith([atom(), atom()]);
      final cursor = GapCursor(document.resolve(1));
      final transform = Transform(document).insert(1, schema.node('paragraph'));
      final mapped = cursor.map(transform.doc, transform.mapping);
      expect(mapped, isNot(isA<GapCursor>()));
    });
  });

  group('plugin', () {
    EditorState stateWith(Node document, Selection selection) {
      return EditorState.create(EditorStateConfig(doc: document, selection: selection, plugins: [GapCursorPlugin.plugin()]));
    }

    test('moves from a node selection to a gap with the arrow keys', () {
      final document = docWith([atom(), atom()]);
      final view = TestView(stateWith(document, NodeSelection.create(document, 0)));
      final plugin = view.state.plugins.first;
      expect(plugin.props.handleKeyDown!(view, const EditorKeyEvent('ArrowRight')), isTrue);
      expect(view.state.selection, isA<GapCursor>());
      expect(view.state.selection.head, 1);
      expect(plugin.props.handleKeyDown!(view, const EditorKeyEvent('ArrowRight')), isFalse);
    });

    test('moves out of a textblock at its end', () {
      final document = docWith([schema.node('paragraph', null, schema.text('hi')), schema.node('hidden_block'), atom()]);
      final view = TestView(stateWith(document, TextSelection.create(document, 3)));
      expect(GapCursorPlugin.arrow('vert', 1)(view.state, view.dispatch, view), isTrue);
      expect(view.state.selection, isA<GapCursor>());
      expect(view.state.selection.head, 5);
    });

    test('does not move out of a textblock when not at its end', () {
      final document = docWith([schema.node('paragraph', null, schema.text('hi')), atom()]);
      final view = TestView(stateWith(document, TextSelection.create(document, 2)));
      expect(GapCursorPlugin.arrow('horiz', 1)(view.state, view.dispatch, view), isFalse);
    });

    test('ignores modified arrow keys', () {
      final document = docWith([atom(), atom()]);
      final view = TestView(stateWith(document, NodeSelection.create(document, 0)));
      final plugin = view.state.plugins.first;
      expect(plugin.props.handleKeyDown!(view, const EditorKeyEvent('ArrowRight', shiftKey: true)), isFalse);
    });

    test('places a gap cursor on click', () {
      final document = docWith([atom(), atom()]);
      final view = TestView(stateWith(document, NodeSelection.create(document, 0)));
      final plugin = view.state.plugins.first;
      expect(plugin.props.handleClick!(view, 1), isTrue);
      expect(view.state.selection, isA<GapCursor>());
      expect(plugin.props.decorations!(view.state), 1);
      view.editable = false;
      expect(plugin.props.handleClick!(view, 1), isFalse);
    });

    test('creates a gap cursor between equal positions', () {
      final document = docWith([atom(), atom()]);
      final view = TestView(stateWith(document, NodeSelection.create(document, 0)));
      final plugin = view.state.plugins.first;
      final created = plugin.props.createSelectionBetween!(view, document.resolve(1), document.resolve(1));
      expect(created, isA<GapCursor>());
      expect(plugin.props.createSelectionBetween!(view, document.resolve(0), document.resolve(1)), isNull);
    });

    test('inserts an inline context for composition', () {
      final document = docWith([atom(), atom()]);
      final view = TestView(stateWith(document, GapCursor(document.resolve(1))));
      expect(GapCursorPlugin.insertCompositionContext(view), isFalse);
      expect(view.state.doc.eq(docWith([atom(), schema.node('paragraph'), atom()])), isTrue);
      expect(view.state.selection, isA<TextSelection>());
      expect(view.state.selection.head, 2);
    });
  });
}
