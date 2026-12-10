import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import 'fish_audio_stream_service.dart';

/// Continuous playback of PCM as it arrives.
///
/// Replaces the previous arrangement, which wrote each synthesised chunk to a
/// temporary MP3 and started a fresh Android MediaPlayer for it. That cost a
/// decoder spin-up per sentence and left an audible seam between them, because
/// nothing can be queued behind a player that does not exist yet.
///
/// SoLoud instead keeps one stream open and accepts raw samples, so chunk
/// boundaries stop being playback boundaries. Its defaults — 24000 Hz, mono,
/// s16le — are exactly what Fish Audio's live socket returns, so the bytes go
/// in untouched.
class PcmPlayer {
  SoLoud? _engine;
  AudioSource? _stream;
  SoundHandle? _handle;
  bool _ended = false;

  /// Smoothed loudness of what is currently playing, 0..1.
  ///
  /// Exposed so the core can react to the actual voice instead of a constant.
  final ValueNotifier<double> amplitude = ValueNotifier<double>(0);

  StreamSubscription<AudioVisualizationData>? _vizSub;
  double _smoothed = 0;

  bool get isPlaying => _handle != null;

  /// Brings the engine up. Safe to call repeatedly.
  Future<bool> ensureInitialised() async {
    if (_engine != null && _engine!.isInitialized) return true;
    try {
      final engine = SoLoud.instance;
      if (!engine.isInitialized) {
        // Match the source material rather than resampling every buffer.
        await engine.init(
          sampleRate: kFishPcmSampleRate,
          channels: Channels.mono,
          bufferSize: 1024,
        );
      }
      // Wave only: the core needs loudness, not a spectrum, and computing FFT
      // bins every packet would be work thrown away.
      engine.setVisualizationEnabled(
        true,
        windowSize: 256,
        kind: VisualizationKind.wave,
      );
      _engine = engine;
      _listenForAmplitude(engine);
      return true;
    } catch (e) {
      debugPrint('[PcmPlayer] init failed: $e');
      return false;
    }
  }

  /// Opens a stream for one spoken turn.
  Future<bool> beginTurn() async {
    if (!await ensureInitialised()) return false;
    await stop();
    _ended = false;
    try {
      _stream = _engine!.setBufferStream(
        sampleRate: kFishPcmSampleRate,
        channels: Channels.mono,
        format: BufferType.s16le,
        // Hold a modest ceiling: a single reply is seconds of speech, and an
        // unbounded buffer on a phone is a leak waiting to happen.
        maxBufferSizeDuration: const Duration(minutes: 2),
        bufferingType: BufferingType.released,
        // Start speaking as soon as there is anything worth hearing rather
        // than waiting for a comfortable cushion.
        bufferingTimeNeeds: 0.15,
      );
      return true;
    } catch (e) {
      debugPrint('[PcmPlayer] could not open stream: $e');
      _stream = null;
      return false;
    }
  }

  /// Feeds samples. The first call starts playback.
  Future<void> feed(Uint8List pcm) async {
    final engine = _engine;
    final stream = _stream;
    if (engine == null || stream == null || _ended || pcm.isEmpty) return;

    try {
      engine.addAudioDataStream(stream, pcm);
      // play() is synchronous: it returns a handle, not a future.
      _handle ??= engine.play(stream);
    } catch (e) {
      debugPrint('[PcmPlayer] feed failed: $e');
    }
  }

  /// No more audio is coming; let what is buffered finish.
  void endOfSpeech() {
    final engine = _engine;
    final stream = _stream;
    if (engine == null || stream == null || _ended) return;
    _ended = true;
    try {
      engine.setDataIsEnded(stream);
    } catch (e) {
      debugPrint('[PcmPlayer] end failed: $e');
    }
  }

  /// Waits for playback to drain. Returns early if interrupted.
  Future<void> waitUntilDone() async {
    final engine = _engine;
    while (_handle != null && engine != null) {
      final h = _handle;
      if (h == null) break;
      bool stillGoing;
      try {
        stillGoing = engine.getIsValidVoiceHandle(h);
      } catch (_) {
        break;
      }
      if (!stillGoing) break;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    _resetAmplitude();
  }

  /// Barge-in. Silence is immediate — the buffered remainder is discarded
  /// rather than allowed to play out.
  Future<void> stop() async {
    _resetAmplitude();
    final engine = _engine;
    final handle = _handle;
    _handle = null;
    _ended = true;

    if (engine != null && handle != null) {
      try {
        await engine.stop(handle);
      } catch (_) {}
    }
    final stream = _stream;
    _stream = null;
    if (engine != null && stream != null) {
      try {
        await engine.disposeSource(stream);
      } catch (_) {}
    }
    amplitude.value = 0;
  }

  /// The engine pushes visualization packets as it mixes, so loudness is read
  /// from that rather than polled — no timer, and no sampling a buffer at a
  /// cadence unrelated to when it actually changes.
  void _listenForAmplitude(SoLoud engine) {
    _vizSub?.cancel();
    _vizSub = engine.audioVisualizationEvents.listen(
      (data) {
        if (_handle == null) return;
        final wave = data.waveData;
        if (wave == null || wave.isEmpty) return;

        // RMS tracks perceived loudness far better than peak, and does not
        // flicker on transients the way a maximum does.
        var sum = 0.0;
        var n = 0;
        for (final v in wave) {
          if (v.isNaN) continue;
          sum += v * v;
          n++;
        }
        if (n == 0) return;

        // Speech sits low in the range; lift it so the core visibly moves.
        final scaled = (math.sqrt(sum / n) * 3.2).clamp(0.0, 1.0);
        // Ease towards it: raw RMS per packet is jittery enough to make the
        // core strobe rather than breathe.
        _smoothed = _smoothed * 0.6 + scaled * 0.4;
        amplitude.value = _smoothed;
      },
      onError: (Object _) {
        // Visualization is cosmetic; never let it break playback.
      },
    );
  }

  void _resetAmplitude() {
    _smoothed = 0;
    amplitude.value = 0;
  }

  void dispose() {
    _vizSub?.cancel();
    _vizSub = null;
    stop();
    amplitude.dispose();
  }
}
