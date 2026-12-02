# Pending widget-layer tests

All votion cases that needed the Flutter view are covered by the widget tests in `test/widget/view/`:

- editor.test.ts mount, ready and no emit on mount, echo handling, readonly class, markdown/html listeners, theme class, locale rebuild, node-popover slot, block stopEvent: `editor_widget_test.dart`, `editing_test.dart`, `interaction_test.dart`
- format.test.ts resize handles for images: `rendering_test.dart`, `selection_test.dart`
- upload.test.ts placeholder widget and video block: `upload_test.dart`
