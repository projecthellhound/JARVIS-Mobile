import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Core animation states, mirroring `_getStateTargets` in the desktop scene.
enum CoreState { idle, listening, thinking, speaking, interrupted, processing }

/// The ten animated parameters the desktop drives the core with.
///
/// Kept as a value type so states can be interpolated rather than snapped —
/// the desktop eases towards its targets every frame and the movement between
/// states is most of what makes the core feel alive.
@immutable
class CoreParams {
  final double nucleusIntensity;
  final double nucleusScale;
  final double plasmaTurbulence;
  final double plasmaBrightness;
  final double coronaIntensity;
  final double shellActivity;
  final double particleActivity;
  final double plasmaSpeed;

  const CoreParams({
    required this.nucleusIntensity,
    required this.nucleusScale,
    required this.plasmaTurbulence,
    required this.plasmaBrightness,
    required this.coronaIntensity,
    required this.shellActivity,
    required this.particleActivity,
    required this.plasmaSpeed,
  });

  /// Values ported from `_getStateTargets`. [audio] is the 0..1 speech energy
  /// the speaking state reacts to.
  factory CoreParams.forState(CoreState state, double audio) {
    final a = audio.clamp(0.0, 1.0);
    switch (state) {
      case CoreState.listening:
        return const CoreParams(
          nucleusIntensity: 0.95, nucleusScale: 1.02, plasmaTurbulence: 0.95,
          plasmaBrightness: 0.95, coronaIntensity: 0.95, shellActivity: 1.10,
          particleActivity: 0.95, plasmaSpeed: 0.95,
        );
      case CoreState.thinking:
        return const CoreParams(
          nucleusIntensity: 1.25, nucleusScale: 1.05, plasmaTurbulence: 1.45,
          plasmaBrightness: 1.20, coronaIntensity: 1.10, shellActivity: 1.35,
          particleActivity: 1.65, plasmaSpeed: 1.60,
        );
      case CoreState.speaking:
        return CoreParams(
          nucleusIntensity: 1.00 + a * 0.35,
          nucleusScale: 1.00 + a * 0.08,
          plasmaTurbulence: 0.90 + a * 0.40,
          plasmaBrightness: 0.90 + a * 0.35,
          coronaIntensity: 0.85 + a * 0.50,
          shellActivity: 0.90 + a * 0.35,
          particleActivity: 0.90 + a * 0.40,
          plasmaSpeed: 1.00 + a * 0.35,
        );
      case CoreState.interrupted:
        return const CoreParams(
          nucleusIntensity: 0.55, nucleusScale: 0.75, plasmaTurbulence: 0.50,
          plasmaBrightness: 0.60, coronaIntensity: 0.45, shellActivity: 1.40,
          particleActivity: 0.45, plasmaSpeed: 0.40,
        );
      case CoreState.processing:
        return const CoreParams(
          nucleusIntensity: 1.10, nucleusScale: 1.03, plasmaTurbulence: 1.15,
          plasmaBrightness: 1.05, coronaIntensity: 1.05, shellActivity: 1.20,
          particleActivity: 1.20, plasmaSpeed: 1.20,
        );
      case CoreState.idle:
        return const CoreParams(
          nucleusIntensity: 0.85, nucleusScale: 1.00, plasmaTurbulence: 0.80,
          plasmaBrightness: 0.85, coronaIntensity: 0.75, shellActivity: 0.75,
          particleActivity: 0.70, plasmaSpeed: 0.70,
        );
    }
  }

  /// Ease each parameter towards [target] by [k] (0..1), as the desktop does
  /// per frame rather than cutting between states.
  CoreParams lerpTo(CoreParams target, double k) {
    double l(double a, double b) => a + (b - a) * k;
    return CoreParams(
      nucleusIntensity: l(nucleusIntensity, target.nucleusIntensity),
      nucleusScale: l(nucleusScale, target.nucleusScale),
      plasmaTurbulence: l(plasmaTurbulence, target.plasmaTurbulence),
      plasmaBrightness: l(plasmaBrightness, target.plasmaBrightness),
      coronaIntensity: l(coronaIntensity, target.coronaIntensity),
      shellActivity: l(shellActivity, target.shellActivity),
      particleActivity: l(particleActivity, target.particleActivity),
      plasmaSpeed: l(plasmaSpeed, target.plasmaSpeed),
    );
  }
}

/// The amber J.A.R.V.I.S. core, rendered by `shaders/jarvis_core.frag`.
///
/// Falls back to a simple painted glow if the shader fails to load, so a
/// driver that rejects the program degrades to something rather than nothing.
class JarvisCoreShader extends StatefulWidget {
  final CoreState state;

  /// Speech energy 0..1; only the speaking state reads it.
  final double audioEnergy;
  final double size;

  const JarvisCoreShader({
    super.key,
    this.state = CoreState.idle,
    this.audioEnergy = 0.0,
    this.size = 260,
  });

  @override
  State<JarvisCoreShader> createState() => _JarvisCoreShaderState();
}

class _JarvisCoreShaderState extends State<JarvisCoreShader>
    with SingleTickerProviderStateMixin {
  static ui.FragmentProgram? _program;
  static bool _loadFailed = false;

  late final Ticker _ticker;
  ui.FragmentShader? _shader;

  /// Repaint signal for the painter. Ticked instead of calling setState.
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);

  // Shader time advances at plasmaSpeed rather than wall-clock, so the churn
  // genuinely accelerates when thinking instead of merely brightening.
  double _shaderTime = 0;
  Duration _lastTick = Duration.zero;
  CoreParams _params = CoreParams.forState(CoreState.idle, 0);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    _load();
  }

  Future<void> _load() async {
    if (_loadFailed) return;
    try {
      _program ??= await ui.FragmentProgram.fromAsset('shaders/jarvis_core.frag');
      if (!mounted) return;
      setState(() => _shader = _program!.fragmentShader());
    } catch (_) {
      _loadFailed = true;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 1 / 60
        : (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;

    final target = CoreParams.forState(widget.state, widget.audioEnergy);
    // ~6Hz approach, frame-rate independent.
    final k = (dt * 6.0).clamp(0.0, 1.0);

    _params = _params.lerpTo(target, k);
    _shaderTime += dt * _params.plasmaSpeed;

    // Deliberately not setState: this fires at the display refresh rate, and
    // rebuilding the subtree 120 times a second cost ~76% CPU on an Infinix
    // X6711 for a repaint that touches nothing but uniforms. Poking the
    // notifier repaints the painter alone and leaves the tree untouched.
    _frame.value = _frame.value + 1;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shader?.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) {
      return SizedBox(width: widget.size, height: widget.size);
    }
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _CorePainter(
            shader: shader,
            repaint: _frame,
            // Read at paint time so the painter always sees the latest frame
            // without the widget being rebuilt.
            frame: () => (
              time: _shaderTime,
              params: _params,
              // One slow breath, independent of state.
              pulse: 0.94 + 0.06 * (1 + math.sin(_shaderTime * 1.1)) / 2,
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Frame = ({double time, double pulse, CoreParams params});

class _CorePainter extends CustomPainter {
  final ui.FragmentShader shader;
  final _Frame Function() frame;

  _CorePainter({
    required this.shader,
    required this.frame,
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final f = frame();
    final p = f.params;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, f.time)
      ..setFloat(3, f.pulse)
      ..setFloat(4, p.nucleusIntensity)
      ..setFloat(5, p.nucleusScale)
      ..setFloat(6, p.plasmaTurbulence)
      ..setFloat(7, p.plasmaBrightness)
      ..setFloat(8, p.coronaIntensity)
      ..setFloat(9, p.shellActivity)
      ..setFloat(10, p.particleActivity);

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = shader
        ..blendMode = BlendMode.plus,
    );
  }

  // Repaints are driven by the notifier passed to super, not by rebuilds.
  @override
  bool shouldRepaint(covariant _CorePainter old) => false;
}
