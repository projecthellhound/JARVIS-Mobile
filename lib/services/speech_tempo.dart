import 'dart:math' as math;
import 'dart:typed_data';

/// Streaming waveform-similarity overlap-add for 24 kHz mono PCM16.
/// A time adjustment changes the distance between input windows, never
/// the sample clock. This keeps the voice pitch and the mixer in sync.
class SpeechTempo {
  SpeechTempo(double speed) : speed = speed.clamp(.7, 1.3);
  final double speed;
  static const _hop = 576, _overlap = 288, _radius = 192;
  Int16List _samples = Int16List(0);
  int _base = 0, _sent = 0, _next = 0;
  int? _odd;

  // Look for a matching waveform at the cut. Stay close to nominal timing
  // in silence and through noisy consonants that don't have a clear period.
  int _best(int target) {
    final a = _samples;
    final prev = _next - _base;
    final center = target - _base;
    double energy = 0;
    for (int i = 0; i < _overlap; i += 3) {
      energy += a[prev + i] * a[prev + i];
    }
    if (energy < 96 * 32 * 32) return center;
    var best = center;
    double score = .28;
    for (int offset = -_radius; offset <= _radius; offset += 2) {
      double dot = 0, norm = 0;
      final start = center + offset;
      for (int i = 0; i < _overlap; i += 3) {
        final v = a[start + i];
        dot += v * a[prev + i];
        norm += v * v;
      }
      final value = 2 * dot / (energy + norm) - .10 * offset.abs() / _radius;
      if (value > score) {
        score = value;
        best = start;
      }
    }
    return best;
  }

  Uint8List add(Uint8List pcm, {bool last = false}) {
    if (speed == 1) return pcm;
    final input = Uint8List(pcm.length + (_odd == null ? 0 : 1));
    if (_odd != null) input[0] = _odd!;
    input.setRange(input.length - pcm.length, input.length, pcm);
    _odd = input.length.isOdd ? input.last : null;
    final data = Int16List.view(input.buffer, 0, input.length ~/ 2);
    final a = Int16List(_samples.length + data.length)
      ..setAll(0, _samples)
      ..setAll(_samples.length, data);
    _samples = a;
    final output = BytesBuilder(copy: false);
    while (true) {
      final target = (_sent * speed).round();
      if (target - _base + _radius + _hop + _overlap > a.length) break;
      final start = _sent == 0 ? 0 : _best(target);
      final frame = Int16List(_hop)..setRange(0, _hop, a, start);
      if (_sent > 0) {
        for (int i = 0; i < _overlap; i++) {
          frame[i] = (a[_next - _base + i] * (_overlap - i) + frame[i] * i) ~/
              _overlap;
        }
      }
      output.add(frame.buffer.asUint8List());
      _sent += _hop;
      _next = _base + start + _hop;
    }
    if (last) {
      output.add(a.buffer.asUint8List((_next - _base) * 2));
      _samples = Int16List(0);
      _sent = _base = _next = 0;
      _odd = null;
    } else if (_sent > 0) {
      final keepFrom = math.min(_next, (_sent * speed).round() - _radius);
      _samples = a.sublist(keepFrom - _base);
      _base = keepFrom;
    }
    return output.takeBytes();
  }
}
