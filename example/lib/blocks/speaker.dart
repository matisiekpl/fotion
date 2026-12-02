import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

import '../settings.dart';

enum SpeakerRole {
  host(Color(0xFFE7F3F8), Color(0xFF337EA9), 'prowadzący'),
  guest(Color(0xFFFBF3DB), Color(0xFFCB912F), 'gość'),
  note(Color(0xFFF1F1EF), Color(0xFF787774), 'notatka');

  const SpeakerRole(this.background, this.foreground, this.polish);

  final Color background;
  final Color foreground;
  final String polish;

  SpeakerRole get next => SpeakerRole.values[(index + 1) % SpeakerRole.values.length];

  static SpeakerRole parse(Object? value) => SpeakerRole.values.firstWhere((role) => role.name == value, orElse: () => SpeakerRole.host);
}

class SpeakerLine extends StatelessWidget {
  final FotionBlockController block;

  const SpeakerLine({super.key, required this.block});

  static final FotionBlock definition = FotionBlock(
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
    widgetBuilder: (context, block) => SpeakerLine(block: block),
  );

  @override
  Widget build(BuildContext context) {
    final role = SpeakerRole.parse(block.attrs['role']);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: PointerTap(
            onTap: block.editable ? () => block.update({'role': role.next.name}) : null,
            child: Container(
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: role.background, borderRadius: BorderRadius.circular(10)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: role.foreground, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    DemoTextScope.of(context).pick(role.name, role.polish),
                    style: TextStyle(color: role.foreground, fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Expanded(child: FotionBlockContent()),
      ],
    );
  }
}
