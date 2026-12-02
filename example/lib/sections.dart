import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

import 'blocks/person.dart';
import 'blocks/speaker.dart';
import 'blocks/upload_box.dart';
import 'content.dart';
import 'people.dart';
import 'person_popover.dart';
import 'settings.dart';
import 'upload.dart';
import 'widgets/controls.dart';

enum DemoSection {
  editor('Editor', 'Edytor'),
  markdown('Markdown', 'Markdown'),
  json('JSON', 'JSON'),
  fields('Document fields', 'Pola dokumentu'),
  collaboration('Collaboration', 'Współpraca');

  const DemoSection(this.english, this.polish);

  final String english;
  final String polish;
}

class DemoContext {
  final DemoSettings settings;
  final FotionServices services;
  final List<FotionBlock> blocks;
  final FotionExtension mention;
  final FotionController controller = FotionController();
  final Map<String, Object?> initial = DemoContent.initial();
  late final ValueNotifier<Map<String, Object?>> json = ValueNotifier(initial);
  final ValueNotifier<List<String>> errors = ValueNotifier(const []);

  DemoContext(this.settings, this.services) : blocks = [SpeakerLine.definition, PersonChip.definition, UploadBox.definition(services.filePicker)], mention = DemoPeople.mention();

  Widget popover(BuildContext context, FotionNodePopover popover) => popover.type == 'person' ? PersonPopover(popover: popover, locale: settings.locale) : const SizedBox.shrink();

  void dispose() {
    controller.dispose();
    json.dispose();
    errors.dispose();
  }
}

class HistoryButtons extends StatelessWidget {
  final FotionController controller;
  final String prefix;

  const HistoryButtons({super.key, required this.controller, required this.prefix});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: controller.canUndo,
          builder: (context, value, child) => DemoButton(key: ValueKey('$prefix-undo'), label: DemoTextScope.of(context).pick('Undo', 'Cofnij'), onTap: value ? controller.undo : null),
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder<bool>(
          valueListenable: controller.canRedo,
          builder: (context, value, child) => DemoButton(key: ValueKey('$prefix-redo'), label: DemoTextScope.of(context).pick('Redo', 'Ponów'), onTap: value ? controller.redo : null),
        ),
      ],
    );
  }
}

class Columns extends StatelessWidget {
  final Widget first;
  final Widget second;

  const Columns({super.key, required this.first, required this.second});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [first, const SizedBox(height: 24), second]);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 24),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

class EditorPage extends StatelessWidget {
  final DemoContext demo;

  const EditorPage({super.key, required this.demo});

  @override
  Widget build(BuildContext context) {
    final settings = demo.settings;
    return DemoScroll(
      key: const ValueKey('main-section'),
      color: DemoPaletteScope.of(context).card,
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<List<String>>(
            valueListenable: demo.errors,
            builder: (context, errors, child) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final error in errors.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 2),
                    child: Text(
                      error,
                      key: const ValueKey('upload-error'),
                      style: const TextStyle(color: FotionThemeData.danger, fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
          FotionEditor(
            key: const ValueKey('main-editor'),
            controller: demo.controller,
            value: demo.initial,
            withTitle: true,
            theme: settings.theme.mode,
            locale: settings.locale,
            editable: settings.editable,
            blocks: demo.blocks,
            extensions: [demo.mention],
            upload: DemoUpload.handle,
            services: demo.services,
            nodePopoverBuilder: demo.popover,
            onChanged: (value) => demo.json.value = value,
            onUploadError: (error) => demo.errors.value = ['${error.file.name}: ${error.reason.name}', ...demo.errors.value],
          ),
        ],
      ),
    );
  }
}

class DataPage extends StatelessWidget {
  final DemoContext demo;
  final DemoSection section;

  const DataPage({super.key, required this.demo, required this.section});

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    final mono = TextStyle(color: palette.text, fontSize: 12, height: 1.4, fontFamily: 'monospace', fontFamilyFallback: FotionThemeData.monospaceFamilyFallback);
    return ListenableBuilder(
      listenable: Listenable.merge([demo.controller, demo.json]),
      builder: (context, child) => DemoScroll(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: palette.card, borderRadius: BorderRadius.circular(8)),
          child: Text(
            section == DemoSection.json ? const JsonEncoder.withIndent('  ').convert(demo.json.value) : (demo.controller.ready ? demo.controller.getMarkdown() : ''),
            key: ValueKey(section.name),
            style: mono,
          ),
        ),
      ),
    );
  }
}

class FieldsSection extends StatefulWidget {
  final DemoContext demo;

  const FieldsSection({super.key, required this.demo});

  static const List<(String, String, String, InlineAllow)> fields = [
    ('note', 'Note', 'Notatka', InlineAllow(mentionGroups: [], dates: false)),
    ('owner', 'Owner', 'Właściciel', InlineAllow(text: false, mentionGroups: ['People'], dates: false)),
    ('due', 'Due', 'Termin', InlineAllow(text: false, mentionGroups: [], dates: true)),
    ('reviewers', 'Reviewers', 'Recenzenci', InlineAllow()),
  ];

  @override
  FieldsSectionState createState() => FieldsSectionState();
}

class FieldsSectionState extends State<FieldsSection> {
  final Map<String, Object?> visit = DemoContent.visit();
  String submitted = '';

  void submit(String label, Map<String, Object?> json) {
    final paragraph = (json['content'] as List).first as Map;
    final count = (paragraph['content'] as List?)?.length ?? 0;
    setState(() => submitted = DemoTextScope.of(context).pick('$label: $count nodes', '$label: węzły $count'));
  }

  Widget row(String id, String english, String polish, InlineAllow allow) {
    final label = DemoTextScope.of(context).pick(english, polish);
    final demo = widget.demo;
    final settings = demo.settings;
    final palette = DemoPaletteScope.of(context);
    return Padding(
      key: ValueKey('field-$id'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: MediaQuery.sizeOf(context).width < 600 ? 104 : 160,
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(label, style: TextStyle(color: palette.secondary, fontSize: 14)),
            ),
          ),
          Expanded(
            child: FotionInline(
              placeholder: DemoTextScope.of(context).pick('Empty', 'Pusto'),
              allow: allow,
              theme: settings.theme.mode,
              locale: settings.locale,
              editable: settings.editable,
              blocks: demo.blocks,
              extensions: [demo.mention],
              services: demo.services,
              onSubmit: (json) => submit(label, json),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final demo = widget.demo;
    final settings = demo.settings;
    final palette = DemoPaletteScope.of(context);
    return DemoScroll(
      key: const ValueKey('inline-section'),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (submitted.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                submitted,
                key: const ValueKey('inline-submitted'),
                style: TextStyle(color: palette.secondary, fontSize: 13),
              ),
            ),
          DemoCard(
            key: const ValueKey('visit-editor'),
            child: FotionEditor(
              value: visit,
              withTitle: true,
              theme: settings.theme.mode,
              locale: settings.locale,
              editable: settings.editable,
              blocks: demo.blocks,
              extensions: [demo.mention],
              services: demo.services,
              headerBuilder: (context, controller) =>
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final (id, english, polish, allow) in FieldsSection.fields) row(id, english, polish, allow)]),
            ),
          ),
        ],
      ),
    );
  }
}

class CollaborationSection extends StatefulWidget {
  final DemoContext demo;

  const CollaborationSection({super.key, required this.demo});

  @override
  CollaborationSectionState createState() => CollaborationSectionState();
}

class CollaborationSectionState extends State<CollaborationSection> {
  final LocalPeer web = LocalSync.createLocalPeer();
  final LocalPeer phone = LocalSync.createLocalPeer();
  final FotionController webController = FotionController();
  final FotionController phoneController = FotionController();
  late final void Function() disconnect;

  @override
  void initState() {
    super.initState();
    disconnect = LocalSync.connectLocalPeers([web, phone]);
  }

  @override
  void dispose() {
    disconnect();
    web.awareness.destroy();
    phone.awareness.destroy();
    webController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  Widget peer(String id, String kind, LocalPeer local, FotionController controller, String color) {
    final demo = widget.demo;
    final settings = demo.settings;
    final palette = DemoPaletteScope.of(context);
    return Column(
      key: ValueKey(id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  kind,
                  style: TextStyle(color: palette.secondary, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.5),
                ),
              ),
              HistoryButtons(controller: controller, prefix: id),
            ],
          ),
        ),
        DemoCard(
          child: FotionEditor(
            controller: controller,
            theme: settings.theme.mode,
            locale: settings.locale,
            blocks: demo.blocks,
            extensions: [demo.mention],
            upload: DemoUpload.handle,
            services: demo.services,
            nodePopoverBuilder: demo.popover,
            collaboration: CollaborationOptions(
              document: local.document,
              awareness: local.awareness,
              field: 'demo',
              user: CollaborationUser(name: 'Anna', color: color, kind: kind),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    return DemoScroll(
      key: const ValueKey('collaboration-section'),
      maximumWidth: 1280,

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              DemoTextScope.of(context).pick('Two editors bound to two Y.Doc instances synced in memory.', 'Dwa edytory połączone z dwoma dokumentami Y.Doc synchronizowanymi w pamięci.'),
              style: TextStyle(color: palette.secondary, fontSize: 13),
            ),
          ),
          Columns(first: peer('peer-a', 'WEB', web, webController, '#2383e2'), second: peer('peer-b', 'PHONE', phone, phoneController, '#d9730d')),
        ],
      ),
    );
  }
}
