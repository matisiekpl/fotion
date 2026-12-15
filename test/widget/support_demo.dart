import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';
import 'package:fotion/src/menus/input.dart';
import 'package:fotion/src/state/state.dart' as pm;
import 'package:fotion/src/view/editor_view.dart';

import 'support.dart';

class DemoContent {
  static Map<String, Object?> text(String value, [List<Map<String, Object?>>? marks]) => {'type': 'text', 'text': value, 'marks': ?marks};

  static Map<String, Object?> paragraph(List<Map<String, Object?>> content) => {'type': 'paragraph', if (content.isNotEmpty) 'content': content};

  static Map<String, Object?> item(String type, String value, {bool? checked, List<Map<String, Object?>> nested = const []}) => {
        'type': type,
        if (checked != null) 'attrs': {'checked': checked},
        'content': [
          paragraph([text(value)]),
          ...nested,
        ],
      };

  static Map<String, Object?> initial() => {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [text('Weekly sync')],
          },
          paragraph([
            text('Type '),
            text('/', [{'type': 'code'}]),
            text(' for blocks, '),
            text('@', [{'type': 'code'}]),
            text(' for people. Select text for '),
            text('formatting', [{'type': 'bold'}]),
            text(', '),
            text('colors', [
              {
                'type': 'textColor',
                'attrs': {'color': 'red'},
              },
            ]),
            text(' and '),
            text('highlights', [
              {
                'type': 'highlight',
                'attrs': {'color': 'yellow'},
              },
            ]),
            text('.'),
          ]),
          {
            'type': 'callout',
            'attrs': {'icon': '💡', 'color': 'blue'},
            'content': [
              paragraph([text('Drag blocks with the handle or press Alt+Shift+↑/↓.')]),
            ],
          },
          paragraph([
            text('Owner: '),
            {
              'type': 'person',
              'attrs': {'personId': 'ada', 'name': 'Ada Lovelace', 'status': 'suggested'},
            },
            text(' '),
          ]),
          {
            'type': 'taskList',
            'content': [item('taskItem', 'Draft agenda', checked: true), item('taskItem', 'Book a room', checked: false)],
          },
          {
            'type': 'bulletList',
            'content': [
              item('listItem', 'Design'),
              item('listItem', 'Engineering', nested: [
                {
                  'type': 'bulletList',
                  'content': [item('listItem', 'Frontend')],
                },
              ]),
            ],
          },
          {
            'type': 'details',
            'content': [
              {
                'type': 'detailsSummary',
                'content': [text('Decisions')],
              },
              {
                'type': 'detailsContent',
                'content': [
                  paragraph([text('Ship the beta on Friday.')]),
                ],
              },
            ],
          },
          {
            'type': 'speakerLine',
            'attrs': {'role': 'guest'},
            'content': [text('Can we move the review to Tuesday?')],
          },
          {'type': 'paragraph'},
        ],
      };

  static const List<MentionItem> people = [
    MentionItem(id: 'ada', label: 'Ada Lovelace', detail: 'Engineering', group: 'People'),
    MentionItem(id: 'alan', label: 'Alan Turing', detail: 'Research', group: 'People'),
    MentionItem(id: 'grace', label: 'Grace Hopper', detail: 'Platform', group: 'People'),
    MentionItem(id: 'margaret', label: 'Margaret Hamilton', detail: 'Quality', group: 'People'),
    MentionItem(id: 'design', label: 'Design team', detail: '6 members', group: 'Teams'),
  ];
}

class DemoPersonChip extends StatelessWidget {
  final String name;
  final String status;

  const DemoPersonChip({super.key, required this.name, required this.status});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: status == 'confirmed' ? const Color(0xFFE7F3F8) : const Color(0xFFF1F1EF), borderRadius: BorderRadius.circular(10)),
      child: Text(name),
    );
  }
}

class DemoSpeakerRole extends StatelessWidget {
  final String role;

  const DemoSpeakerRole({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: const Color(0xFFF1F1EF), borderRadius: BorderRadius.circular(10)),
      child: Text(role, style: const TextStyle(fontSize: 12)),
    );
  }
}

class DemoUploadBox extends StatefulWidget {
  final FotionBlockController block;

  const DemoUploadBox({super.key, required this.block});

  @override
  DemoUploadBoxState createState() => DemoUploadBoxState();
}

class DemoUploadBoxState extends State<DemoUploadBox> {
  FotionUploadTask? task;
  bool failed = false;

  void receive(UploadFile file) {
    final upload = widget.block.upload(file, UploadKind.file);
    upload.progress.addListener(() {
      if (mounted) setState(() {});
    });
    setState(() => task = upload);
    upload.future.then(
      (result) => widget.block.replaceWith({
        'type': 'file',
        'attrs': {'src': result.src, 'name': result.name ?? file.name, 'size': file.size, 'mimeType': file.mimeType},
      }),
      onError: (Object error) {
        if (mounted) setState(() => failed = true);
        return false;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = task;
    final label = failed ? 'Upload failed' : (current == null ? 'Drop a file here or click to choose' : 'Uploading… ${(current.progress.value * 100).round()}%');
    return PointerTap(
      key: const ValueKey('upload-box-input'),
      onTap: () async {
        final files = await DemoFiles.pick(UploadKind.file);
        if (files.isNotEmpty) receive(files.first);
      },
      child: Container(height: 48, alignment: Alignment.center, color: const Color(0xFFF7F6F3), child: Text(label)),
    );
  }
}

class DemoFiles {
  static final List<UploadFile> queue = [];

  static Future<List<UploadFile>> pick(UploadKind kind) async => queue.isEmpty ? const [] : [queue.removeAt(0)];
}

class DemoBlocks {
  static const List<String> roles = ['host', 'guest', 'note'];

  static final FotionBlock speaker = FotionBlock(
    name: 'speakerLine',
    content: BlockContent.inline,
    attrs: const {'role': BlockAttribute('host')},
    htmlTag: 'p',
    slash: const BlockSlash(
      title: LocalizedText.translated({'en': 'Speaker line', 'pl': 'Wypowiedź'}),
      description: LocalizedText.translated({'en': 'Line with a speaker role.', 'pl': 'Linia z rolą mówiącego.'}),
      icon: FotionIcons.quote,
      keywords: ['speaker', 'transcript', 'wypowiedz', 'rozmowa'],
    ),
    markdownSerialize: (node, helpers) => '**${node.attrs['role']}:** ${helpers.renderChildren(node)}',
    widgetBuilder: (context, block) {
      final role = '${block.attrs['role']}';
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: PointerTap(
            key: const ValueKey('demo-role'),
            onTap: () => block.update({'role': roles[(roles.indexOf(role) + 1) % roles.length]}),
            child: DemoSpeakerRole(role: role),
          ),
        ),
        const SizedBox(width: 8),
        const Expanded(child: FotionBlockContent()),
      ]);
    },
  );

  static final FotionBlock person = FotionBlock(
    name: 'person',
    kind: BlockKind.inline,
    attrs: const {
      'personId': BlockAttribute(null, type: BlockAttributeType.string),
      'name': BlockAttribute(''),
      'status': BlockAttribute('suggested'),
      'role': BlockAttribute('Owner'),
      'due': BlockAttribute(null, type: BlockAttributeType.string),
    },
    renderText: (attributes) => '@${attributes['name']}',
    widgetBuilder: (context, block) => PointerTap(
      key: const ValueKey('person'),
      onTap: block.popover.toggle,
      child: DemoPersonChip(name: '${block.attrs['name']}', status: '${block.attrs['status']}'),
    ),
  );

  static final FotionBlock uploadBox = FotionBlock(
    name: 'uploadBox',
    slash: const BlockSlash(
      title: LocalizedText.translated({'en': 'Upload box', 'pl': 'Pole przesyłania'}),
      description: LocalizedText.translated({'en': 'Dropzone block that turns into a file.', 'pl': 'Blok do upuszczenia pliku.'}),
      icon: FotionIcons.paperclip,
      keywords: ['dropzone', 'upload', 'przeslij'],
    ),
    menu: [
      BlockMenuAction(
        id: 'toParagraph',
        label: const LocalizedText.translated({'en': 'Replace with text', 'pl': 'Zamień na tekst'}),
        run: (context) => context.editor.chain().focus().insertContentAt((from: context.position, to: context.position + context.node.nodeSize), {'type': 'paragraph'}).run(),
      ),
    ],
    widgetBuilder: (context, block) => DemoUploadBox(block: block),
  );

  static List<FotionBlock> get all => [speaker, person, uploadBox];

  static FotionExtension get mention => Mentions.create(MentionOptions(
        name: 'person',
        char: '@',
        allowSpaces: true,
        items: (query, token) async {
          await Future<void>.delayed(const Duration(milliseconds: 80));
          final normalized = query.toLowerCase();
          return DemoContent.people.where((item) => item.label.toLowerCase().contains(normalized)).take(8).toList();
        },
        node: 'person',
        attributes: (item) => {'personId': item.id, 'name': item.label, 'status': 'suggested'},
        placeholder: 'Person or team',
      ));

  static Future<UploadResult> upload(UploadFile file, UploadContext context) {
    final completer = Completer<UploadResult>();
    var progress = 0.0;
    late final Timer timer;
    timer = Timer.periodic(const Duration(milliseconds: 120), (tick) {
      progress += 0.2;
      context.onProgress(progress);
      if (progress >= 0.999) {
        timer.cancel();
        if (file.name.contains('fail')) {
          completer.completeError(StateError('Simulated failure'));
        } else {
          completer.complete(UploadResult(src: 'blob:${file.name}', name: file.name, size: file.size, mimeType: file.mimeType));
        }
      }
    });
    context.signal.onCancel(() {
      timer.cancel();
      if (!completer.isCompleted) completer.completeError(StateError('aborted'));
    });
    return completer.future;
  }
}

class DemoPersonPopover extends StatefulWidget {
  final FotionNodePopover popover;

  const DemoPersonPopover({super.key, required this.popover});

  static const List<String> roles = ['Owner', 'Reviewer', 'Contributor', 'Observer'];

  @override
  DemoPersonPopoverState createState() => DemoPersonPopoverState();
}

class DemoPersonPopoverState extends State<DemoPersonPopover> {
  final TextEditingController search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final popover = widget.popover;
    final attrs = popover.attrs;
    final suggested = attrs['status'] == 'suggested';
    final query = search.text.toLowerCase();
    final matches = [
      for (final person in DemoContent.people)
        if (person.group == 'People' && person.id != attrs['personId'] && query.isNotEmpty && person.label.toLowerCase().contains(query)) person,
    ];
    return Container(
      key: const ValueKey('person-popover'),
      width: 280,
      height: 300,
      padding: const EdgeInsets.all(12),
      color: const Color(0xFFFFFFFF),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${attrs['name']}'),
        Text(suggested ? 'Suggested' : 'Confirmed', key: const ValueKey('person-status')),
        Wrap(children: [
          for (final role in DemoPersonPopover.roles)
            PointerTap(key: ValueKey('person-role-$role'), onTap: () => popover.update({'role': role}), child: Padding(padding: const EdgeInsets.all(4), child: Text(role))),
        ]),
        MenuInput(key: const ValueKey('person-search'), controller: search, placeholder: 'Reassign to…', onChanged: (value) => setState(() {})),
        for (final person in matches)
          PointerTap(
            key: ValueKey('person-option-${person.id}'),
            onTap: () {
              popover.update({'personId': person.id, 'name': person.label, 'status': 'suggested'});
              search.clear();
              setState(() {});
            },
            child: Text(person.label),
          ),
        if (suggested)
          PointerTap(
            key: const ValueKey('person-confirm'),
            onTap: () {
              popover.update({'status': 'confirmed'});
              popover.close();
            },
            child: const Text('Confirm'),
          )
        else
          PointerTap(key: const ValueKey('person-unconfirm'), onTap: () => popover.update({'status': 'suggested'}), child: const Text('Mark as suggested')),
        PointerTap(key: const ValueKey('person-remove'), onTap: popover.remove, child: const Text('Remove')),
      ]),
    );
  }
}

class DemoState {
  Map<String, Object?> json = const {};
  String markdown = '';
  final List<String> uploadErrors = [];
  final MemoryPreferences preferences = MemoryPreferences();
}

class DemoHarness extends EditorHarness {
  final DemoState demo;

  DemoHarness(super.tester, super.widget, this.demo);

  static Future<String> emoji(String locale) async => File('assets/emoji/${locale == 'pl' ? 'pl' : 'en'}.json').readAsStringSync();

  static FotionServices services(DemoState demo) => FotionServices(
        launcher: FotionTester.launch,
        imageProvider: FotionTester.image,
        clipboardReader: FotionTester.readClipboard,
        clipboardWriter: FotionTester.writeClipboard,
        filePicker: DemoFiles.pick,
        emojiLoader: emoji,
        preferences: demo.preferences,
      );

  static FotionEditor build(
    DemoState demo, {
    Map<String, Object?>? value,
    FotionLocale locale = FotionLocale.en,
    bool editable = true,
    bool withTitle = true,
    CollaborationOptions? collaboration,
    List<String> lockedNodes = const [],
  }) {
    return FotionEditor(
      lockedNodes: lockedNodes,
      value: value ?? (collaboration == null ? DemoContent.initial() : null),
      withTitle: withTitle,
      locale: locale,
      editable: editable,
      blocks: DemoBlocks.all,
      extensions: [DemoBlocks.mention],
      upload: DemoBlocks.upload,
      collaboration: collaboration,
      services: services(demo),
      today: FotionTester.today,
      onChanged: (json) => demo.json = json,
      onMarkdownChanged: (markdown) => demo.markdown = markdown,
      onUploadError: (error) => demo.uploadErrors.insert(0, '${error.file.name}: ${error.reason.name}'),
      nodePopoverBuilder: (context, popover) => popover.type == 'person' ? DemoPersonPopover(popover: popover) : const SizedBox.shrink(),
    );
  }

  List<Map<String, Object?>> get blocks => [for (final block in (controller.getJson()['content'] as List)) (block as Map).cast<String, Object?>()];

  List<String> get topLevelTypes => [for (final block in blocks) '${block['type']}'];

  Future<void> clickEndOf(String text) async {
    final block = textBlockContaining(text);
    await tapText(text, offset: block.node.textBetween(0, block.node.content.size, null, '￼').length - block.node.textBetween(0, block.node.content.size, null, '￼').indexOf(text));
  }

  Future<void> newLineAfter(String text) async {
    await clickEndOf(text);
    await pressKey(LogicalKeyboardKey.enter);
  }

  Future<void> selectText(String text) async {
    await focus();
    final from = positionOf(text, 0);
    editor.dispatch(editor.state.transaction.setSelection(pm.TextSelection.create(editor.state.doc, from, from + text.length)));
    await tester.pump();
    await tester.pump();
  }

  Future<void> hoverBlock(String text) async {
    final block = textBlockContaining(text);
    final gesture = await hover(block.localToGlobal(Offset(30, block.size.height / 2)));
    addTearDown(gesture.removePointer);
    await tester.pump();
  }

  Future<void> tapKey(Key key) async {
    await click(tester.getCenter(find.byKey(key)));
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle([Duration duration = const Duration(milliseconds: 100)]) async {
    await tester.pump(duration);
    await tester.pump();
    await tester.pump();
  }

  Future<void> insertMedia(String command, UploadFile file) async {
    await typeText('/$command');
    await settle();
    await pressKey(LogicalKeyboardKey.enter);
    await settle();
    DemoFiles.queue.add(file);
    await tapKey(FotionKeys.mediaChoose);
    await settle();
  }

  Rect rectOf(Finder finder) => tester.getRect(finder);
}

Future<DemoHarness> pumpDemo(WidgetTester tester, {Size surface = const Size(1280, 2400), FotionLocale locale = FotionLocale.en, bool editable = true, EdgeInsets viewInsets = EdgeInsets.zero, EdgeInsets padding = EdgeInsets.zero, List<String> lockedNodes = const [], bool insetsRemoved = false, ScrollViewKeyboardDismissBehavior keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual}) async {
  final demo = DemoState();
  final harness = await pumpEditor(tester, widget: DemoHarness.build(demo, locale: locale, editable: editable, lockedNodes: lockedNodes), surface: surface, viewInsets: viewInsets, padding: padding, insetsRemoved: insetsRemoved, keyboardDismissBehavior: keyboardDismissBehavior);
  await tester.pump();
  return DemoHarness(tester, harness.widget, demo);
}

void demoTest(String description, Future<void> Function(WidgetTester tester) body, {TargetPlatform platform = TargetPlatform.macOS}) {
  testWidgets(description, (tester) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

class DemoView {
  static EditorViewState of(WidgetTester tester) => tester.state<EditorViewState>(find.byType(EditorView).first);
}

class DemoFields {
  static const List<(String, String, InlineAllow)> fields = [
    ('note', 'Note', InlineAllow(mentionGroups: [], dates: false)),
    ('owner', 'Owner', InlineAllow(text: false, mentionGroups: ['People'], dates: false)),
    ('due', 'Due', InlineAllow(text: false, mentionGroups: [], dates: true)),
    ('reviewers', 'Reviewers', InlineAllow()),
  ];

  final DemoState demo = DemoState();
  String submitted = '';
  final Map<String, Map<String, Object?>> values = {};

  static Map<String, Object?> visit() => {
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 1},
            'content': [DemoContent.text('Visit')],
          },
          {'type': 'paragraph'},
        ],
      };

  Widget row(String id, String label, InlineAllow allow) {
    return Padding(
      key: ValueKey('field-$id'),
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 160, child: Text(label)),
        Expanded(
          child: FotionInline(
            placeholder: 'Empty',
            allow: allow,
            blocks: DemoBlocks.all,
            extensions: [DemoBlocks.mention],
            services: DemoHarness.services(demo),
            today: FotionTester.today,
            onChanged: (json) => values[id] = json,
            onSubmit: (json) {
              final content = (json['content'] as List).first as Map;
              submitted = '$label: ${(content['content'] as List?)?.length ?? 0} nodes';
            },
          ),
        ),
      ]),
    );
  }

  FotionEditor editor() => FotionEditor(
        value: visit(),
        withTitle: true,
        blocks: DemoBlocks.all,
        extensions: [DemoBlocks.mention],
        services: DemoHarness.services(demo),
        today: FotionTester.today,
        onChanged: (json) => demo.json = json,
        headerBuilder: (context, controller) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (id, label, allow) in fields) row(id, label, allow),
        ]),
      );
}

class FieldHarness extends EditorHarness {
  final String id;

  FieldHarness(super.tester, super.widget, this.id);

  Finder get field => find.byKey(ValueKey('field-$id'));

  @override
  FotionController get controller => tester.state<FotionInlineState>(find.descendant(of: field, matching: find.byType(FotionInline))).controller;

  @override
  EditorViewState get view => tester.state<EditorViewState>(find.descendant(of: field, matching: find.byType(EditorView)));

  String get text => editor.state.doc.textContent;

  Future<void> tapField() async {
    final rect = tester.getRect(find.descendant(of: field, matching: find.byType(EditorView)));
    await click(rect.centerLeft + const Offset(20, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }
}

Future<(DemoFields, EditorHarness)> pumpFields(WidgetTester tester, {Size surface = const Size(1280, 1600)}) async {
  final fields = DemoFields();
  final harness = await pumpEditor(tester, widget: fields.editor(), surface: surface);
  await tester.pump();
  return (fields, harness);
}
