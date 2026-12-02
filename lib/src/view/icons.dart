import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class FotionIconData {
  final String name;
  final String markup;

  const FotionIconData(this.name, this.markup);

  static final Map<String, Path> cache = {};

  static final RegExp elementPattern = RegExp(r'<(path|circle|line|polyline|rect)\s([^>]*?)/?>');
  static final RegExp attributePattern = RegExp(r'([a-z0-9-]+)="([^"]*)"');

  Path get path => cache.putIfAbsent(markup, () {
        final result = Path();
        for (final element in elementPattern.allMatches(markup)) {
          final attributes = {for (final attribute in attributePattern.allMatches(element.group(2)!)) attribute.group(1)!: attribute.group(2)!};
          double number(String key) => double.tryParse(attributes[key] ?? '') ?? 0;
          switch (element.group(1)) {
            case 'path':
              result.addPath(SvgPathParser(attributes['d'] ?? '').parse(), Offset.zero);
            case 'circle':
              result.addOval(Rect.fromCircle(center: Offset(number('cx'), number('cy')), radius: number('r')));
            case 'line':
              result
                ..moveTo(number('x1'), number('y1'))
                ..lineTo(number('x2'), number('y2'));
            case 'polyline':
              final values = SvgPathParser.numbers(attributes['points'] ?? '');
              for (var index = 0; index + 1 < values.length; index += 2) {
                index == 0 ? result.moveTo(values[index], values[index + 1]) : result.lineTo(values[index], values[index + 1]);
              }
            case 'rect':
              final rect = Rect.fromLTWH(number('x'), number('y'), number('width'), number('height'));
              final radius = number('rx');
              result.addRRect(RRect.fromRectXY(rect, radius, attributes.containsKey('ry') ? number('ry') : radius));
          }
        }
        return result;
      });
}

class SvgPathParser {
  static final RegExp tokenPattern = RegExp(r'[MmLlHhVvCcSsQqTtAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?');

  final List<String> tokens;
  int index = 0;

  SvgPathParser(String data) : tokens = [for (final match in tokenPattern.allMatches(data)) match.group(0)!];

  static List<double> numbers(String data) => [for (final match in tokenPattern.allMatches(data)) double.tryParse(match.group(0)!) ?? 0];

  bool get hasNumber => index < tokens.length && !RegExp(r'^[A-Za-z]$').hasMatch(tokens[index]);

  double next() => double.parse(tokens[index++]);

  bool nextFlag() {
    final token = tokens[index];
    if (token.length > 1 && (token.startsWith('0') || token.startsWith('1'))) {
      tokens[index] = token.substring(1);
      return token[0] == '1';
    }
    index++;
    return token == '1';
  }

  Path parse() {
    final path = Path();
    var current = Offset.zero;
    var start = Offset.zero;
    Offset? lastControl;
    var command = '';
    while (index < tokens.length) {
      if (!hasNumber) command = tokens[index++];
      final relative = command == command.toLowerCase();
      final origin = relative ? current : Offset.zero;
      Offset point() => Offset(next(), next()) + origin;
      switch (command.toUpperCase()) {
        case 'M':
          current = start = point();
          path.moveTo(current.dx, current.dy);
          command = relative ? 'l' : 'L';
          lastControl = null;
        case 'L':
          current = point();
          path.lineTo(current.dx, current.dy);
          lastControl = null;
        case 'H':
          current = Offset(next() + (relative ? current.dx : 0), current.dy);
          path.lineTo(current.dx, current.dy);
          lastControl = null;
        case 'V':
          current = Offset(current.dx, next() + (relative ? current.dy : 0));
          path.lineTo(current.dx, current.dy);
          lastControl = null;
        case 'C':
          final first = point();
          final second = point();
          current = point();
          path.cubicTo(first.dx, first.dy, second.dx, second.dy, current.dx, current.dy);
          lastControl = second;
        case 'S':
          final first = lastControl == null ? current : current * 2 - lastControl;
          final second = point();
          current = point();
          path.cubicTo(first.dx, first.dy, second.dx, second.dy, current.dx, current.dy);
          lastControl = second;
        case 'Q':
          final control = point();
          current = point();
          path.quadraticBezierTo(control.dx, control.dy, current.dx, current.dy);
          lastControl = control;
        case 'T':
          final control = lastControl == null ? current : current * 2 - lastControl;
          current = point();
          path.quadraticBezierTo(control.dx, control.dy, current.dx, current.dy);
          lastControl = control;
        case 'A':
          final radiusX = next();
          final radiusY = next();
          final rotation = next();
          final largeArc = nextFlag();
          final clockwise = nextFlag();
          current = point();
          path.arcToPoint(current, radius: Radius.elliptical(radiusX, radiusY), rotation: rotation * math.pi / 180, largeArc: largeArc, clockwise: clockwise);
          lastControl = null;
        case 'Z':
          path.close();
          current = start;
          lastControl = null;
        default:
          index++;
      }
    }
    return path;
  }
}

class FotionIcon extends StatelessWidget {
  final FotionIconData icon;
  final double size;
  final double strokeWidth;
  final Color? color;

  const FotionIcon(this.icon, {super.key, this.size = 16, this.strokeWidth = 2, this.color});

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? context.dependOnInheritedWidgetOfExactType<IconTheme>()?.data.color ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFF37352F);
    return SizedBox.square(dimension: size, child: CustomPaint(painter: FotionIconPainter(icon, resolved, strokeWidth)));
  }
}

class FotionIconPainter extends CustomPainter {
  final FotionIconData icon;
  final Color color;
  final double strokeWidth;

  const FotionIconPainter(this.icon, this.color, this.strokeWidth);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(
      icon.path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(FotionIconPainter oldDelegate) => oldDelegate.icon != icon || oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}

class FotionIcons {
  static const FotionIconData text = FotionIconData('text', '<polyline points="4 7 4 4 20 4 20 7"/><line x1="9" x2="15" y1="20" y2="20"/><line x1="12" x2="12" y1="4" y2="20"/>');

  static const FotionIconData heading1 = FotionIconData('heading-1', '<path d="M4 12h8"/><path d="M4 18V6"/><path d="M12 18V6"/><path d="m17 12 3-2v8"/>');

  static const FotionIconData heading2 = FotionIconData('heading-2', '<path d="M4 12h8"/><path d="M4 18V6"/><path d="M12 18V6"/><path d="M21 18h-4c0-4 4-3 4-6 0-1.5-2-2.5-4-1"/>');

  static const FotionIconData heading3 = FotionIconData('heading-3', '<path d="M4 12h8"/><path d="M4 18V6"/><path d="M12 18V6"/><path d="M17.5 10.5c1.7-1 3.5 0 3.5 1.5a2 2 0 0 1-2 2"/><path d="M17 17.5c2 1.5 4 .3 4-1.5a2 2 0 0 0-2-2"/>');

  static const FotionIconData heading4 = FotionIconData('heading-4', '<path d="M4 12h8"/><path d="M4 18V6"/><path d="M12 18V6"/><path d="M17 10v3a1 1 0 0 0 1 1h3"/><path d="M21 10v8"/>');

  static const FotionIconData heading5 = FotionIconData('heading-5', '<path d="M4 12h8"/><path d="M4 18V6"/><path d="M12 18V6"/><path d="M17 13v-3h4"/><path d="M17 17.7c.4.2.8.3 1.3.3 1.5 0 2.7-1.1 2.7-2.5S19.8 13 18.3 13H17"/>');

  static const FotionIconData heading6 = FotionIconData('heading-6', '<path d="M4 12h8"/><path d="M4 18V6"/><path d="M12 18V6"/><circle cx="19" cy="16" r="2"/><path d="M20 10c-2 2-3 3.5-3 6"/>');

  static const FotionIconData bulletList = FotionIconData('bullet-list', '<line x1="8" x2="21" y1="6" y2="6"/><line x1="8" x2="21" y1="12" y2="12"/><line x1="8" x2="21" y1="18" y2="18"/><line x1="3" x2="3.01" y1="6" y2="6"/><line x1="3" x2="3.01" y1="12" y2="12"/><line x1="3" x2="3.01" y1="18" y2="18"/>');

  static const FotionIconData orderedList = FotionIconData('ordered-list', '<line x1="10" x2="21" y1="6" y2="6"/><line x1="10" x2="21" y1="12" y2="12"/><line x1="10" x2="21" y1="18" y2="18"/><path d="M4 6h1v4"/><path d="M4 10h2"/><path d="M6 18H4c0-1 2-2 2-3s-1-1.5-2-1"/>');

  static const FotionIconData taskList = FotionIconData('task-list', '<rect width="18" height="18" x="3" y="3" rx="2"/><path d="m9 12 2 2 4-4"/>');

  static const FotionIconData toggle = FotionIconData('toggle', '<path d="m9 18 6-6-6-6"/>');

  static const FotionIconData chevronLeft = FotionIconData('chevron-left', '<path d="m15 18-6-6 6-6"/>');

  static const FotionIconData chevronRight = FotionIconData('chevron-right', '<path d="m9 18 6-6-6-6"/>');

  static const FotionIconData chevronDown = FotionIconData('chevron-down', '<path d="m6 9 6 6 6-6"/>');

  static const FotionIconData indent = FotionIconData('indent', '<path d="M21 12H11"/><path d="M21 18H11"/><path d="M21 6H11"/><path d="m3 8 4 4-4 4"/>');

  static const FotionIconData outdent = FotionIconData('outdent', '<path d="M21 12H11"/><path d="M21 18H11"/><path d="M21 6H11"/><path d="m7 8-4 4 4 4"/>');

  static const FotionIconData more = FotionIconData('more', '<circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/><circle cx="5" cy="12" r="1"/>');

  static const FotionIconData chevronsLeft = FotionIconData('chevrons-left', '<path d="m11 17-5-5 5-5"/><path d="m18 17-5-5 5-5"/>');

  static const FotionIconData closeCircle = FotionIconData('close-circle', '<circle cx="12" cy="12" r="10"/><path d="m15 9-6 6"/><path d="m9 9 6 6"/>');

  static const FotionIconData search = FotionIconData('search', '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>');

  static const FotionIconData keyboardHide = FotionIconData('keyboard-hide', '<rect width="20" height="12" x="2" y="3" rx="2"/><path d="M6 7h.01"/><path d="M10 7h.01"/><path d="M14 7h.01"/><path d="M18 7h.01"/><path d="M8 11h8"/><path d="m9 18 3 3 3-3"/>');

  static const FotionIconData quote = FotionIconData('quote', '<path d="M17 6H3"/><path d="M21 12H8"/><path d="M21 18H8"/><path d="M3 12v6"/>');

  static const FotionIconData callout = FotionIconData('callout', '<path d="M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.7.7 1.3 1.5 1.5 2.5"/><path d="M9 18h6"/><path d="M10 22h4"/>');

  static const FotionIconData code = FotionIconData('code', '<polyline points="16 18 22 12 16 6"/><polyline points="8 6 2 12 8 18"/>');

  static const FotionIconData divider = FotionIconData('divider', '<path d="M5 12h14"/>');

  static const FotionIconData image = FotionIconData('image', '<rect width="18" height="18" x="3" y="3" rx="2" ry="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.086-3.086a2 2 0 0 0-2.828 0L6 21"/>');

  static const FotionIconData video = FotionIconData('video', '<path d="m16 13 5.223 3.482a.5.5 0 0 0 .777-.416V7.87a.5.5 0 0 0-.752-.432L16 10.5"/><rect x="2" y="6" width="14" height="12" rx="2"/>');

  static const FotionIconData turnInto = FotionIconData('turn-into', '<path d="m17 2 4 4-4 4"/><path d="M3 11v-1a4 4 0 0 1 4-4h14"/><path d="m7 22-4-4 4-4"/><path d="M21 13v1a4 4 0 0 1-4 4H3"/>');

  static const FotionIconData palette = FotionIconData('palette', '<rect width="16" height="6" x="2" y="2" rx="2"/><path d="M10 16v-2a2 2 0 0 1 2-2h8a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-2"/><rect width="4" height="6" x="8" y="16" rx="1"/>');

  static const FotionIconData file = FotionIconData('file', '<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4"/>');

  static const FotionIconData fileUpload = FotionIconData('file-upload', '<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4"/><path d="M12 12v6"/><path d="m15 15-3-3-3 3"/>');

  static const FotionIconData calendar = FotionIconData('calendar', '<rect width="18" height="18" x="3" y="4" rx="2"/><path d="M16 2v4"/><path d="M8 2v4"/><path d="M3 10h18"/>');

  static const FotionIconData clock = FotionIconData('clock', '<circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/>');

  static const FotionIconData smile = FotionIconData('smile', '<circle cx="12" cy="12" r="10"/><path d="M8 14s1.5 2 4 2 4-2 4-2"/><line x1="9" x2="9.01" y1="9" y2="9"/><line x1="15" x2="15.01" y1="9" y2="9"/>');

  static const FotionIconData leaf = FotionIconData('leaf', '<path d="M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10Z"/><path d="M2 21c0-3 1.85-5.36 5.08-6C9.5 14.52 12 13 13 12"/>');

  static const FotionIconData apple = FotionIconData('apple', '<path d="M12 20.94c1.5 0 2.75 1.06 4 1.06 3 0 6-8 6-12.22A4.91 4.91 0 0 0 17 5c-2.22 0-4 1.44-5 2-1-.56-2.78-2-5-2a4.9 4.9 0 0 0-5 4.78C2 14 5 22 8 22c1.25 0 2.5-1.06 4-1.06Z"/><path d="M10 2c1 .5 2 2 2 5"/>');

  static const FotionIconData trophy = FotionIconData('trophy', '<path d="M6 9H4.5a2.5 2.5 0 0 1 0-5H6"/><path d="M18 9h1.5a2.5 2.5 0 0 0 0-5H18"/><path d="M4 22h16"/><path d="M10 14.66V17c0 .55-.47.98-.97 1.21C7.85 18.75 7 20.24 7 22"/><path d="M14 14.66V17c0 .55.47.98.97 1.21C16.15 18.75 17 20.24 17 22"/><path d="M18 2H6v7a6 6 0 0 0 12 0V2Z"/>');

  static const FotionIconData plane = FotionIconData('plane', '<path d="M17.8 19.2 16 11l3.5-3.5C21 6 21.5 4 21 3c-1-.5-3 0-4.5 1.5L13 8 4.8 6.2c-.5-.1-.9.1-1.1.5l-.3.5c-.2.5-.1 1 .3 1.3L9 12l-2 3H4l-1 1 3 2 2 3 1-1v-3l3-2 3.5 5.3c.3.4.8.5 1.3.3l.5-.2c.4-.3.6-.7.5-1.2z"/>');

  static const FotionIconData hash = FotionIconData('hash', '<line x1="4" x2="20" y1="9" y2="9"/><line x1="4" x2="20" y1="15" y2="15"/><line x1="10" x2="8" y1="3" y2="21"/><line x1="16" x2="14" y1="3" y2="21"/>');

  static const FotionIconData flag = FotionIconData('flag', '<path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z"/><line x1="4" x2="4" y1="22" y2="15"/>');

  static const FotionIconData paperclip = FotionIconData('paperclip', '<path d="m21.44 11.05-9.19 9.19a6 6 0 0 1-8.49-8.49l8.57-8.57A4 4 0 1 1 18 8.84l-8.59 8.57a2 2 0 0 1-2.83-2.83l8.49-8.48"/>');

  static const FotionIconData download = FotionIconData('download', '<path d="M12 15V3"/><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m7 10 5 5 5-5"/>');

  static const FotionIconData youtube = FotionIconData('youtube', '<path d="M2.5 17a24.12 24.12 0 0 1 0-10 2 2 0 0 1 1.4-1.4 49.56 49.56 0 0 1 16.2 0A2 2 0 0 1 21.5 7a24.12 24.12 0 0 1 0 10 2 2 0 0 1-1.4 1.4 49.55 49.55 0 0 1-16.2 0A2 2 0 0 1 2.5 17"/><path d="m10 15 5-3-5-3z"/>');

  static const FotionIconData grip = FotionIconData('grip', '<circle cx="9" cy="5" r="1"/><circle cx="9" cy="12" r="1"/><circle cx="9" cy="19" r="1"/><circle cx="15" cy="5" r="1"/><circle cx="15" cy="12" r="1"/><circle cx="15" cy="19" r="1"/>');

  static const FotionIconData plus = FotionIconData('plus', '<path d="M5 12h14"/><path d="M12 5v14"/>');

  static const FotionIconData trash = FotionIconData('trash', '<path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/>');

  static const FotionIconData copy = FotionIconData('copy', '<rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/>');

  static const FotionIconData arrowUp = FotionIconData('arrow-up', '<path d="m5 12 7-7 7 7"/><path d="M12 19V5"/>');

  static const FotionIconData arrowDown = FotionIconData('arrow-down', '<path d="M12 5v14"/><path d="m19 12-7 7-7-7"/>');

  static const FotionIconData bold = FotionIconData('bold', '<path d="M6 12h9a4 4 0 0 1 0 8H7a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1h7a4 4 0 0 1 0 8"/>');

  static const FotionIconData italic = FotionIconData('italic', '<line x1="19" x2="10" y1="4" y2="4"/><line x1="14" x2="5" y1="20" y2="20"/><line x1="15" x2="9" y1="4" y2="20"/>');

  static const FotionIconData underline = FotionIconData('underline', '<path d="M6 4v6a6 6 0 0 0 12 0V4"/><line x1="4" x2="20" y1="20" y2="20"/>');

  static const FotionIconData strike = FotionIconData('strike', '<path d="M16 4H9a3 3 0 0 0-2.83 4"/><path d="M14 12a4 4 0 0 1 0 8H6"/><line x1="4" x2="20" y1="12" y2="12"/>');

  static const FotionIconData link = FotionIconData('link', '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>');

  static const FotionIconData externalLink = FotionIconData('external-link', '<path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/>');

  static const FotionIconData check = FotionIconData('check', '<path d="M20 6 9 17l-5-5"/>');

  static const FotionIconData undo = FotionIconData('undo', '<path d="M3 7v6h6"/><path d="M21 17a9 9 0 0 0-9-9 9 9 0 0 0-6 2.3L3 13"/>');

  static const FotionIconData redo = FotionIconData('redo', '<path d="M21 7v6h-6"/><path d="M3 17a9 9 0 0 1 9-9 9 9 0 0 1 6 2.3l3 2.7"/>');

  static const FotionIconData close = FotionIconData('close', '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>');

  static const FotionIconData warning = FotionIconData('warning', '<path d="m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"/><path d="M12 9v4"/><path d="M12 17h.01"/>');
}
