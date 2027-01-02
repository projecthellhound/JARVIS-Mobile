import 'fish_profile.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../nvidia_defaults.dart';
import 'msgpack.dart';

/// Audio format Fish returns on the live socket.
///
/// Verified against `s2.1-pro-free` on 2026-12-08: `pcm_s16le`, 24000 Hz, mono.
/// Requesting `format: "mp3"` on the same socket yields an `error` event and
/// no audio at all, so PCM is not a preference here — it is the only option.
const int kFishPcmSampleRate = 24000;
const int kFishPcmChannels = 1;
const int kFishPcmBytesPerSample = 2;

/// Fish Audio live-streaming endpoint.
const String kFishLiveUrl = 'wss://api.fish.audio/v1/tts/live';

/// A chunk of speech audio as it arrives from the socket.
@immutable
class SpeechAudioChunk {
  final Uint8List pcm;

  /// Time from opening the socket to this chunk landing. Carried so latency
  /// can be reported from measurement rather than estimated.
  final Duration elapsed;
  final bool isFirst;

  const SpeechAudioChunk({
    required this.pcm,
    required this.elapsed,
    this.isFirst = false,
  });
}

class FishStreamException implements Exception {
  final String message;
  final int? statusCode;
  const FishStreamException(this.message, {this.statusCode});
  @override
  String toString() => message;
}

/// Streams speech from Fish Audio's `/v1/tts/live` socket.
///
/// Exists alongside the REST [FishAudioService] rather than replacing it: the
/// socket is faster to first audio (0.806s against 1.401s, measured on the
/// configured model) but it is also a long-lived connection on a mobile
/// network, and REST remains the fallback when it cannot be established.
///
/// Text is pushed in as the model produces it, so synthesis overlaps
/// generation instead of waiting for a finished answer.
class FishAudioStreamService {
  final WebSocketChannel Function(Uri,
      {Iterable<String>? protocols, Map<String, dynamic>? headers}) _connect;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  StreamController<SpeechAudioChunk>? _out;
  Stopwatch? _clock;
  bool _sawAudio = false;
  bool _sentText = false;
  String _model = kDefaultFishModel;
  int? _status(Object? error) =>
      int.tryParse(RegExp(r'\b(401|402|403)\b').firstMatch('$error')?[1] ?? '');
  bool _closed = false;

  FishAudioStreamService({
    WebSocketChannel Function(Uri,
            {Iterable<String>? protocols, Map<String, dynamic>? headers})?
        connect,
  }) : _connect = connect ?? _defaultConnect;

  /// `WebSocketChannel.connect` cannot carry custom headers, and Fish needs
  /// both `Authorization` and `model` on the handshake, so the IO channel is
  /// used directly. Android-only app, so no web fallback is required.
  static WebSocketChannel _defaultConnect(Uri uri,
      {Iterable<String>? protocols, Map<String, dynamic>? headers}) {
    final channel = IOWebSocketChannel.connect(uri,
        headers: headers, connectTimeout: const Duration(seconds: 10));
    // Failed handshakes surface on both ready and stream. The stream is
    // the single error path into the paid-to-free fallback.
    channel.ready.ignore();
    return channel;
  }

  bool get isOpen => _channel != null && !_closed;

  /// Open a synthesis session. Audio arrives on the returned stream.
  ///
  /// Throws [FishStreamException] if the socket cannot be opened — the caller
  /// is expected to fall back to REST rather than go silent.
  Stream<SpeechAudioChunk> start({
    required String apiKey,
    String voiceId = kDefaultFishVoiceId,
    String model = kDefaultFishModel,
    String url = kFishLiveUrl,
    double speed = kDefaultSpeechSpeed,
  }) {
    if (apiKey.trim().isEmpty) {
      throw const FishStreamException('Fish Audio API key is not configured.');
    }

    _closed = false;
    _sentText = false;
    _model = model;
    _sawAudio = false;
    _clock = Stopwatch()..start();
    final out = StreamController<SpeechAudioChunk>();
    _out = out;

    try {
      _channel = _connect(
        Uri.parse(url),
        headers: {
          'Authorization': 'Bearer ${apiKey.trim()}',
          // Fish selects the voice model from a header, not the payload.
          'model': model,
        },
      );
    } catch (e) {
      _clock?.stop();
      throw FishStreamException('Could not open the voice stream: $e',
          statusCode: _status(e));
    }

    _send({
      'event': 'start',
      'request': {
        'text': '',
        'reference_id': voiceId,
        'format': 'pcm',
        'sample_rate': kFishPcmSampleRate,
        ...fishOptions(model, speed),
      },
    });

    _sub = _channel!.stream.listen(
      _onFrame,
      onError: (Object e) {
        if (!out.isClosed) {
          out.addError(FishStreamException('Voice stream error: $e',
              statusCode: _status(e)));
        }
        _teardown();
      },
      onDone: () {
        if (!out.isClosed) out.close();
        _teardown();
      },
      cancelOnError: true,
    );

    return out.stream;
  }

  void _onFrame(dynamic raw) {
    final out = _out;
    if (out == null || out.isClosed) return;
    if (raw is! List<int>) return; // text frames are not part of this protocol

    Object? decoded;
    try {
      decoded = msgpackDecode(Uint8List.fromList(raw));
    } on MsgpackError {
      // A frame we cannot parse is not worth killing the turn over.
      return;
    }
    if (decoded is! Map<String, Object?>) return;

    switch (decoded['event']) {
      case 'audio':
        final pcm = decoded['audio'];
        if (pcm is! Uint8List || pcm.isEmpty) return;
        out.add(SpeechAudioChunk(
          pcm: pcm,
          elapsed: _clock?.elapsed ?? Duration.zero,
          isFirst: !_sawAudio,
        ));
        _sawAudio = true;
        break;
      case 'finish':
        if (!out.isClosed) out.close();
        _teardown();
        break;
      case 'error':
        final msg = decoded['message']?.toString() ?? 'unknown voice error';
        if (!out.isClosed) {
          out.addError(FishStreamException('Fish Audio: $msg',
              statusCode:
                  _status(decoded['status'] ?? decoded['code'] ?? msg)));
        }
        _teardown();
        break;
    }
  }

  /// Push text as the model produces it. Safe to call repeatedly.
  void pushText(String text) {
    final t = fishText(text, _model, first: !_sentText);
    if (t.isEmpty || !isOpen) return;
    _send({'event': 'text', 'text': _sentText ? ' $t' : t});
    _sentText = true;
  }

  /// Ask Fish to synthesise what it has rather than waiting for more.
  void flush() {
    if (!isOpen) return;
    _send({'event': 'flush'});
  }

  /// No more text is coming; let the session finish naturally.
  void finish() {
    if (!isOpen) return;
    _send({'event': 'stop'});
  }

  /// Barge-in. Drops the socket without waiting for a polite close, so no
  /// further audio can arrive for a turn the operator has abandoned.
  ///
  /// Nothing here is awaited. `StreamController.close()` does not complete
  /// until its done event has been delivered to a listener, so awaiting it
  /// hangs outright when the caller never subscribed — and even with a
  /// listener it defers an interrupt behind stream plumbing. Barge-in has to
  /// be felt immediately; the teardown above has already made it impossible
  /// for another sample to reach the speakers.
  void abort() {
    _teardown();
    final out = _out;
    _out = null;
    if (out != null && !out.isClosed) {
      unawaited(out.close());
    }
  }

  void _send(Map<String, Object?> event) {
    final ch = _channel;
    if (ch == null || _closed) return;
    try {
      ch.sink.add(msgpackEncode(event));
    } catch (e) {
      debugPrint('[FishStream] send failed: $e');
    }
  }

  void _teardown() {
    _closed = true;
    _clock?.stop();
    _sub?.cancel();
    _sub = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        ch.sink.close();
      } catch (_) {}
    }
  }

  void dispose() {
    _teardown();
    _out?.close();
    _out = null;
  }
}
