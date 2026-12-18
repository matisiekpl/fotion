# fotion

Notion-style block editor for Flutter. fotion is the Flutter twin of [votion](https://github.com/matisiekpl/votion) and reads and writes the same format: Tiptap JSON with a stable `id` on every block. Both editors can edit one Yjs document at the same time.

The editing engine is a Dart port of ProseMirror (model, transform, state, history, commands, lists, input rules, keymap, gap cursor). Collaboration runs on a Dart port of Yjs whose updates are byte-compatible with Yjs 13.6.

## Features

- **Blocks**: text, headings 1–6, bulleted, numbered and to-do lists, toggle, quote, callout, code, divider, image, video, file and YouTube.
- **Custom blocks**: `FotionBlock` adds atom, inline and nested blocks rendered by a widget builder.
- **Slash menu**: search ignores case and diacritics, and hosts add or replace items.
- **Markdown shortcuts**: `#`–`######`, `-`, `1.`, `[]`, `- [ ]`, `- [x]`, `>` (toggle), `"` or `|` (quote), ` ``` ` and `---` create blocks while typing.
- **Block selection**:
  - a drag across blocks, `Mod-A`, the block grip and a tap on media select whole blocks;
  - with a title, `Mod-A` selects either the title or the content, depending on where the caret is.
- **Bubble menu**: bold, italic, underline, strike, code, links (`Mod-K`), text and background colors.
- **Block handle**:
  - on desktop and web the handle appears on hover;
  - it adds, drags, duplicates, moves and deletes blocks, and changes their type or color;
  - `Alt+Shift+↑/↓` moves a block.
- **Mobile**:
  - a toolbar above the keyboard carries marks, turn into, `/`, `@`, indent, undo, redo and block actions;
  - a long press in the block gutter or on media opens the block menu, and dragging after the long press moves the block;
  - menus and pickers open as bottom sheets on narrow screens.
- **Mentions**: `Mentions.create` adds an `@` list with groups and chips.
- **Dates**:
  - `@today`, `@tomorrow`, weekday names and typed dates insert a date chip;
  - a tap on the chip opens a calendar with an optional time.
- **Single-line field**: `FotionInline` edits one formatted line limited to text, chosen mention groups or both.
- **Document fields**: `headerBuilder` places host widgets between the title and the content.
- **Uploads**: an upload box with drag and drop, progress and cancelling.
- **Callout icons**: an emoji picker with search, recent emoji and categories.
- **Collaboration**: realtime editing on Yjs with named carets and undo of local changes.
- **Themes**: light, dark, system and `auto`, which follows a `FotionBrightness` ancestor.
- **Translations**: English and Polish, with every label replaceable.

## Installation

```yaml
dependencies:
  fotion:
    git: https://github.com/matisiekpl/fotion
```

The widgets build on `package:flutter/widgets.dart` and need an `Overlay` ancestor for menus. `WidgetsApp`, `Navigator` or any app shell provides one.

## Usage

```dart
FotionEditor(
  value: content,
  onChanged: (json) => setState(() => content = json),
  withTitle: true,
  locale: FotionLocale.pl,
  theme: FotionThemeMode.system,
  upload: (file, context) async {
    final url = await storage.send(file, onProgress: context.onProgress, cancel: context.signal);
    return UploadResult(src: url, name: file.name, size: file.size, mimeType: file.mimeType);
  },
)
```

`value` carries Tiptap JSON. A value set by the parent replaces the content without an undo entry. A value equal to the last `onChanged` payload is ignored.

`FotionController` exposes:
- `getJson`, `getHtml`, `getMarkdown`, `getText`;
- `setContent(content, format:)` and `clear`;
- `undo`, `redo` and the `canUndo` / `canRedo` listenables;
- `focus`, `blur` and `focusBlock`;
- `nodes`, the node API.

## Single-line field

```dart
FotionInline(
  value: diagnoses,
  placeholder: 'Empty',
  extensions: [terms],
  allow: const InlineAllow(mentionGroups: ['disease']),
  onSubmit: save,
)
FotionInline(
  value: drugs,
  placeholder: 'Empty',
  extensions: [terms],
  allow: const InlineAllow(text: false, mentionGroups: ['drug']),
  onSubmit: save,
)
```

- **One line**: `Enter` calls `onSubmit` with the JSON and leaves the field. Pasted lines are joined with spaces. On mobile the keyboard closes after submit.
- **Formatting**: the bubble menu offers marks, links and colors.
- **`mentionGroups`**: the mention list shows only items whose `group` is listed; `[]` turns mentions off.
- **`text: false`**:
  - typing searches mentions without `@`;
  - text that did not become a chip is removed on `Enter` and on blur.
- **`dates`**:
  - `false` hides dates;
  - `InlineAllow(text: false, mentionGroups: [], dates: true)` accepts dates only, and a tap on the empty field opens the calendar.

## Custom blocks

```dart
final recorder = FotionBlock(
  name: 'recorder',
  placement: BlockPlacement.pinnedEnd,
  sticky: BlockSticky.bottom,
  locked: true,
  widgetBuilder: (context, block) => RecorderView(block: block),
);

final person = FotionBlock(
  name: 'person',
  kind: BlockKind.inline,
  attrs: const {
    'personId': BlockAttribute(null, type: BlockAttributeType.string),
    'name': BlockAttribute(''),
    'status': BlockAttribute('suggested'),
  },
  renderText: (attributes) => '@${attributes['name']}',
  slash: BlockSlash(
    title: const LocalizedText.translated({'en': 'Person', 'pl': 'Osoba'}),
    keywords: const ['mention'],
    onInsert: (context) => context.insert({'status': 'suggested'}),
  ),
  widgetBuilder: (context, block) => PointerTap(
    onTap: block.popover.toggle,
    child: Text('${block.attrs['name']}'),
  ),
);
```

The host renders the popover in `nodePopoverBuilder`. It opens under the node and closes on `Esc`, on an outside tap, or when the node disappears.

```dart
FotionEditor(
  value: content,
  blocks: [recorder, person],
  nodePopoverBuilder: (context, popover) => popover.type == 'person'
      ? PersonPopover(
          attrs: popover.attrs,
          onConfirm: () {
            popover.update({'status': 'confirmed'});
            popover.close();
          },
          onRemove: popover.remove,
        )
      : const SizedBox.shrink(),
)
```

Every client of a shared document registers the same blocks. When a node has no registered block:
- **Without collaboration**: the node is shown as an `unsupported` placeholder and returned unchanged in `onChanged`.
- **With collaboration**: that client stays read-only and calls `onError`, and the shared document is not modified.

| `FotionBlock` option | Description |
|---|---|
| `name` | camelCase node name stored in JSON |
| `kind` | `BlockKind.block` (default) or `BlockKind.inline` |
| `content` | `BlockContent.none` for an atom (default), `inline` for editable text, `blocks` for nested blocks; `FotionBlockContent()` places the editable content |
| `attrs` | `{name: BlockAttribute(default, type:)}`; `type` is `string`, `number`, `boolean` or `json` and controls the HTML encoding |
| `widgetBuilder` | `(context, FotionBlockController block) => Widget` |
| `placement` | `flow`, `pinnedStart` or `pinnedEnd`. A pinned block is single, inserted when missing, and kept next to an editable paragraph |
| `pinnedNeighbour` | the block can stand next to a pinned block in place of the editable paragraph |
| `sticky` | `none`, `top` or `bottom` |
| `locked` | user edits cannot delete or drag the block; the node API can |
| `draggable`, `selectable` | ProseMirror flags |
| `stopEvent` | events the block handles itself; atoms stop every event by default |
| `slash` | slash menu entry with `title`, `description`, `icon`, `keywords`, `group` and `onInsert` |
| `menu` | extra block menu actions |
| `renderText`, `markdownSerialize`, `htmlTag` | plain text, markdown and HTML output |

`FotionBlockController` and `FotionBlockScope.of(context)` provide:
- `attrs`, `node`, `selected`, `editable`, `remote` and `editor`;
- `update(attrs, history:)`, `remove()` and `replaceWith(content)`;
- `upload(file, kind)`, which returns a task with a `progress` listenable, a `future` and `abort()`;
- `popover.open()`, `close()`, `toggle()` and `isOpen`, which drive `nodePopoverBuilder`.

### Node API

`controller.nodes` holds these functions:

| Function | Description |
|---|---|
| `findNodes(type, predicate)` | every matching node with its position |
| `findNodeById(id, [attribute = 'id'])` | first node whose attribute equals `id` |
| `updateNodeAttrsById` / `updateNodesAttrs` | updates attributes of one node, or of many nodes in one transaction |
| `insertBefore` / `insertAfter` / `insertAtEnd` | inserts next to an anchor, or at the end before a pinned-end block |
| `replaceNodeById` / `deleteNodeById` | replaces or removes a node, locked ones included |
| `commitNodeById` | swaps a live block for its final content; the removal stays out of history and the insertion is one undo step |
| `focusNode` | selects a node and scrolls to it |

Every function accepts `EditOptions(history: false)` and `EditOptions(meta: {...})`, and none of them needs focus.

## Collaboration

```dart
final document = Doc();
final awareness = Awareness(document);

FotionEditor(
  collaboration: CollaborationOptions(
    document: document,
    awareness: awareness,
    field: 'visit',
    user: const CollaborationUser(name: 'Anna', color: '#2383e2', kind: 'PHONE'),
    synced: SyncedSignal(false),
  ),
)
```

- **Transport**:
  - the host moves updates over its own connection: `document.onUpdate` and `YUpdate.applyUpdate` for content, `awareness.onUpdate` and `awareness.applyAwarenessUpdate` for carets;
  - the updates use the binary format of Yjs 13.6, so votion clients join the same document.
- **Initial sync**: block ids are assigned once the `synced` signal turns true.
- **Carets**: the default label reads `Anna · PHONE`.
- **Document switch**: a different `document`, `field` or `awareness` recreates the editor and drops undo history.
- **In memory**: `LocalSync.createLocalPeer` and `LocalSync.connectLocalPeers` connect editors in one process.

## Undo and redo

These rules hold with and without collaboration:

- **Typing**: keystrokes less than 500 ms apart form one step. `Enter`, any other change to the block structure, and typing in another block start a new step.
- **Single steps**: each of these is one undo step:
  - a slash command together with its `/query`;
  - turning a block into another type, a color change;
  - a block move, duplicating or deleting a block;
  - a paste, a mention, an uploaded file, a checkbox toggle.
- **Input rules**: `Backspace` right after an input rule reverts it.
- **Kept out of history**: `value` updates, `setContent`, pinned block placement, id assignment, upload placeholders and edits made with `history: false`.
- **With collaboration**: undo reverts only local changes. Remote edits to the same text are kept.
- **Toggles**: the open or closed state of a toggle is local to the device and is not stored.

## Theming and translations

- **Theme**: `theme` takes `FotionThemeMode.auto`, `light`, `dark` or `system`.
- **Colors**:
  - colors are stored as tokens: `default`, `gray`, `brown`, `orange`, `yellow`, `green`, `blue`, `purple`, `pink`, `red`;
  - `textColors` and `highlightColors` limit the pickers.
- **Labels**: `locale` is `FotionLocale.en` or `FotionLocale.pl`, and `labels` overrides single strings by `LabelKey`.

## Events

| Callback | Payload |
|---|---|
| `onChanged` | JSON |
| `onHtmlChanged`, `onMarkdownChanged`, `onTitleChanged` | string; HTML and markdown are computed only when the callback is set |
| `onReady`, `onFocus`, `onBlur`, `onSelection` | controller, `SelectionEvent(from, to, empty)` |
| `onTransaction` | `TransactionEvent(origin, docChanged)` |
| `onHistoryChanged` | `FotionHistoryState(canUndo, canRedo)` |
| `onUploadError` | `UploadError(file, kind, reason)` with `tooLarge`, `notAccepted`, `failed` or `aborted` |
| `onError` | invalid or unknown content; the content is repaired or kept, never emptied |

Builders: `headerBuilder`, `toolbarBuilder`, `bubbleMenuBuilder`, `nodePopoverBuilder`, `emptyBuilder`, `overlayBuilder`.

Platform services (links, file picking, clipboard, video playback, desktop drop, recent emoji storage) are set through `FotionServices`. `FotionVideoPlayer.builder` plugs in `video_player`. `dropTarget` takes a builder that receives files dragged from other apps; `example/lib/desktop_drop.dart` implements it with `desktop_drop`.

## Example

`example/` mirrors the votion demo. It has three sections:
- the main editor with Markdown and JSON panels;
- document fields;
- two collaborating editors.

```bash
cd example
flutter run
```

## Development

```bash
flutter test            # unit and widget tests, no simulator
flutter analyze
node tool/yjs_fixtures.mjs     # Yjs fixtures generated with votion's yjs
node tool/binding_fixtures.mjs # y-prosemirror fixtures generated with votion's packages
cd example && flutter test
```

The tests in `test/fixtures` are the same files votion uses. The JSON fixture loads unchanged, and the HTML and markdown exports match byte for byte.

## License

[MIT](LICENSE) © Mateusz Woźniak
