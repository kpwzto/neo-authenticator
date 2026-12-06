// Renders the app icon with Flutter's own painter and writes every size the
// platforms need. Run with `make icons` (it is a test only so it gets an engine).
//
//   macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_{16..1024}.png
//   ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png  (opaque, iOS masks the corners)
//   android/app/src/main/res/mipmap-*/ic_launcher.png      (legacy launchers)
//   android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_{background,foreground,monochrome}.png
//   windows/runner/resources/app_icon.ico
//   assets/logo-1024.png (preview / store artwork)
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _cyan = Color(0xFF00F0FF);
const _magenta = Color(0xFFFF2BD6);
const _violet = Color(0xFF9D4DFF);

/// Draws the icon on a 1024×1024 canvas. [inset] is the margin around the
/// tile: macOS icons sit inside a 824 px body, Windows ones run nearly edge to edge.
/// iOS and Android adaptive layers are full-bleed squares ([square]) that the
/// system masks itself, so they get no rim or shadow; [background] / [mark]
/// split the art into Android's two layers, [markScale] shrinks the mark into
/// the adaptive safe zone and [monochrome] draws it flat white for themed icons.
void paintIcon(
  Canvas canvas, {
  required double inset,
  bool square = false,
  bool background = true,
  bool mark = true,
  double markScale = 1,
  bool monochrome = false,
}) {
  const size = 1024.0;
  final body = Rect.fromLTWH(inset, inset, size - inset * 2, size - inset * 2);
  final scale = body.width / 824;
  final tile = RRect.fromRectAndRadius(body, Radius.circular(square ? 0 : 185 * scale));

  // Drop shadow under the tile (macOS convention).
  if (inset > 0 && !square && background) {
    canvas.drawRRect(
      tile.shift(Offset(0, 10 * scale)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 18 * scale),
    );
  }

  canvas.save();
  canvas.clipRRect(tile);

  if (background) {
    // Night sky: deep violet, brighter behind the mark.
    canvas.drawRect(
      body,
      Paint()
        ..shader = ui.Gradient.radial(
          body.center.translate(0, -40 * scale),
          body.width * 0.75,
          const [Color(0xFF241248), Color(0xFF0E0820), Color(0xFF05030C)],
          const [0, 0.55, 1],
        ),
    );

    // Perspective grid on the floor, fading towards the horizon.
    final horizon = body.top + body.height * 0.70;
    final floor = Rect.fromLTRB(body.left, horizon, body.right, body.bottom);
    canvas.save();
    canvas.clipRect(floor);
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * scale
      ..shader = ui.Gradient.linear(Offset(0, horizon), Offset(0, body.bottom), [
        _magenta.withValues(alpha: 0),
        _magenta.withValues(alpha: 0.55),
      ]);
    final vanish = Offset(body.center.dx, horizon - 120 * scale);
    for (var i = -9; i <= 9; i++) {
      final x = body.center.dx + i * 110 * scale;
      canvas.drawLine(vanish, Offset(x, body.bottom + 40 * scale), gridPaint);
    }
    for (var i = 0; i < 7; i++) {
      final t = math.pow(i / 6, 1.8).toDouble();
      final y = horizon + 8 * scale + t * (body.bottom - horizon);
      canvas.drawLine(Offset(body.left, y), Offset(body.right, y), gridPaint);
    }
    canvas.restore();

    // Horizon haze.
    canvas.drawRect(
      Rect.fromLTRB(body.left, horizon - 60 * scale, body.right, horizon + 60 * scale),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, horizon - 60 * scale),
          Offset(0, horizon + 60 * scale),
          [_violet.withValues(alpha: 0), _violet.withValues(alpha: 0.28), _violet.withValues(alpha: 0)],
          const [0, 0.5, 1],
        ),
    );
  }

  if (mark) {
    // The mark: same geometry as BrandMark (64-unit grid), centred on the tile.
    final unit = 10.2 * scale * markScale;
    final centre = body.center.translate(0, -18 * scale * markScale);
    Offset p(double x, double y) => centre + Offset((x - 32) * unit, (y - 32) * unit);

    void tube(Path path, Color tone, double width) {
      final color = monochrome ? Colors.white : tone;
      final w = width * unit;
      if (monochrome) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 1.3
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = color,
        );
        return;
      }
      Paint stroke(double strokeWidth, Color c, [double blur = 0]) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = c;
        if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
        return paint;
      }

      canvas.drawPath(path, stroke(w * 5, color.withValues(alpha: 0.35), w * 2.6)); // wide halo
      canvas.drawPath(path, stroke(w * 2.2, color.withValues(alpha: 0.75), w * 0.9)); // glow
      canvas.drawPath(path, stroke(w, color)); // tube
      canvas.drawPath(path, stroke(w * 0.26, Color.lerp(color, Colors.white, 0.6)!)); // hot core
    }

    // Countdown ring: the arc a TOTP code has left, with a bright head.
    const start = -80 * math.pi / 180;
    const sweep = 4.67;
    final ringRect = Rect.fromCircle(center: centre, radius: 24 * unit);
    // Faint track for the elapsed part.
    if (!monochrome) {
      canvas.drawArc(
        ringRect,
        start + sweep,
        2 * math.pi - sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 * unit
          ..strokeCap = StrokeCap.round
          ..color = _cyan.withValues(alpha: 0.16),
      );
    }
    tube(Path()..addArc(ringRect, start, sweep), _cyan, 3.5);
    final head = centre + Offset(math.cos(start), math.sin(start)) * 24 * unit;
    if (!monochrome) {
      canvas.drawCircle(
        head,
        5 * unit,
        Paint()
          ..color = _cyan.withValues(alpha: 0.6)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * unit),
      );
    }
    canvas.drawCircle(head, 2.1 * unit, Paint()..color = Colors.white);

    // The "A": magenta chevron, cyan crossbar.
    tube(
      Path()
        ..moveTo(p(22, 46).dx, p(22, 46).dy)
        ..lineTo(p(32, 16).dx, p(32, 16).dy)
        ..lineTo(p(42, 46).dx, p(42, 46).dy),
      _magenta,
      3.4,
    );
    tube(
      Path()
        ..moveTo(p(25.2, 36.5).dx, p(25.2, 36.5).dy)
        ..lineTo(p(38.8, 36.5).dx, p(38.8, 36.5).dy),
      _cyan,
      3.2,
    );
  }

  canvas.restore();

  if (square || !background) return;

  // Neon rim around the tile.
  canvas.drawRRect(
    tile.deflate(3 * scale),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5 * scale
      ..shader = ui.Gradient.linear(
        body.topLeft,
        body.bottomRight,
        [_cyan.withValues(alpha: 0.75), _violet.withValues(alpha: 0.45), _magenta.withValues(alpha: 0.75)],
        const [0, 0.5, 1],
      ),
  );
}

Future<img.Image> render({
  required double inset,
  bool square = false,
  bool background = true,
  bool mark = true,
  double markScale = 1,
  bool monochrome = false,
}) async {
  final recorder = ui.PictureRecorder();
  paintIcon(
    Canvas(recorder),
    inset: inset,
    square: square,
    background: background,
    mark: mark,
    markScale: markScale,
    monochrome: monochrome,
  );
  final image = await recorder.endRecording().toImage(1024, 1024);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return img.Image.fromBytes(
    width: 1024,
    height: 1024,
    bytes: bytes!.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
}

img.Image shrink(img.Image source, int size) => size == source.width
    ? source
    : img.copyResize(source, width: size, height: size, interpolation: img.Interpolation.average);

void main() {
  testWidgets('render app icons', (tester) async {
    await tester.runAsync(() async {
      final mac = await render(inset: 100);
      const macDir = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
      for (final size in [16, 32, 64, 128, 256, 512, 1024]) {
        File('$macDir/app_icon_$size.png').writeAsBytesSync(img.encodePng(shrink(mac, size)));
      }

      final win = await render(inset: 24);
      final ico = img.IcoEncoder().encodeImages([
        for (final s in [256, 128, 64, 48, 32, 24, 16]) shrink(win, s),
      ]);
      File('windows/runner/resources/app_icon.ico').writeAsBytesSync(ico);

      Directory('assets').createSync();
      File('assets/logo-1024.png').writeAsBytesSync(img.encodePng(mac));

      // iOS: full-bleed and opaque (App Store rejects alpha); the system rounds the corners.
      final ios = (await render(inset: 0, square: true)).convert(numChannels: 3);
      const iosDir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
      final contents = jsonDecode(File('$iosDir/Contents.json').readAsStringSync()) as Map<String, dynamic>;
      for (final entry in (contents['images'] as List).cast<Map<String, dynamic>>()) {
        final points = double.parse((entry['size'] as String).split('x').first);
        final factor = int.parse((entry['scale'] as String).replaceAll('x', ''));
        final pixels = (points * factor).round();
        File('$iosDir/${entry['filename']}').writeAsBytesSync(img.encodePng(shrink(ios, pixels)));
      }

      // Android legacy launchers (before adaptive icons): the rounded tile, small margin.
      const res = 'android/app/src/main/res';
      final legacy = await render(inset: 40);
      const densities = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
      for (final MapEntry(key: density, value: px) in densities.entries) {
        File('$res/mipmap-$density/ic_launcher.png').writeAsBytesSync(img.encodePng(shrink(legacy, px)));
      }
      // Adaptive layers (108 dp, xxxhdpi = 432 px). The mark must fit the 66 dp safe circle.
      const layer = 432;
      final back = await render(inset: 0, square: true, mark: false);
      final front = await render(inset: 0, square: true, background: false, markScale: 0.6);
      final mono = await render(inset: 0, square: true, background: false, markScale: 0.6, monochrome: true);
      File('$res/mipmap-xxxhdpi/ic_launcher_background.png').writeAsBytesSync(img.encodePng(shrink(back, layer)));
      File('$res/mipmap-xxxhdpi/ic_launcher_foreground.png').writeAsBytesSync(img.encodePng(shrink(front, layer)));
      File('$res/mipmap-xxxhdpi/ic_launcher_monochrome.png').writeAsBytesSync(img.encodePng(shrink(mono, layer)));
    });
  });
}
