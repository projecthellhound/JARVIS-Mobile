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
  double gain = 1;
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
  Future<bool>? _initializing;
  Future<bool> ensureInitialised() =>
      _initializing ??= _initialize().whenComplete(() => _initializing = null);

  Future<bool> _initialize() async {
    if (_engine != null && _engine!.isInitialized) return true;
    try {
      final engine = SoLoud.instance;
      if (!engine.isInitialized) {
        // Match the source material rather than resampling every buffer.
        await engine.init(
          sampleRate: kFishPcmSampleRate,
          channels: Channels.mono,
          bufferSize: 512,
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
  Future<bool> beginTurn({int rate = kFishPcmSampleRate}) async {
    if (!await ensureInitialised()) return false;
    await stop();
    _ended = false;
    try {
      _stream = _engine!.setBufferStream(
        sampleRate: rate,
        channels: Channels.mono,
        format: BufferType.s16le,
        // Hold a modest ceiling: a single reply is seconds of speech, and an
        // unbounded buffer on a phone is a leak waiting to happen.
        maxBufferSizeDuration: const Duration(minutes: 2),
        bufferingType: BufferingType.released,
        // Start speaking as soon as there is anything worth hearing rather
        // than waiting for a comfortable cushion.
        bufferingTimeNeeds: 0.075,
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
      engine.addAudioDataStream(stream, boosted(pcm, gain));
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
        final weight = scaled > _smoothed ? .85 : .56;
        _smoothed += (scaled - _smoothed) * weight;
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

/// Soft knee keeps amplified peaks within the signed PCM16 range.
Uint8List boosted(Uint8List input, double gain) {
  if (gain == 1) return input;
  final result = Uint8List.fromList(input);
  final data = ByteData.sublistView(result);
  for (int i = 0; i + 1 < data.lengthInBytes; i += 2) {
    final v = data.getInt16(i, Endian.little) * gain.clamp(0, 2);
    final over = v.abs() - 26000;
    final out = gain > 1 && over > 0
        ? v.sign * (26000 + 6767 * over / (6767 + over))
        : v;
    data.setInt16(i, out.round().clamp(-32768, 32767), Endian.little);
  }
  return result;
}

/// Android TTS normally emits a RIFF/WAVE file. Reject non-mono or non-PCM
/// files so a codec header can never reach the speaker as samples.
(int, Uint8List)? monoWave(Uint8List bytes) {
  final d = ByteData.sublistView(bytes);
  if (bytes.length < 44 ||
      d.getUint32(0) != 0x52494646 ||
      d.getUint32(8) != 0x57415645) {
    return null;
  }
  int rate = 0;
  for (int i = 12; i + 8 <= bytes.length;) {
    final type = d.getUint32(i), n = d.getUint32(i + 4, Endian.little);
    i += 8;
    if (i + n > bytes.length) return null;
    if (type == 0x666d7420 && n >= 16) {
      if (d.getUint16(i, Endian.little) != 1 ||
          d.getUint16(i + 2, Endian.little) != 1 ||
          d.getUint16(i + 14, Endian.little) != 16) {
        return null;
      }
      rate = d.getUint32(i + 4, Endian.little);
    }
    if (type == 0x64617461 && rate > 0 && n > 0 && n.isEven) {
      return (rate, Uint8List.sublistView(bytes, i, i + n));
    }
    i += n + n % 2;
  }
  return null;
}
