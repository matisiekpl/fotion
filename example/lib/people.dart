import 'package:fotion/fotion.dart';

class DemoPeople {
  static const List<MentionItem> all = [
    MentionItem(id: 'ada', label: 'Ada Lovelace', detail: 'Engineering', group: 'People'),
    MentionItem(id: 'alan', label: 'Alan Turing', detail: 'Research', group: 'People'),
    MentionItem(id: 'grace', label: 'Grace Hopper', detail: 'Platform', group: 'People'),
    MentionItem(id: 'margaret', label: 'Margaret Hamilton', detail: 'Quality', group: 'People'),
    MentionItem(id: 'design', label: 'Design team', detail: '6 members', group: 'Teams'),
  ];

  static Iterable<MentionItem> get people => all.where((item) => item.group == 'People');

  static Future<List<MentionItem>> search(String query, CancellationToken token) async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final normalized = query.toLowerCase();
    return all.where((item) => item.label.toLowerCase().contains(normalized)).take(8).toList();
  }

  static FotionExtension mention() => Mentions.create(
    MentionOptions(
      name: 'person',
      char: '@',
      allowSpaces: true,
      items: search,
      node: 'person',
      attributes: (item) => {'personId': item.id, 'name': item.label, 'status': 'suggested'},
      placeholder: 'Person or team',
    ),
  );
}
