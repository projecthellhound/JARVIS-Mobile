import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/hud_theme.dart';

/// J.A.R.V.I.S. Central Energy Core Visual for Mobile.
/// Displays the central glowing neural nucleus and exactly two tilted,
/// evolving orbital rings with revolving diamond flare glints.
class JarvisOrbitalCoreWidget extends StatefulWidget {
  final double size;
  final bool isThinking;
  final bool isSpeaking;

  const JarvisOrbitalCoreWidget({
    super.key,
    this.size = 140.0,
    this.isThinking = false,
    this.isSpeaking = false,
  });

  @override
  State<JarvisOrbitalCoreWidget> createState() => _JarvisOrbitalCoreWidgetState();
}

class _JarvisOrbitalCoreWidgetState extends State<JarvisOrbitalCoreWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotationController;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _rotationController,
      builder: (context, child) {
        return CustomPaint(
          size: Size(widget.size, widget.size),
          painter: _OrbitalCorePainter(
            progress: _rotationController.value,
            isThinking: widget.isThinking,
            isSpeaking: widget.isSpeaking,
          ),
        );
      },
    );
  }
}

class _OrbitalCorePainter extends CustomPainter {
  final double progress;
  final bool isThinking;
  final bool isSpeaking;

  _OrbitalCorePainter({
    required this.progress,
    required this.isThinking,
    required this.isSpeaking,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = size.width * 0.16;

    final primaryColor = isThinking
        ? HudTheme.orange
        : (isSpeaking ? HudTheme.cyan : HudTheme.cyan);
    final secondaryColor = isThinking
        ? HudTheme.orangeDim
        : const Color(0xFFFFB84D);

    // ── 1. Central Glowing Energy Nucleus ──
    final nucleusGlowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: 0.95),
          primaryColor.withValues(alpha: 0.75),
          primaryColor.withValues(alpha: 0.20),
          Colors.transparent,
        ],
        stops: const [0.0, 0.35, 0.70, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: baseRadius * 1.5));

    canvas.drawCircle(center, baseRadius * 1.5, nucleusGlowPaint);

    final nucleusCorePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, baseRadius * 0.45, nucleusCorePaint);

    // ── 2. Exactly TWO Revolving Orbital Rings ──

    // Ring 1: Primary orbital ring (Tilted +28 deg, rotating clockwise)
    _drawOrbitalRing(
      canvas: canvas,
      center: center,
      semiMajor: size.width * 0.44,
      semiMinor: size.height * 0.22,
      tiltRad: 28 * math.pi / 180,
      rotAngle: progress * math.pi * 2,
      ringColor: primaryColor.withValues(alpha: 0.75),
      beadColor: Colors.white,
    );

    // Ring 2: Counter-tilted orbital ring (Tilted -38 deg, rotating counter-clockwise)
    _drawOrbitalRing(
      canvas: canvas,
      center: center,
      semiMajor: size.width * 0.40,
      semiMinor: size.height * 0.25,
      tiltRad: -38 * math.pi / 180,
      rotAngle: -progress * math.pi * 2 * 0.85,
      ringColor: secondaryColor.withValues(alpha: 0.65),
      beadColor: const Color(0xFFFFF8E7),
    );
  }

  void _drawOrbitalRing({
    required Canvas canvas,
    required Offset center,
    required double semiMajor,
    required double semiMinor,
    required double tiltRad,
    required double rotAngle,
    required Color ringColor,
    required Color beadColor,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tiltRad);

    final ringRect = Rect.fromCenter(
      center: Offset.zero,
      width: semiMajor * 2,
      height: semiMinor * 2,
    );

    // The orbital track line
    final ringPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    canvas.drawOval(ringRect, ringPaint);

    // Diamond flare glint revolving along the ellipse
    final beadX = semiMajor * math.cos(rotAngle);
    final beadY = semiMinor * math.sin(rotAngle);

    final flareGlow = Paint()
      ..color = ringColor.withValues(alpha: 0.45)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawCircle(Offset(beadX, beadY), 4.5, flareGlow);

    final flareBead = Paint()
      ..color = beadColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(beadX, beadY), 2.2, flareBead);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbitalCorePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isThinking != isThinking ||
        oldDelegate.isSpeaking != isSpeaking;
  }
}
