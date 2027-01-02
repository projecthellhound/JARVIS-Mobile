import 'briefing_display.dart';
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
  final Animation<double>? boot;
  final Phase state;
  final ValueNotifier<double> level;

  final bool demo;
  final String? panel;
  final double panelStart;
  final int? battery;
  Amber(this.clock, this.suit, this.state, this.level,
      {this.boot,
      this.demo = false,
      this.panel,
      this.panelStart = 0,
      this.battery})
      : super(repaint: Listenable.merge([clock, suit, boot]));
  @override
  bool shouldRepaint(Amber old) => true;
  @override
  void paint(Canvas c, Size size) {
    final t = (clock.lastElapsedDuration?.inMicroseconds ?? 0) / 1e6;
    final b =
        state == Phase.booting ? (boot == null ? t : 8.78 * boot!.value) : 10.0;
    if (b < .48) return;
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.shortestSide / 1000);
    final k = ease(suit.value);
    if (k > 0) {
      c.drawCircle(
          Offset.zero,
          495,
          Paint()
            ..shader = RadialGradient(colors: [
              holo.withValues(alpha: .15 * k),
              Colors.transparent
            ]).createShader(const Rect.fromLTRB(-495, -495, 495, 495)));
      if (k >= .24) return;
    }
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
    c.scale(scale * (1 - .96 * ease(k / .24)));
    glow(540, .14);
    // A second shell catches light as the core speaks.
    for (int i = 0; i < 3; i++) {
      final radius = 325.0 + 4 * i + 5 * sin(t + i) + energy * 15;
      c.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: radius),
          t * (i.isEven ? .22 : -.26) + i * 2,
          4.8,
          false,
          pen(.16 + energy * .31, 1.7));
    }
    if (size.shortestSide > 140 && (energy > .03 || state == Phase.listening)) {
      final rays = Path();
      for (var i = 0; i < 72; i++) {
        final angle = tau * i / 72 + .09 * t;
        final start = Offset.fromDirection(angle, 299);
        final tip = Offset.fromDirection(
            angle, 303 + energy * (9 + 22 * pow(sin(i * 1.7 + t * 3), 2)));
        rays.moveTo(start.dx, start.dy);
        rays.lineTo(tip.dx, tip.dy);
      }
      c.drawPath(rays, pen(.22 + energy * .4, 2));
    }
    final count = size.width < 120 ? 64 : 164;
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
    final title = b > 2.46 && b < 6.18;
    final live = panel != null &&
        t >= panelStart &&
        t <
            panelStart +
                (panel == 'return'
                    ? 2.32
                    : panel == 'availability'
                        ? 3
                        : 5) &&
        size.shortestSide > 140;
    final intro = demo &&
        panel == 'availability' &&
        t >= panelStart &&
        t < panelStart + 3;
    if (b > .85 && k < 1 && !title && !live && !intro) {
      c.save();
      c.scale(ease((b - .85) * 1.95) *
          (1 - k) *
          (state == Phase.interrupted ? .72 : 1));
      glow(186, .28);
      if (size.shortestSide > 120) {
        final intensity = state == Phase.listening ? .18 : .07;
        for (int j = 0; j < 3; j++) {
          final wave = (t * .5 + j / 3) % 1;
          final radius = 122 + 186 * wave;
          final path = Path();
          for (int i = 0; i <= 128; i++) {
            final a = tau * i / 128;
            final r = radius + (4 + 28 * energy) * sin(a * 6 + t * 3);
            final point = Offset.fromDirection(a, r);
            if (i == 0) {
              path.moveTo(point.dx, point.dy);
            } else {
              path.lineTo(point.dx, point.dy);
            }
          }
          c.drawPath(path, pen((intensity + .5 * energy) * sin(pi * wave), 3));
        }
      }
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
    if (title) BriefingDisplay.name(c, b);
    if (live && panel == 'return') {
      BriefingDisplay.name(c, 3.86 + t - panelStart);
    } else if (live && panel != 'availability') {
      BriefingDisplay.paint(c, panel!, (t - panelStart) / 5, DateTime.now(),
          battery: battery);
    } else if (intro) {
      final elapsed = t - panelStart;
      final calendar = elapsed >= 1.46;
      BriefingDisplay.paint(c, calendar ? 'date' : 'time',
          calendar ? (elapsed - 1.46) / 1.54 : elapsed / 1.46, DateTime.now());
    }
  }
}

// Armour panels are projected from a shared coordinate system centred on the
// emitter. Depth controls brightness continuously, without swapping opaque faces.
const holo = Color(0xff36dfff);

class ArmorLayer extends CustomPainter {
  final AnimationController suit;
  final double yaw, zoom;
  ArmorLayer(this.suit, this.yaw, this.zoom) : super(repaint: suit);
  @override
  bool shouldRepaint(ArmorLayer old) => old.yaw != yaw || old.zoom != zoom;
  @override
  void paint(Canvas c, Size size) {
    final t = suit.value;
    if (t == 0) return;
    c.save();
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.width / 320 * zoom);
    c.translate(0, 43);
    final ca = cos(yaw), sa = sin(yaw);
    Offset project(double x, double y, double z) {
      // The faceplate is long and the waist tapers under the breastplate.
      final head = ease((-y - 70) / 30);
      final waist = ease(y / 85);
      x *= .75 + .11 * head - .10 * waist;
      y = y < -70
          ? -70 + (y + 70) * 1.25
          : y > 0
              ? y * .74
              : y;
      z *= .86;
      final depth = z * ca - x * sa;
      return Offset(x * ca + z * sa, y) * (950 / (950 - depth));
    }

    final parts = <(double, Path, double, bool)>[];
    void panel(double side, List<double> xyz,
        {double light = .55, bool close = true}) {
      final path = Path();
      double depth = 0;
      for (int i = 0; i < xyz.length; i += 3) {
        final x = xyz[i] * side, y = xyz[i + 1], z = xyz[i + 2];
        final p = project(x, y, z);
        depth += z * ca - x * sa;
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      if (close) path.close();
      parts.add((depth * 3 / xyz.length, path, light, close));
    }

    for (final s in [-1.0, 1.0]) {
      // The spine and scapular covers keep the silhouette legible at the rear.
      panel(
          s,
          [
            0,
            -78,
            -52,
            20,
            -70,
            -55,
            35,
            -48,
            -57,
            27,
            20,
            -58,
            14,
            64,
            -48,
            0,
            74,
            -47
          ],
          light: .72);
      panel(
          s,
          [
            18,
            -52,
            -55,
            62,
            -62,
            -44,
            105,
            -42,
            -35,
            86,
            -14,
            -48,
            46,
            12,
            -56,
            26,
            -6,
            -57
          ],
          light: .85);
      panel(
          s,
          [
            0,
            -159,
            -31,
            22,
            -151,
            -38,
            34,
            -128,
            -35,
            28,
            -96,
            -31,
            0,
            -87,
            -44
          ],
          light: .82);
      for (int j = 0; j < 6; j++) {
        final y = -49.0 + 16 * j;
        panel(s, [0, y, -64, 14, y + 5, -62, 11, y + 14, -62, 0, y + 10, -64],
            light: .76);
      }
      // Rear shell, ribs and collar
      for (final z in [-1.0, 1.0]) {
        panel(
            s,
            [
              0,
              -78,
              -48 * z,
              57,
              -61,
              -40 * z,
              102,
              -46,
              -28 * z,
              90,
              31,
              -38 * z,
              50,
              81,
              -44 * z,
              0,
              84,
              -46 * z
            ],
            light: .28);
        panel(s, [
          0,
          -98,
          28 * z,
          34,
          -103,
          18 * z,
          48,
          -70,
          10 * z,
          25,
          -55,
          43 * z,
          0,
          -57,
          45 * z
        ]);
        for (int j = 0; j < 4; j++) {
          final y = 16.0 + j * 16;
          panel(
              s,
              [
                35,
                y,
                56 * z,
                94,
                y - 27,
                28 * z,
                82,
                y - 2,
                31 * z,
                48,
                y + 23,
                42 * z,
                31,
                y + 15,
                53 * z
              ],
              light: .35);
        }
      }
      panel(
          s,
          [
            116,
            -20,
            15,
            160,
            0,
            13,
            156,
            53,
            6,
            134,
            76,
            18,
            114,
            62,
            29,
            107,
            8,
            32
          ],
          light: .25);
      // Segmented shoulder cup and arm
      panel(s, [
        77,
        -54,
        -31,
        105,
        -58,
        -41,
        151,
        -41,
        -29,
        169,
        -7,
        0,
        148,
        0,
        42,
        108,
        -20,
        47,
        85,
        -38,
        39
      ]);
      panel(s, [
        84,
        -54,
        28,
        110,
        -65,
        13,
        148,
        -54,
        11,
        169,
        -27,
        14,
        179,
        8,
        0,
        160,
        13,
        28,
        129,
        -9,
        41,
        98,
        -17,
        37
      ]);
      panel(
          s,
          [
            103,
            -51,
            37,
            114,
            -59,
            29,
            142,
            -49,
            26,
            155,
            -33,
            30,
            132,
            -33,
            44
          ],
          light: .75);
      panel(s,
          [155, -27, 27, 165, 4, 26, 144, 0, 37, 127, -20, 44, 132, -29, 43]);
      for (int i = 0; i < 3; i++) {
        final y = i * 19.0;
        panel(
            s,
            [
              109,
              y - 16,
              32,
              132,
              y - 11,
              41,
              158,
              y + 12,
              20,
              151,
              y + 28,
              22,
              132,
              y + 9,
              42,
              111,
              y + 5,
              34
            ],
            light: .34);
      }
      // Sternum, layered breastplate and neck
      panel(s, [
        0,
        -56,
        48,
        38,
        -61,
        43,
        77,
        -72,
        19,
        110,
        -53,
        34,
        92,
        -17,
        55,
        54,
        -2,
        68,
        0,
        -13,
        67
      ]);
      panel(
          s,
          [
            0,
            -45,
            68,
            42,
            -45,
            66,
            58,
            -60,
            53,
            93,
            -56,
            42,
            107,
            -37,
            38,
            76,
            -2,
            68,
            43,
            17,
            70,
            0,
            25,
            68
          ],
          light: .74);
      panel(s, [
        0,
        29,
        69,
        64,
        12,
        66,
        92,
        -9,
        48,
        63,
        42,
        53,
        38,
        77,
        52,
        0,
        75,
        52
      ]);
      panel(s, [0, -42, 72, 35, -42, 71, 55, -6, 72, 33, 40, 71, 0, 40, 72],
          light: .8);
      panel(s, [
        38,
        -76,
        38,
        53,
        -84,
        24,
        93,
        -64,
        24,
        66,
        -64,
        42,
        43,
        -45,
        57,
        17,
        -47,
        56
      ]);
      for (int j = 0; j < 3; j++) {
        final y = -86.0 + j * 10;
        panel(s, [
          0,
          y,
          48,
          26,
          y - 5,
          47,
          35,
          y - 13,
          32,
          37,
          y - 5,
          33,
          27,
          y + 3,
          49,
          0,
          y + 7,
          49
        ]);
      }
      // Crown, temple, sculpted cheek, chin and brow
      panel(s, [
        0,
        -168,
        -24,
        32,
        -159,
        -25,
        48,
        -133,
        -7,
        42,
        -92,
        -13,
        24,
        -76,
        -28,
        0,
        -79,
        -39
      ]);
      panel(s, [
        0,
        -169,
        18,
        26,
        -164,
        20,
        43,
        -151,
        11,
        49,
        -114,
        9,
        40,
        -90,
        17,
        18,
        -70,
        32,
        0,
        -70,
        43
      ]);
      panel(s,
          [0, -168, 24, 24, -164, 25, 35, -154, 34, 29, -122, 44, 0, -116, 52],
          light: .76);
      panel(s, [0, -162, 38, 19, -159, 37, 13, -143, 47, 0, -143, 48]);
      panel(s, [0, -143, 49, 12, -143, 48, 7, -123, 52, 0, -120, 53]);
      panel(s, [
        33,
        -153,
        33,
        43,
        -144,
        21,
        44,
        -117,
        26,
        38,
        -102,
        36,
        30,
        -116,
        47
      ]);
      panel(
          s,
          [
            0,
            -115,
            55,
            38,
            -117,
            40,
            32,
            -100,
            42,
            22,
            -87,
            43,
            15,
            -82,
            49,
            0,
            -81,
            52
          ],
          light: .75);
      panel(s, [
        38,
        -109,
        37,
        45,
        -116,
        21,
        39,
        -90,
        23,
        24,
        -74,
        34,
        19,
        -82,
        46,
        28,
        -91,
        42
      ]);
      panel(s, [0, -89, 54, 16, -89, 50, 23, -81, 45, 16, -71, 46, 0, -70, 49],
          light: .82);
      panel(s, [0, -85, 56, 12, -85, 53, 16, -81, 50, 0, -81, 55]);
      panel(s, [0, -78, 53, 15, -78, 51, 11, -73, 51, 0, -73, 52]);
      for (int j = 0; j < 4; j++) {
        final y = -119.0 + j * 8;
        panel(s, [46, y, 16, 49, y, -7, 47, y + 6, -8, 45, y + 6, 15],
            light: .45);
      }
    }

    final rise = ease((t - .08) / .92);
    final front = project(0, 0, 78);
    final radius = 20 + 260 * rise;
    c.save();
    c.clipPath(Path()..addOval(Rect.fromCircle(center: front, radius: radius)));
    c.clipRect(Rect.fromLTRB(-210, -26 - 195 * rise, 210, 95));
    // Paint the silhouette once, then draw translucent seams. Sorting filled
    // plates by their centroids caused panels to pop at grazing angles.
    final shell = Paint()..color = const Color(0xff00131b);
    for (final part in parts) {
      if (part.$4) c.drawPath(part.$2, shell);
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .82
      ..strokeJoin = StrokeJoin.round;
    for (final part in parts) {
      final light = ease((part.$1 + 10) / 72);
      stroke.color = holo.withValues(alpha: part.$3 * (.035 + .88 * light));
      c.drawPath(part.$2, stroke);
    }
    // The glint is clipped by the same reveal as the plates. It moves
    // with the projected geometry during pinch, rotation and collapse.
    if (rise > 0 && rise < 1) {
      final light = sin(pi * rise);
      final y = -26 - 195 * rise;
      final beam = Rect.fromLTWH(-150, y, 300, 15);
      c.drawRect(
          beam,
          Paint()
            ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  holo.withValues(alpha: .32 * light),
                  holo.withValues(alpha: 0)
                ]).createShader(beam));
      c.drawLine(
          Offset(-150, y + .5),
          Offset(150, y + .5),
          Paint()
            ..color = const Color(0xffcbffff).withValues(alpha: .86 * light)
            ..strokeWidth = 1);
    }
    final visibility = ease((ca - .06) / .42);
    if (visibility > 0) {
      if (visibility < 1) {
        c.saveLayer(
            null, Paint()..color = Colors.white.withValues(alpha: visibility));
      }
      final seam = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .55
        ..color = holo.withValues(alpha: .52);
      for (final side in [-1.0, 1.0]) {
        void trace(List<double> points, double z) {
          final path = Path();
          for (int i = 0; i < points.length; i += 2) {
            final p = project(side * points[i], points[i + 1], z);
            if (i == 0) {
              path.moveTo(p.dx, p.dy);
            } else {
              path.lineTo(p.dx, p.dy);
            }
          }
          c.drawPath(path, seam);
        }

        trace([0, -139, 12, -139, 19, -155, 27, -153, 32, -124, 37, -121], 47);
        trace([35, -112, 32, -105, 27, -101, 22, -92, 18, -89, 12, -94, 0, -94],
            47);
        trace([40, -113, 36, -102, 31, -94, 26, -81, 20, -76, 15, -73], 36);
        trace([42, -78, 29, -68, 22, -54, 0, -54], 50);
        trace([92, -57, 75, -58, 64, -50, 59, -35, 49, -35, 36, -43], 64);
        trace([105, -41, 89, -38, 78, -25, 59, -2, 45, 17, 32, 42, 0, 42], 70);
        trace([110, -19, 100, -22, 88, -9, 75, 12, 64, 38, 53, 70], 55);
        for (int j = 0; j < 3; j++) {
          final x = 92.0 + j * 7;
          trace([x, 0, x - 17, 28, x - 22, 65], 48);
          final y = -45.0 + 10 * j;
          trace([112, y, 135, y + 1, 151, y + 10, 164, y + 26], 42);
        }
        trace(
            [53, -72, 67, -69, 74, -57, 115, -52, 123, -59, 141, -54, 149, -41],
            34);
        trace([
          104,
          -41,
          113,
          -39,
          137,
          -15,
          141,
          -5,
          135,
          3,
          122,
          -2,
          101,
          -23,
          104,
          -41
        ], 50);
        for (final stud in [
          (44.0, -64.0),
          (27.0, -59.0),
          (112.0, -32.0),
          (123.0, -20.0),
          (134.0, -9.0)
        ]) {
          final p = project(side * stud.$1, stud.$2, 51);
          c.drawCircle(p, 2.4, seam);
          c.drawCircle(p, .9, seam);
        }
      }
      for (final side in [-1.0, 1.0]) {
        final a = project(side * 5, -115, 56), b = project(side * 33, -119, 43);
        final eye = Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..lineTo(b.dx, b.dy + 4)
          ..lineTo(a.dx, a.dy + 2)
          ..close();
        c.drawPath(
            eye,
            Paint()
              ..color = holo
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
        c.drawPath(eye, Paint()..color = const Color(0xff69ebfa));
      }
      if (visibility < 1) c.restore();
    }
    c.restore();
    // The emitter is mounted on the breastplate. The rear shell is solid.
    if (visibility == 0) {
      c.restore();
      return;
    }
    if (visibility < 1) {
      c.saveLayer(
          null, Paint()..color = Colors.white.withValues(alpha: visibility));
    }
    final p = front;
    c.translate(p.dx, p.dy);
    c.scale(ca * .87 * ease(t * 6), .87 * ease(t * 6));
    c.drawCircle(
        Offset.zero,
        67,
        Paint()
          ..shader = const RadialGradient(
                  colors: [Color(0xbb00ceff), Color(0x000078cc)])
              .createShader(const Rect.fromLTRB(-67, -67, 67, 67)));
    c.drawCircle(Offset.zero, 41, Paint()..color = const Color(0xff021923));
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = holo;
    for (final r in [18.0, 22.0, 28.0, 40.0, 43.0]) {
      c.drawCircle(Offset.zero, r, pen..strokeWidth = .8);
    }
    for (int i = 0; i < 48; i++) {
      c.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: 34),
          -pi / 2 + i * tau / 48,
          .103,
          false,
          pen
            ..strokeWidth = 6
            ..color = (i / 48 <= t ? holo : const Color(0xff12475b)));
    }
    final core = Path()
      ..moveTo(-14, -8)
      ..lineTo(14, -8)
      ..lineTo(0, 15)
      ..close();
    c.drawPath(
        core,
        Paint()
          ..color = holo
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    for (int ring = 0; ring < 3; ring++) {
      c.drawCircle(
          Offset.zero,
          3.0 + ring * 2,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .9
            ..color = Colors.white);
    }
    c.drawPath(
        core,
        pen
          ..strokeWidth = 1.8
          ..color = Colors.white);
    if (visibility < 1) c.restore();
    c.restore();
  }
}

class ScanLayer extends CustomPainter {
  final AnimationController clock, suit;
  final double zoom;
  ScanLayer(this.clock, this.suit, this.zoom)
      : super(repaint: Listenable.merge([clock, suit]));
  @override
  bool shouldRepaint(ScanLayer old) => old.zoom != zoom;
  @override
  void paint(Canvas c, Size size) {
    final k = suit.value;
    if (k == 0) return;
    final t = (clock.lastElapsedDuration?.inMilliseconds ?? 0) / 1000;
    c.save();
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.width / 320);
    final ink = Paint()
      ..color = holo.withValues(alpha: .38 * k)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65;
    final dots = <Offset>[];
    for (int i = 0; i < 400; i++) {
      final x = sin(i * 13.12 + t * .14) * 175;
      final y =
          147 + sin(i * 5 + t) * 5 + sin(x / 38 + t) * 3 + cos(i * 67) * 3;
      dots.add(Offset(x, y));
    }
    c.drawPoints(
        ui.PointMode.points,
        dots,
        Paint()
          ..color = holo.withValues(alpha: .36 * k)
          ..strokeWidth = 1.2);
    c.drawLine(const Offset(-118, 120), const Offset(-31, 64), ink);
    c.drawLine(const Offset(-118, 120), const Offset(-67, 51), ink);
    c.translate(0, 11);
    const box = Rect.fromLTWH(-121, 109, 242, 26);
    c.drawRect(box, Paint()..color = const Color(0xee001820));
    c.drawRect(box, ink);
    c.drawLine(const Offset(-120, 134), Offset(-120 + 240 * k, 134),
        ink..strokeWidth = 1.5);
    for (final align in [false, true]) {
      final title = TextPainter(
          text: TextSpan(
              text: align ? '${(100 * k).toStringAsFixed(1)}%' : 'POWER LEVEL',
              style: const TextStyle(
                  color: Color(0xffacfcff),
                  fontSize: 13,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w500)),
          textDirection: TextDirection.ltr)
        ..layout();
      title.paint(
          c, Offset(align ? 110 - title.width : -110, 122 - title.height / 2));
      title.dispose();
    }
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

// The dock and its enlarged boot glyph share the same helmet outline.
class HelmetGlyph extends CustomPainter {
  const HelmetGlyph();
  @override
  bool shouldRepaint(HelmetGlyph old) => false;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, 0);
    canvas.scale(size.width / 32, size.height / 36);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeJoin = StrokeJoin.round
      ..color = amber;
    for (final side in [1.0, -1.0]) {
      canvas.save();
      canvas.scale(side, 1);
      canvas.drawPath(
          Path()
            ..moveTo(0, 1)
            ..lineTo(6, 1)
            ..lineTo(11, 4)
            ..lineTo(13, 10)
            ..lineTo(13, 20)
            ..lineTo(10, 28)
            ..lineTo(6, 34)
            ..lineTo(0, 34),
          line);
      canvas.drawPath(
          Path()
            ..moveTo(0, 8)
            ..lineTo(4, 8)
            ..lineTo(6, 1)
            ..moveTo(0, 16)
            ..lineTo(3, 15)
            ..lineTo(3, 8)
            ..moveTo(11, 5)
            ..lineTo(10, 14)
            ..lineTo(12, 17)
            ..lineTo(8, 23)
            ..lineTo(6, 29)
            ..lineTo(4, 26)
            ..lineTo(0, 26)
            ..moveTo(0, 29)
            ..lineTo(4, 29)
            ..lineTo(6, 33),
          line);
      canvas.drawPath(
          Path()
            ..moveTo(1, 17)
            ..lineTo(11, 15)
            ..lineTo(9, 18.5)
            ..lineTo(2, 19.2)
            ..close(),
          Paint()..color = const Color(0xffffda8c));
      canvas.restore();
    }
  }
}
