import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

class PersonChip extends StatelessWidget {
  final FotionBlockController block;

  const PersonChip({super.key, required this.block});

  static final FotionBlock definition = FotionBlock(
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
    widgetBuilder: (context, block) => PersonChip(block: block),
  );

  bool get confirmed => block.attrs['status'] == 'confirmed';

  String get name => '${block.attrs['name']}';

  @override
  Widget build(BuildContext context) {
    final theme = FotionTheme.of(context);
    return PointerTap(
      onTap: block.popover.toggle,
      child: Container(
        padding: const EdgeInsets.fromLTRB(2, 1, 8, 1),
        decoration: BoxDecoration(
          color: confirmed ? theme.accentSoft : theme.hover,
          border: confirmed ? null : Border.all(color: theme.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: confirmed ? FotionThemeData.accent : theme.active, shape: BoxShape.circle),
              child: Text(
                name.isEmpty ? '?' : name[0],
                style: TextStyle(fontSize: 10, color: confirmed ? const Color(0xFFFFFFFF) : theme.text, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.text, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
