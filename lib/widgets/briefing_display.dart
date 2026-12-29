import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/clock_format.dart';

/// The dial, date and name use the same 1000-unit coordinates as the orb.
class BriefingDisplay {
  static const ink = Color(0xffffe6b3);
  static const gold = Color(0xffffac36);
  static const tau = 2 * pi;
  static double ease(double x) {
    final v = x.clamp(0.0, 1.0);
    return v * v * (3 - 2 * v);
  }

  // Custom, forward-leaning display lettering. The scan stays inside the
  // glyph outlines so no debris is left in the negative space.
  static final Path letters = _letters();
  static Path _letters() {
    final p = Path()..fillType = PathFillType.evenOdd;
    void polygon(List<double> a) {
      p.moveTo(a[0], a[1]);
      for (int i = 2; i < a.length; i += 2) {
        p.lineTo(a[i], a[i + 1]);
      }
      p.close();
    }

    polygon([0, 90, 17, 71, 42, 71, 49, 64, 49, 0, 74, 0, 74, 74, 57, 90]);
    polygon([
      77,
      90,
      116,
      0,
      148,
      0,
      162,
      90,
      136,
      90,
      133,
      70,
      110,
      70,
      119,
      52,
      130,
      52,
      126,
      23,
      99,
      90
    ]);
    polygon([
      174,
      90,
      174,
      0,
      238,
      0,
      252,
      13,
      252,
      43,
      235,
      58,
      256,
      90,
      226,
      90,
      202,
      45,
      222,
      45,
      228,
      39,
      228,
      23,
      224,
      19,
      198,
      19,
      198,
      90
    ]);
    polygon([258, 0, 285, 0, 305, 62, 328, 0, 354, 0, 317, 90, 290, 90]);
    polygon([357, 90, 357, 0, 382, 0, 382, 90]);
    polygon([
      391,
      90,
      399,
      70,
      452,
      70,
      457,
      64,
      457,
      59,
      452,
      54,
      410,
      54,
      397,
      41,
      397,
      16,
      413,
      0,
      484,
      0,
      476,
      20,
      426,
      20,
      421,
      25,
      421,
      30,
      426,
      35,
      468,
      35,
      481,
      48,
      481,
      74,
      465,
      90
    ]);
    return p;
  }

  static void name(Canvas c, double t) {
    final sweep = t < 3.84;
    final x =
        sweep ? -480 + 930 * (t - 2.46) / 1.28 : -360 + 770 * (t - 3.86) / 1.38;
    final left = sweep ? x - 120 : -400 + 810 * ease((t - 5.73) / .45);
    final right = sweep ? x + 120 : x;
    if (right <= left || right < -360 || left > 360) return;
    c.save();
    c.clipRect(Rect.fromLTRB(left, -90, right, 90));
    c.transform(Matrix4.skewX(-.31).storage);
    c.scale(1.30, 1.12);
    c.translate(-242, -45);
    c.drawPath(
        letters,
        Paint()
          ..color = gold.withValues(alpha: .44)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    c.drawPath(
        letters,
        Paint()
          ..shader = const LinearGradient(
                  colors: [gold, ink, gold], stops: [0, .48, 1])
              .createShader(const Rect.fromLTWH(0, 0, 484, 90)));
    c.clipPath(letters);
    final lines = Paint()
      ..strokeWidth = 1.35
      ..color = const Color(0x95381704);
    for (int i = 0; i < 29; i++) {
      final y = (i * 3.25 + t * 13) % 93;
      c.drawLine(Offset(0, y), Offset(484, y), lines);
    }
    final edge = min(484.0, right / 1.3 + 242);
    c.drawRect(Rect.fromLTWH(edge - 26, 0, 26, 90),
        Paint()..color = Colors.white.withValues(alpha: .38));
    c.restore();
  }

  static void _type(Canvas c, String s, double x, double y, double font,
      {double tracking = 1,
      FontWeight weight = FontWeight.w300,
      Color color = ink}) {
    final label = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
            text: s,
            style: TextStyle(
                fontSize: font,
                fontWeight: weight,
                letterSpacing: tracking,
                color: color,
                fontFeatures: const [ui.FontFeature.tabularFigures()])))
      ..layout();
    label.paint(c, Offset(x - label.width / 2, y - label.height / 2));
    label.dispose();
  }

  static void paint(Canvas c, String mode, double u, DateTime now,
      {int? battery}) {
    if (u <= 0 || u >= 1) return;
    final enter = ease(u / .24), leave = ease((1 - u) / .19);
    final open = enter * leave;
    if (open < .01) return;
    c.save();
    c.scale(.32 + .68 * open);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = gold.withValues(alpha: .8)
      ..strokeWidth = 3;
    c.drawCircle(Offset.zero, 245, Paint()..color = const Color(0xf2090704));
    for (int i = 0; i < 3; i++) {
      final r = 245.0 + 11 * i;
      pen
        ..color = ink.withValues(alpha: .88 - .26 * i)
        ..strokeWidth = i == 0 ? 5 : 2;
      c.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: r),
          u * tau * (i.isEven ? 1 : -1) + i,
          open * tau * (.74 - .11 * i),
          false,
          pen);
    }
    for (int i = 0; i < 60 * open; i++) {
      final a = i * tau / 60 - pi / 2;
      pen
        ..color = i == now.second
            ? ink
            : gold.withValues(alpha: i % 5 == 0 ? .8 : .32)
        ..strokeWidth = i == now.second ? 6 : 2;
      c.drawLine(Offset.fromDirection(a, i % 5 == 0 ? 208 : 219),
          Offset.fromDirection(a, 231), pen);
    }
    pen
      ..strokeWidth = 2
      ..color = gold.withValues(alpha: .65);
    if (mode == 'date') {
      const months = [
        'JAN',
        'FEB',
        'MAR',
        'APR',
        'MAY',
        'JUN',
        'JUL',
        'AUG',
        'SEP',
        'OCT',
        'NOV',
        'DEC'
      ];
      const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      c.translate(0, 85 * (1 - enter) - 64 * (1 - leave));
      final rect =
          Rect.fromCenter(center: Offset.zero, width: 400, height: 206);
      final turn = ease(u / .56);
      c.save();
      c.translate(0, -30 * (1 - turn));
      c.scale(.84 + .16 * turn, .82 + .18 * turn);
      c.drawRect(rect.shift(const Offset(16, -15)), pen);
      c.drawRect(rect.shift(const Offset(8, -7)), pen);
      c.drawRect(rect, Paint()..color = const Color(0xff1c1208));
      c.drawRect(rect, pen);
      c.drawLine(const Offset(-10, -103), const Offset(-10, 103), pen);
      _type(c, months[now.month - 1], -103, -68, 33, tracking: 5);
      c.save();
      c.clipRect(const Rect.fromLTWH(-199, -46, 185, 147));
      final n = 1 + (now.day - 1) * turn;
      for (final d in [n.floor(), n.floor() + 1]) {
        _type(c, '$d', -105, 24 + (d - n) * 145, 124, weight: FontWeight.w200);
      }
      c.restore();
      _type(c, '${now.year}', 93, -54, 39, tracking: 4);
      _type(c, days[now.weekday - 1], 93, 6, 40,
          weight: FontWeight.w500, color: gold);
      for (int i = 0; i < 7; i++) {
        c.drawRect(
            Rect.fromLTWH(17 + i * 22, 62, 14, 8),
            Paint()
              ..color =
                  i == now.weekday - 1 ? ink : gold.withValues(alpha: .25));
      }
      c.restore();
    } else if (mode == 'system') {
      _type(c, 'SYSTEM', 0, -97, 26, tracking: 7);
      final charge = battery;
      _type(c, charge == null ? 'SCAN' : '$charge%', 0, -5, 90);
      _type(c, charge == null ? 'DEVICE' : 'BATTERY', 0, 82, 25,
          tracking: 5, color: gold);
      if (charge != null) {
        c.drawArc(Rect.fromCircle(center: Offset.zero, radius: 192), -pi / 2,
            tau * charge / 100 * enter, false, pen..strokeWidth = 9);
      }
    } else {
      final parts = clock12(now).split(' ');
      for (final sign in [-1, 1]) {
        final y = sign * 73.0;
        c.drawLine(Offset(-322 * open, y), Offset(322 * open, y), pen);
      }
      c.save();
      c.clipRect(const Rect.fromLTWH(-214, -70, 428, 140));
      final text = parts.first.padLeft(5);
      for (int i = 0; i < text.length; i++) {
        final slide = ease((u - .028 * i) / .26);
        _type(c, text[i], -157 + 55.0 * i, 95 * (1 - slide), 96,
            weight: FontWeight.w200);
      }
      _type(c, parts.last, 154, -26, 32, weight: FontWeight.w500);
      _type(c, now.second.toString().padLeft(2, '0'), 154, 24, 40, color: gold);
      c.restore();
    }
    c.restore();
  }
}

class Nameplate extends CustomPainter {
  const Nameplate();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.transform(Matrix4.skewX(-.31).storage);
    canvas.scale(size.width / 520);
    canvas.translate(-242, -45);
    canvas.drawPath(
        BriefingDisplay.letters, Paint()..color = BriefingDisplay.gold);
    canvas.restore();
  }

  @override
  bool shouldRepaint(Nameplate oldDelegate) => false;
}
