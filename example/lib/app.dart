import 'package:flutter/widgets.dart';
import 'package:fotion/fotion.dart';

import 'sections.dart';
import 'services.dart';
import 'settings.dart';
import 'widgets/controls.dart';

class DemoApp extends StatefulWidget {
  final FotionServices? services;

  const DemoApp({super.key, this.services});

  @override
  DemoAppState createState() => DemoAppState();
}

class DemoAppState extends State<DemoApp> {
  final DemoSettings settings = DemoSettings();
  late final DemoContext demo = DemoContext(settings, widget.services ?? DemoServices.platform());
  late final OverlayEntry entry = OverlayEntry(builder: (context) => DemoPage(demo: demo));

  @override
  void initState() {
    super.initState();
    settings.load();
  }

  @override
  void dispose() {
    demo.dispose();
    settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'fotion',
      color: FotionThemeData.accent,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => Overlay(initialEntries: [entry]),
    );
  }
}

class DemoPage extends StatefulWidget {
  final DemoContext demo;

  const DemoPage({super.key, required this.demo});

  @override
  DemoPageState createState() => DemoPageState();
}

class DemoPageState extends State<DemoPage> {
  DemoSection section = DemoSection.editor;
  bool drawer = false;

  void openDrawer() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => drawer = true);
  }

  void select(DemoSection value) => setState(() {
    section = value;
    drawer = false;
  });

  @override
  Widget build(BuildContext context) {
    final demo = widget.demo;
    final settings = demo.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, child) {
        final dark = settings.dark(MediaQuery.platformBrightnessOf(context));
        final palette = DemoPalette(dark);
        final text = DemoText(settings.locale);
        return DemoTextScope(
          text: text,
          child: DemoPaletteScope(
            palette: palette,
            child: FotionBrightness(
              brightness: dark ? Brightness.dark : Brightness.light,
              child: ColoredBox(
                key: const ValueKey('demo'),
                color: palette.page,
                child: DefaultTextStyle(
                  style: TextStyle(color: palette.text, fontSize: 14, fontFamilyFallback: FotionThemeData.fontFamilyFallback),
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          DemoHeader(
                            title: text.pick(section.english, section.polish),
                            onMenu: openDrawer,
                            trailing: section == DemoSection.editor ? HistoryButtons(controller: demo.controller, prefix: 'main') : null,
                          ),
                          Expanded(
                            child: IndexedStack(
                              sizing: StackFit.expand,
                              index: section.index,
                              children: [
                                EditorPage(demo: demo),
                                DataPage(demo: demo, section: DemoSection.markdown),
                                DataPage(demo: demo, section: DemoSection.json),
                                FieldsSection(demo: demo),
                                CollaborationSection(demo: demo),
                              ],
                            ),
                          ),
                        ],
                      ),
                      DemoDrawer(open: drawer, section: section, settings: settings, onSelect: select, onClose: () => setState(() => drawer = false)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class DemoHeader extends StatelessWidget {
  static const FotionIconData menu = FotionIconData('menu', '<line x1="4" x2="20" y1="6" y2="6"/><line x1="4" x2="20" y1="12" y2="12"/><line x1="4" x2="20" y1="18" y2="18"/>');

  final String title;
  final VoidCallback onMenu;
  final Widget? trailing;

  const DemoHeader({super.key, required this.title, required this.onMenu, this.trailing});

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(8, 4 + MediaQuery.paddingOf(context).top, 16, 4),
      decoration: BoxDecoration(
        color: palette.header,
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: DemoTextScope.of(context).pick('Open navigation', 'Otwórz nawigację'),
            child: PointerTap(
              key: const ValueKey('menu'),
              onTap: onMenu,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(child: FotionIcon(menu, size: 20, color: palette.text)),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.text, fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class DemoDrawer extends StatelessWidget {
  static const Duration duration = Duration(milliseconds: 220);

  final bool open;
  final DemoSection section;
  final DemoSettings settings;
  final ValueChanged<DemoSection> onSelect;
  final VoidCallback onClose;

  const DemoDrawer({super.key, required this.open, required this.section, required this.settings, required this.onSelect, required this.onClose});

  Widget setting(BuildContext context, String label, Widget control) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: DemoPaletteScope.of(context).secondary, fontSize: 14)),
          ),
          control,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DemoPaletteScope.of(context);
    final text = DemoTextScope.of(context);
    final padding = MediaQuery.paddingOf(context);
    final width = (MediaQuery.sizeOf(context).width * 0.85).clamp(0.0, 300.0);
    return IgnorePointer(
      ignoring: !open,
      child: Stack(
        children: [
          Positioned.fill(
            child: PointerTap(
              key: const ValueKey('drawer-barrier'),
              onTap: onClose,
              cursor: MouseCursor.defer,
              child: AnimatedOpacity(
                opacity: open ? 1 : 0,
                duration: duration,
                child: const ColoredBox(color: Color(0x4D000000)),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: duration,
            curve: Curves.easeOutCubic,
            top: 0,
            bottom: 0,
            left: open ? 0 : -width - 1,
            width: width,
            child: Container(
              key: const ValueKey('drawer'),
              padding: EdgeInsets.fromLTRB(8, padding.top + 12, 8, padding.bottom + 12),
              decoration: BoxDecoration(
                color: palette.card,
                border: Border(right: BorderSide(color: palette.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      'fotion',
                      style: TextStyle(color: palette.text, fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final value in DemoSection.values)
                            Semantics(
                              button: true,
                              selected: value == section,
                              child: PointerTap(
                                key: ValueKey('nav-${value.name}'),
                                onTap: () => onSelect(value),
                                child: Container(
                                  height: 44,
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  alignment: Alignment.centerLeft,
                                  decoration: BoxDecoration(color: value == section ? palette.border : null, borderRadius: BorderRadius.circular(8)),
                                  child: Text(
                                    text.pick(value.english, value.polish),
                                    style: TextStyle(color: palette.text, fontSize: 15, fontWeight: value == section ? FontWeight.w600 : FontWeight.w400),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: palette.border),
                  setting(
                    context,
                    text.pick('Theme', 'Motyw'),
                    DemoSelect<DemoTheme>(key: const ValueKey('theme'), value: settings.theme, options: DemoTheme.values, label: (theme) => theme.name, onChanged: settings.setTheme),
                  ),
                  setting(
                    context,
                    text.pick('Language', 'Język'),
                    DemoSelect<FotionLocale>(key: const ValueKey('locale'), value: settings.locale, options: FotionLocale.values, label: (locale) => locale.name, onChanged: settings.setLocale),
                  ),
                  setting(context, text.pick('Editable', 'Edycja'), DemoSwitch(key: const ValueKey('editable'), value: settings.editable, onChanged: settings.setEditable)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
