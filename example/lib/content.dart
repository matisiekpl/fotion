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
        text('/', [
          {'type': 'code'},
        ]),
        text(' for blocks, '),
        text('@', [
          {'type': 'code'},
        ]),
        text(' for people. Select text for '),
        text('formatting', [
          {'type': 'bold'},
        ]),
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
          item(
            'listItem',
            'Engineering',
            nested: [
              {
                'type': 'bulletList',
                'content': [item('listItem', 'Frontend')],
              },
            ],
          ),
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

  static Map<String, Object?> visit() => {
    'type': 'doc',
    'content': [
      {
        'type': 'heading',
        'attrs': {'level': 1},
        'content': [text('Visit')],
      },
      {'type': 'paragraph'},
    ],
  };
}
