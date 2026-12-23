import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

enum Phase { booting, idle, listening, thinking, speaking, interrupted, error }

double ease(double x) {
  final v = x.clamp(0.0, 1.0);
  return v * v * (3 - 2 * v);
}

const amber = Color(0xffff9d2e);
const tau = 2 * pi;

class Amber extends CustomPainter {
  final AnimationController clock, suit;
  final Phase state;
  final ValueNotifier<double> level;

  Amber(this.clock, this.suit, this.state, this.level)
      : super(repaint: Listenable.merge([clock, suit]));
  @override
  bool shouldRepaint(Amber old) => true;
  @override
  void paint(Canvas c, Size size) {
    final t = (clock.lastElapsedDuration?.inMicroseconds ?? 0) / 1e6;
    final b = state == Phase.booting ? t : 10.0;
    if (b < .48) return;
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.shortestSide / 1000);
    final k = ease(suit.value);
    final energy = level.value;
    final thinking = state == Phase.thinking;
    final tone = state == Phase.error
        ? Colors.redAccent
        : state == Phase.listening
            ? const Color(0xffffce78)
            : amber;
    Paint pen(double a, double w) => Paint()
      ..color = tone.withValues(alpha: a)
      ..strokeWidth = w
      ..style = PaintingStyle.stroke;
    void glow(double r, double a) {
      final box = Rect.fromCircle(center: Offset.zero, radius: r);
      c.drawCircle(
          Offset.zero,
          r,
          Paint()
            ..shader = RadialGradient(colors: [
              tone.withValues(alpha: a),
              tone.withValues(alpha: 0)
            ]).createShader(box));
    }

    c.save();
    final scale = ease((b - .48) / .79) + .085 * exp(-pow((b - 1.14) / .22, 2));
    c.scale(scale);
    glow(540, .14);
    final count = size.width < 120 ? 64 : 192;
    final rows = size.width < 120 ? 6 : 16;
    for (int j = 0; j < 2; j++) {
      final dots = <Offset>[];
      final lines = Path();
      for (int l = 0; l < rows; l++) {
        final u = l / rows;
        for (int i = 0; i <= count; i++) {
          final a = tau * (i + .618 * l) / count + t * (j == 0 ? .066 : -.09);
          final q = 3 * a + 1.6 * t + j * pi;
          final r = 369 +
              30 * cos(q + u * 2.8) +
              (13 + energy * 62 + (thinking ? 12 : 0)) *
                  (sin(5 * a + 2 * t + j * .6) +
                      .62 * cos(8 * a - 2 * t + u) +
                      .36 * sin(13 * a + 3 * t + 2 * u)) +
              5 * sin(19 * a + t + u);
          final p = Offset(r * cos(a), r * sin(a) + 14 * sin(q + 4 * u));
          dots.add(p);
          if (l % 6 == 0) {
            if (i == 0) {
              lines.moveTo(p.dx, p.dy);
            } else {
              lines.lineTo(p.dx, p.dy);
            }
          }
        }
      }
      c.drawPath(lines, pen(.17, 1));
      c.drawPoints(ui.PointMode.points, dots, pen(.58, 2.25));
    }
    c.restore();
    if (b > .85 && k < 1) {
      c.save();
      c.scale(ease((b - .85) * 1.95) *
          (1 - k) *
          (state == Phase.interrupted ? .72 : 1));
      glow(186, .28);
      for (int i = 0; i < 64; i++) {
        final a = tau * i / 64 + t * .15;
        c.drawArc(Rect.fromCircle(center: Offset.zero, radius: 192), a, .078,
            false, pen(.29, 2));
      }
      if (thinking) {
        for (int i = 0; i < 3; i++) {
          c.drawArc(Rect.fromCircle(center: Offset.zero, radius: 155 + i * 9),
              i * 2 + t * (i.isEven ? 3 : -3), 1.6, false, pen(.85, 4));
        }
      }
      final front = Path(), back = Path();
      List<Offset> prev = [];
      for (int y = 0; y <= 18; y++) {
        final h = pi * (y / 18 - .5);
        final row = <Offset>[];
        for (int i = 0; i < 36; i++) {
          final a = tau * (i + .5 * (y % 2)) / 36 + t * .32;
          final r = 122 +
              energy * 32 * sin(h * 6 + t * 7) +
              4 * sin(a * 3 + t) * cos(h);
          final d = r * cos(h) * sin(a);
          final p =
              Offset(r * cos(h) * cos(a), r * sin(h) * cos(.28) - d * sin(.28));
          row.add(p);
          final path = d > 0 ? front : back;
          if (i > 0) {
            path.moveTo(p.dx, p.dy);
            path.lineTo(row[i - 1].dx, row[i - 1].dy);
          }
          if (y > 0) {
            final v = prev[(i + (y.isOdd ? 1 : 35)) % 36];
            path.moveTo(prev[i].dx, prev[i].dy);
            path.lineTo(p.dx, p.dy);
            path.lineTo(v.dx, v.dy);
          }
        }
        front.moveTo(row.last.dx, row.last.dy);
        front.lineTo(row.first.dx, row.first.dy);
        prev = row;
      }
      c.drawPath(back, pen(.19, 1.3));
      c.drawPath(front, pen(.69, 1.65));
      glow(72 + energy * 45, .4);
      c.restore();
    }
    if (b > 2.48 && b < 6.04) word(c, b);
  }

  void word(Canvas c, double t) {
    final text = TextPainter(
        text: const TextSpan(
            text: 'JARVIS',
            style: TextStyle(
                fontSize: 175,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                letterSpacing: 6,
                color: Color(0xffffdb92))),
        textDirection: TextDirection.ltr)
      ..layout();
    final dots = <Offset>[];
    for (int i = -70; i < 70; i += 3) {
      final v = ease((t - 2.48 + .1 * sin(i * 7)) / 2.18) *
          (1 - ease((t - 5.62 + .12 * cos(i * 9)) / .42));
      final x = (3 + (1 - v) * 9) * sin(i * 19 + t * 4);
      c.save();
      c.clipRect(Rect.fromLTWH(-360 + x, i.toDouble(), 720 * v, 2.5));
      text.paint(c, Offset(x - text.width / 2, -text.height / 2));
      c.restore();
      for (int j = 0; j < 14; j++) {
        final s = i * 23 + j * 41.0;
        dots.add(Offset(x - 320 + 320 * v * (1 + sin(s)),
            i + (1 - v) * 125 * cos(s + t * 3)));
      }
    }
    c.drawPoints(
        ui.PointMode.points,
        dots,
        Paint()
          ..color = amber.withValues(
              alpha: ease((t - 2.48) * 4) * ease((6.04 - t) * 4) * .8)
          ..strokeWidth = 3);
    text.dispose();
  }
}

// Stacked, tapered polygon rings. Sort the individual facets in camera space.
class ArmorLayer extends CustomPainter {
  final AnimationController suit;
  final double yaw, zoom;
  ArmorLayer(this.suit, this.yaw, this.zoom) : super(repaint: suit);
  @override
  bool shouldRepaint(ArmorLayer old) => old.yaw != yaw || old.zoom != zoom;
  @override
  void paint(Canvas c, Size size) {
    final k = ease(suit.value);
    if (k == 0) return;
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.shortestSide * zoom / 550);
    c.translate(0, 250);
    final a = yaw, ca = cos(a), sa = sin(a);
    final faces = <(double, List<Offset>)>[];
    (Offset, double) project(double x, double y, double z) {
      final d = z * ca - x * sa;
      return (Offset(x * ca + z * sa, y - d * .04) * (1400 / (1400 - d)), d);
    }

    void plate(double side, List<List<double>> rings, {int n = 12}) {
      var last = <(Offset, double)>[];
      for (final r in rings) {
        final row = List.generate(n, (i) {
          final q = (i + .5) * tau / n;
          return project(side * r[0] + r[2] * sin(q),
              r[1] + (r.length > 5 ? r[5] * cos(q) : 0), r[3] * cos(q) + r[4]);
        });
        if (last.isNotEmpty) {
          for (int i = 0; i < n; i++) {
            final j = (i + 1) % n;
            final vs = [last[i], last[j], row[j], row[i]];
            final path = vs.map((v) => v.$1).toList();
            faces.add((vs.fold<double>(0, (s, v) => s + v.$2) / 4, path));
          }
        }
        last = row;
      }
    }

    plate(
        0,
        [
          [0, -436, 20, 26, 0],
          [0, -422, 43, 42, 0],
          [0, -385, 49, 49, 2],
          [0, -355, 40, 46, 6],
          [0, -333, 24, 30, 15],
          [0, -330, 18, 20, 14]
        ],
        n: 10);
    plate(0, [
      [0, -352, 31, 29, 0],
      [0, -303, 39, 33, 0],
      [0, -293, 60, 42, 0]
    ]);
    plate(0, [
      [0, -315, 56, 45, 0],
      [0, -292, 114, 57, 0],
      [0, -247, 124, 73, 3],
      [0, -208, 103, 59, 0, 18],
      [0, -196, 85, 47, 0, 18]
    ]);
    for (int j = 0; j < 5; j++) {
      final y = -198 + j * 27.0;
      plate(0, [
        [0, y, 92 - j * 4, 53, 0, 17],
        [0, y + 19, 84 - j * 4, 51, 1, 17],
        [0, y + 34, 73 - j * 3, 45, 0, 16]
      ]);
    }
    for (final s in [-1.0, 1.0]) {
      plate(s, [
        [105, -303, 12, 26, 0],
        [123, -288, 39, 47, 0],
        [135, -250, 45, 57, 0],
        [136, -232, 39, 48, 0]
      ]);
      plate(s, [
        [133, -240, 30, 34, 0],
        [141, -201, 35, 43, 0],
        [148, -162, 27, 34, 0],
        [150, -151, 22, 26, 0]
      ]);
      for (int j = 0; j < 3; j++) {
        final y = -264 + j * 24.0;
        plate(
            s,
            [
              [54, y, 45, 14, 48],
              [53, y + 11, 49, 17, 54],
              [52, y + 20, 40, 15, 48]
            ],
            n: 8);
      }
      plate(
          s,
          [
            [26, -408, 12, 10, 27],
            [31, -390, 15, 11, 32],
            [28, -358, 11, 9, 33],
            [19, -339, 8, 6, 29]
          ],
          n: 6);
    }
    faces.sort((x, y) => x.$1.compareTo(y.$1));
    c.save();
    final scan = -465 + 440 * k;
    c.clipRect(Rect.fromLTRB(-400, -480, 400, scan));
    // One depth-ordered mesh for both the plates and their luminous seams.
    final points = <Offset>[];
    final colors = <Color>[];
    final indices = <int>[];
    void quad(Offset a, Offset b, Offset d, Offset e, Color color) {
      final n = points.length;
      points.addAll([a, b, d, e]);
      colors.addAll([color, color, color, color]);
      indices.addAll([n, n + 1, n + 2, n, n + 2, n + 3]);
    }

    for (final f in faces) {
      final vs = f.$2;
      final left = vs[1] - vs[0], right = vs[3] - vs[0];
      final cross = left.dx * right.dy - left.dy * right.dx;
      if (cross <= 0) continue;
      final light = (.36 + f.$1 / 520 + cross / 11000).clamp(.08, 1.0);
      quad(vs[0], vs[1], vs[2], vs[3],
          Color.lerp(const Color(0xff100804), const Color(0xff673207), light)!);
      final edge =
          Color.lerp(const Color(0xffa14508), const Color(0xffffbd5e), light)!;
      for (int j = 0; j < 4; j++) {
        final p = vs[j], q = vs[(j + 1) % 4], d = q - p;
        if (d.distanceSquared < .01) continue;
        final normal = Offset(-d.dy, d.dx) * (.83 / d.distance);
        quad(p - normal, q - normal, q + normal, p + normal, edge);
      }
    }
    final mesh = ui.Vertices(ui.VertexMode.triangles, points,
        colors: colors, indices: indices);
    c.drawVertices(mesh, BlendMode.dst, Paint()..color = Colors.white);
    mesh.dispose();
    if (ca > .2) {
      final p = project(0, -245, 77).$1;
      c.drawCircle(
          p,
          52,
          Paint()
            ..shader = const RadialGradient(
                    colors: [Colors.white, amber, Colors.transparent])
                .createShader(Rect.fromCircle(center: p, radius: 52)));
      c.drawCircle(p, 17, Paint()..color = Colors.white);
      for (final s in [-1.0, 1.0]) {
        c.drawLine(
            project(s * 6, -380, 52).$1,
            project(s * 32, -385, 42).$1,
            Paint()
              ..color = Colors.white
              ..strokeWidth = 5);
      }
    }
    c.restore();
  }
}

class ScanLayer extends CustomPainter {
  final AnimationController clock, suit;
  final double zoom;
  ScanLayer(this.clock, this.suit, this.zoom) : super(repaint: clock);
  @override
  bool shouldRepaint(ScanLayer old) => old.zoom != zoom;
  @override
  void paint(Canvas c, Size size) {
    final k = ease(suit.value);
    if (k == 0) return;
    c.save();
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.shortestSide * zoom / 550);
    c.translate(0, 250);
    final t = (clock.lastElapsedDuration?.inMilliseconds ?? 0) / 1000;
    final y = k < 1 ? -465 + 440 * k : -250 + 185 * sin(t * 1.6);
    c.drawLine(
        Offset(-215, y),
        Offset(215, y),
        Paint()
          ..color = amber
          ..strokeWidth = 1);
    c.restore();
  }
}

class Rail extends CustomPainter {
  const Rail();
  @override
  bool shouldRepaint(Rail old) => false;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width;
    final p = Path()
      ..moveTo(0, 14)
      ..lineTo(8, 14)
      ..lineTo(15, 7)
      ..lineTo(w * .39, 7)
      ..lineTo(w * .39 + 7, 14)
      ..lineTo(w * .61 - 7, 14)
      ..lineTo(w * .61, 7)
      ..lineTo(w - 15, 7)
      ..lineTo(w - 8, 14)
      ..lineTo(w, 14);
    c.drawPath(
        p,
        Paint()
          ..color = const Color(0x90ff9d2e)
          ..style = PaintingStyle.stroke);
    p.lineTo(w, size.height);
    p.lineTo(0, size.height);
    p.close();
    c.drawPath(
        p,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x26ff8a17), Colors.transparent])
              .createShader(Offset.zero & size));
    for (int i = 1; i < 5; i++) {
      c.drawLine(Offset(w * i / 5, 19), Offset(w * i / 5, 62),
          Paint()..color = const Color(0x26ff9d2e));
    }
  }
}
