import 'live_session.dart';
import 'fish_profile.dart';
import 'english_speech.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../nvidia_defaults.dart';
import 'fish_audio_service.dart';
import 'fish_audio_stream_service.dart';
import 'pcm_player.dart';
import 'speech_tempo.dart';
import 'settings_service.dart';

/// Join a recognizer session's text onto what earlier sessions produced.
///
/// Hold-to-talk restarts the recognizer whenever a session ends, and Android
/// routinely redelivers words the previous session already reported. Joining
/// with a plain space therefore stuttered the whole utterance back —
/// "so what you think of that so what you think of that" — and that doubled
/// text was what got sent to the model.
///
/// Overlap is matched on words rather than characters so a splice can never
/// land mid-word, and compared without case or punctuation because the
/// recognizer re-punctuates as it gains confidence.
///
/// Free of the service on purpose: it is pure text handling, and keeping it
/// out of the class means it can be tested without standing up audio plugins.
String combineTranscripts(String prefix, String current) {
  final p = prefix.trim();
  final c = current.trim();
  if (p.isEmpty) return c;
  if (c.isEmpty) return p;

  String norm(String w) => w
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M}]', unicode: true), '');

  final pw = p.split(RegExp(r'\s+'));
  final cw = c.split(RegExp(r'\s+'));

  bool wordsMatch(int pStart, int count) {
    for (var i = 0; i < count; i++) {
      if (norm(pw[pStart + i]) != norm(cw[i])) return false;
    }
    return true;
  }

  // Longest tail of the accumulated text that the new text repeats.
  final maxOverlap = pw.length < cw.length ? pw.length : cw.length;
  for (var k = maxOverlap; k > 0; k--) {
    if (wordsMatch(pw.length - k, k)) {
      if (k == cw.length) return p; // nothing new was said
      return '$p ${cw.sublist(k).join(' ')}';
    }
  }

  return '$p $c';
}

enum VoiceState {
  idle,
  listening,
  thinking,
  speaking,
}

/// Fallback reason or notification callback for UI toasts/notices.
typedef VoiceNoticeCallback = void Function(String message);

// ── Testable Adapter Interfaces ──────────────────────────────

abstract class ISpeechRecognizer {
  Future<bool> initialize({
    void Function(SpeechRecognitionError)? onError,
    void Function(String)? onStatus,
  });
  Future<void> listen({
    required void Function(dynamic result) onResult,
    dynamic listenOptions,
  });
  Future<void> stop();
  Future<void> cancel();
  bool get isListening;
}

class DefaultSpeechRecognizer implements ISpeechRecognizer {
  final stt.SpeechToText _recognizer;
  void Function(double)? level;
  DefaultSpeechRecognizer([stt.SpeechToText? recognizer])
      : _recognizer = recognizer ?? stt.SpeechToText();

  @override
  Future<bool> initialize({
    void Function(SpeechRecognitionError)? onError,
    void Function(String)? onStatus,
  }) {
    return _recognizer.initialize(onError: onError, onStatus: onStatus);
  }

  @override
  Future<void> listen({
    required void Function(dynamic result) onResult,
    dynamic listenOptions,
  }) {
    return _recognizer.listen(
      onSoundLevelChange: level,
      onResult: (r) => onResult(r),
      listenOptions: listenOptions as stt.SpeechListenOptions?,
    );
  }

  @override
  Future<void> stop() => _recognizer.stop();

  @override
  Future<void> cancel() => _recognizer.cancel();

  @override
  bool get isListening => _recognizer.isListening;
}

abstract class IAudioPlayer {
  Future<void> play(Source source);
  Future<void> stop();
  Stream<void> get onPlayerComplete;
  Future<void> dispose();
}

class DefaultAudioPlayer implements IAudioPlayer {
  final AudioPlayer _player;
  DefaultAudioPlayer([AudioPlayer? player]) : _player = player ?? AudioPlayer();

  @override
  Future<void> play(Source source) => _player.play(source);

  Future<void> rate(double speed) => _player.setPlaybackRate(speed);

  @override
  Future<void> stop() => _player.stop();

  @override
  Stream<void> get onPlayerComplete => _player.onPlayerComplete;

  @override
  Future<void> dispose() => _player.dispose();
}

// ── Pipeline Data Classes ────────────────────────────────────

class _ChunkAudioResult {
  final Uint8List? bytes;
  final bool failed;
  final String? error;

  final bool localRate;
  const _ChunkAudioResult({
    this.localRate = false,
    this.bytes,
    this.failed = false,
    this.error,
  });
}

class _PreparedChunk {
  final int index;
  final String cleanText;
  final Future<_ChunkAudioResult> audioFuture;

  _PreparedChunk(this.index, this.cleanText, this.audioFuture);
}

// ── Voice Service Implementation ─────────────────────────────

class VoiceService {
  final SettingsService _settingsService;
  final FishAudioService _fishAudioService;
  final ISpeechRecognizer _speechRecognizer;
  final IAudioPlayer _audioPlayer;

  VoiceState _state = VoiceState.idle;
  VoiceState get state => _state;

  final ValueNotifier<VoiceState> stateNotifier =
      ValueNotifier<VoiceState>(VoiceState.idle);

  VoiceNoticeCallback? onNotice;

  // ── STT Listening State ─────────────────────────────────────
  bool _isHolding = false;
  Timer? _retry, _startup;
  int _session = 0, _failures = 0;
  Completer<void>? _finalResult;
  Future<bool>? _initializing;

  void _invalidateSession() {
    _session++;
    _retry?.cancel();
    _startup?.cancel();
    _finishResult();
    _onPartialTranscript = null;
  }

  void _finishResult() {
    final pending = _finalResult;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  void _ready() {
    if (!_isHolding || _disposed) return;
    _startup?.cancel();
    setState(VoiceState.listening);
  }

  bool _isSttInitialized = false;
  String _accumulatedTranscript = '';
  String _activePartialTranscript = '';
  void Function(String transcript)? _onPartialTranscript;

  // ── Playback State & Concurrency ────────────────────────────
  /// Continuous PCM sink for the streaming voice route.
  final PcmPlayer _pcmPlayer = PcmPlayer();

  bool _isPlaybackCancelled = false;
  int _playbackGeneration = 0;
  Completer<void>? _currentPlaybackCompleter;
  StreamSubscription? _playerCompleteSub;

  /// Builds the live-socket client for a turn.
  ///
  /// Injectable so tests can exercise the streaming route, and the fallback
  /// to it, without opening a real socket or standing up an audio device.
  final FishAudioStreamService Function() _streamServiceFactory;

  /// When the streaming route stood down after a failure.
  DateTime? _streamingDownUntil;

  bool get _streamingWorthTrying {
    final until = _streamingDownUntil;
    return until == null || DateTime.now().isAfter(until);
  }

  VoiceService({
    SettingsService? settingsService,
    FishAudioService? fishAudioService,
    FishAudioStreamService Function()? streamServiceFactory,
    dynamic speechRecognizer,
    dynamic audioPlayer,
  })  : _settingsService = settingsService ?? SettingsService(),
        _fishAudioService = fishAudioService ?? FishAudioService(),
        _streamServiceFactory =
            streamServiceFactory ?? FishAudioStreamService.new,
        _speechRecognizer = speechRecognizer is ISpeechRecognizer
            ? speechRecognizer
            : DefaultSpeechRecognizer(
                speechRecognizer is stt.SpeechToText ? speechRecognizer : null),
        _audioPlayer = audioPlayer is IAudioPlayer
            ? audioPlayer
            : DefaultAudioPlayer(
                audioPlayer is AudioPlayer ? audioPlayer : null) {
    final recognizer = _speechRecognizer;
    if (recognizer is DefaultSpeechRecognizer) {
      recognizer.level = (v) {
        if (_disposed) return;
        _live?.level(v);
        if (!_isHolding && (_live == null || _state == VoiceState.speaking)) {
          return;
        }
        final normalized = ((v - 1) / 10).clamp(0.0, 1.0);
        if (normalized > .23) {
          if (!speechActive) debugPrint('[Amber] mic activity');
          speechActive = true;
          _quietSamples = 0;
        } else if (normalized < .12 && ++_quietSamples >= 5) {
          speechActive = false;
        }
        energy.value = energy.value * .6 + (speechActive ? normalized * .4 : 0);
      };
    }
    _pcmPlayer.amplitude.addListener(_mix);
    _initAudioPlayer();
  }

  void _initAudioPlayer() {
    _playerCompleteSub = _audioPlayer.onPlayerComplete.listen((_) {
      if (_currentPlaybackCompleter != null &&
          !_currentPlaybackCompleter!.isCompleted) {
        _currentPlaybackCompleter!.complete();
      }
    });
  }

  final caption = ValueNotifier<String>('');
  double _pace = kDefaultSpeechSpeed;
  final _words = <String>[];
  int _spokenMs = 0;
  DateTime? _lastMix;
  bool speechActive = false;
  int _quietSamples = 0;
  void _mix() {
    if (_disposed || _isHolding) return;
    energy.value = _pcmPlayer.amplitude.value;
    final now = DateTime.now();
    final dt = _lastMix == null ? 0 : now.difference(_lastMix!).inMilliseconds;
    _lastMix = now;
    if (energy.value < .012 || _words.isEmpty || _isPlaybackCancelled) return;
    if (_state == VoiceState.thinking) setState(VoiceState.speaking);
    if (_spokenMs == 0) debugPrint('[Amber] audible PCM mix');
    _spokenMs += dt.clamp(1, 120);
    // Fish supplies raw PCM without word timestamps. Pace short captions
    // using active mixer time so network gaps and silence pause the reveal.
    final end = (1 + (_spokenMs * _pace) ~/ 280).clamp(1, _words.length);
    caption.value = _words.sublist(((end - 1) ~/ 6) * 6, end).join(' ');
  }

  final energy = ValueNotifier<double>(0);
  bool _disposed = false;
  FishAudioStreamService? _socket;
  void setState(VoiceState newState) {
    if (_disposed) return;
    if (newState != VoiceState.listening) speechActive = false;
    if (newState == VoiceState.idle) {
      energy.value = 0;
      caption.value = '';
      _words.clear();
      _spokenMs = 0;
      _lastMix = null;
    }
    _state = newState;
    stateNotifier.value = newState;
  }

  LiveSession? _live;
  String get heardWords {
    final end = (_spokenMs * _pace ~/ 280).clamp(0, _words.length);
    return _words.take(end).join(' ');
  }

  void endLive() => _live?.stop();
  Future<bool> startLive(
      {required bool Function() foreground,
      required void Function(String) partial,
      required Future<void> Function(String) submit,
      required void Function(String?) ended}) async {
    if (_isHolding || _disposed || _live != null) return false;
    final ok = await (_initializing ??=
        initSpeech().whenComplete(() => _initializing = null));
    final locale = await _settingsService.getSttLanguage();
    final offline = await _settingsService.getPreferOfflineRecognition();
    if (!ok || _isHolding || _disposed || !foreground() || _live != null) {
      return false;
    }
    _live = LiveSession(
        foreground: foreground,
        playback: () {
          if (_state != VoiceState.speaking || _words.isEmpty) return '';
          final end = (_spokenMs * _pace ~/ 280).clamp(0, _words.length);
          // Keep the echo window near the mixer cursor, not the unsaid tail.
          return _words.skip((end - 18).clamp(0, end)).take(32).join(' ');
        },
        isListening: () => _speechRecognizer.isListening,
        // The loudspeaker itself drives Android RMS. Only distinct
        // recognized words can interrupt the mixer, never a level spike.
        partial: partial,
        submit: submit,
        ended: (reason) {
          _live = null;
          speechActive = false;
          if (!_disposed && _state == VoiceState.idle) energy.value = 0;
          ended(reason);
        },
        cancel: _speechRecognizer.cancel,
        listen: (accept) => _speechRecognizer.listen(
            onResult: (dynamic result) {
              var last = false;
              try {
                last = result.finalResult == true;
              } catch (_) {}
              accept(result.recognizedWords?.toString() ?? '', last);
            },
            listenOptions: stt.SpeechListenOptions(
                localeId: locale,
                onDevice: offline,
                listenFor: const Duration(seconds: 45),
                listenMode: stt.ListenMode.dictation,
                partialResults: true,
                cancelOnError: false)));
    _live!.start();
    return _live != null;
  }

  // ── Speech-To-Text (Hold to Talk) ──────────────────────────

  /// Initializes the speech recognizer if not already initialized.
  Future<bool> initSpeech() async {
    if (_isSttInitialized) return true;
    try {
      _isSttInitialized = await _speechRecognizer.initialize(
        onError: (SpeechRecognitionError error) {
          debugPrint('[VoiceService] STT error: ${error.errorMsg}');
          if (_live != null) {
            final quiet = error.errorMsg.contains('no_match') ||
                error.errorMsg.contains('speech_timeout');
            _live!.done(
                error: !quiet,
                permanent: error.errorMsg.contains('permission') ||
                    error.errorMsg.contains('language'));
            return;
          }
          if (error.errorMsg.contains('permission') ||
              error.errorMsg.contains('language')) {
            _unavailable(
                'Check microphone permission and the selected speech language.');
          } else {
            _restartListening();
          }
        },
        onStatus: (status) {
          debugPrint('[VoiceService] STT status: $status');
          if (_live != null) {
            if (status == 'notListening' || status == 'done') _live!.done();
            return;
          }
          if (status == 'listening') _ready();
          if (status == 'done') _finishResult();
          if (status == 'notListening' || status == 'done') _restartListening();
        },
      );
      return _isSttInitialized;
    } catch (e) {
      debugPrint('[VoiceService] Failed to init STT: $e');
      _isSttInitialized = false;
      return false;
    }
  }

  /// Starts listening when user presses and holds the mic button.
  /// Interrupts ongoing playback without cancelling listening state.
  Future<bool> startListening({
    void Function(String transcript)? onPartial,
  }) async {
    if (_disposed || _isHolding || _live != null) return false;
    _invalidateSession();
    final session = _session;
    _failures = 0;
    _isHolding = true;
    _accumulatedTranscript = '';
    _activePartialTranscript = '';
    _onPartialTranscript = onPartial;

    if (_state != VoiceState.idle) await stopPlayback();
    if (!_isHolding || session != _session) return false;
    _warmupFishConnection();
    final ok = await (_initializing ??=
        initSpeech().whenComplete(() => _initializing = null));
    if (!_isHolding || session != _session) return false;
    if (!ok) {
      _unavailable(
          'Speech recognition unavailable. Check microphone permission.');
      return false;
    }
    await _startRecognizerSession();
    return _isHolding;
  }

  void _unavailable(String reason) {
    if (!_isHolding) return;
    _startup?.cancel();
    _retry?.cancel();
    setState(VoiceState.idle);
    onNotice?.call(reason);
    _isHolding = false;
  }

  http.Client? _elevenClient;
  void _warmupFishConnection() async {
    if (await _settingsService.speechProvider() != 'fish' || _disposed) return;
    _settingsService.getFishApiKey().then((key) {
      if (key.trim().isNotEmpty) {
        _fishAudioService.warmup(apiKey: key.trim());
      }
    }).catchError((_) {});
  }

  Future<void> _startRecognizerSession() async {
    if (!_isHolding) return;
    final session = ++_session;
    _finalResult = Completer<void>();
    final lang = await _settingsService.getSttLanguage();
    final preferOffline = await _settingsService.getPreferOfflineRecognition();

    try {
      if (!_isHolding || _session != session) return;
      _startup = Timer(const Duration(seconds: 2), () {
        if (_session == session && _isHolding) _restartListening();
      });
      await _speechRecognizer.listen(
        onResult: (result) {
          if (session != _session || _disposed) return;
          String text = '';
          try {
            text = (result as dynamic).recognizedWords?.toString() ?? '';
          } catch (_) {
            text = result?.toString() ?? '';
          }
          try {
            if (result.finalResult == true) _finishResult();
          } catch (_) {/* String-only recognizers. */}
          if (text.trim().isEmpty) return;
          _ready();
          _failures = 0;
          _activePartialTranscript = text;
          final full = _combineTranscripts(
              _accumulatedTranscript, _activePartialTranscript);
          _onPartialTranscript?.call(full);
        },
        listenOptions: stt.SpeechListenOptions(
          localeId: lang.isNotEmpty ? lang : 'en-US',
          onDevice: preferOffline,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
          cancelOnError: false,
          partialResults: true,
        ),
      );
      if (session == _session && _speechRecognizer.isListening) _ready();
    } catch (_) {
      if (session == _session) _restartListening();
    }
  }

  // Android can report error, notListening and done for the same utterance.
  void _restartListening() {
    if (!_isHolding || _retry?.isActive == true) return;
    _startup?.cancel();
    final session = _session;
    setState(VoiceState.idle);
    _retry = Timer(Duration(milliseconds: 150 + 120 * _failures), () async {
      if (!_isHolding || session != _session) return;
      if (_activePartialTranscript.trim().isNotEmpty) {
        _accumulatedTranscript = _combineTranscripts(
            _accumulatedTranscript, _activePartialTranscript.trim());
        _activePartialTranscript = '';
      } else if (++_failures > 4) {
        _unavailable('Could not hear speech. Release and hold the mic again.');
        return;
      }
      await _startRecognizerSession();
    });
  }

  /// Join a recognizer session's text onto what earlier sessions produced.
  ///
  /// Hold-to-talk restarts the recognizer whenever a session ends, and Android
  /// routinely redelivers words the previous session already reported. Joining
  /// with a plain space therefore stuttered the whole utterance back —
  /// "so what you think of that so what you think of that" — and that doubled
  /// text was what got sent to the model.
  ///
  /// Overlap is matched on words rather than characters so a splice can never
  /// land mid-word, and compared without case or punctuation because the
  /// recognizer re-punctuates as it gains confidence.
  String _combineTranscripts(String prefix, String current) =>
      combineTranscripts(prefix, current);

  /// Called when the user releases the mic button to finalize speech.
  Future<String> stopListening() async {
    _isHolding = false;
    _startup?.cancel();
    _retry?.cancel();
    final session = _session;
    try {
      await _speechRecognizer.stop();
      await _finalResult?.future
          .timeout(const Duration(milliseconds: 650), onTimeout: () {});
    } catch (_) {}

    if (session != _session) return '';
    _invalidateSession();
    final finalTranscript = _combineTranscripts(
      _accumulatedTranscript,
      _activePartialTranscript,
    );

    _accumulatedTranscript = '';
    _activePartialTranscript = '';

    if (finalTranscript.isNotEmpty) {
      setState(VoiceState.thinking);
    } else {
      setState(VoiceState.idle);
    }

    return finalTranscript;
  }

  /// Called when the user slides finger away to cancel the voice input.
  Future<void> cancelListening() async {
    _isHolding = false;
    _invalidateSession();
    _accumulatedTranscript = '';
    _activePartialTranscript = '';
    try {
      await _speechRecognizer.cancel();
    } catch (_) {}
    setState(VoiceState.idle);
  }

  // ── Speech Synthesis (TTS & Fish Audio) ─────────────────────

  /// Barge-in: stops audio immediately, invalidates in-flight queue, and resets state.
  Future<void> stopPlayback() async {
    _isPlaybackCancelled = true;
    final generation = ++_playbackGeneration;
    final interrupted = _currentPlaybackCompleter;
    _currentPlaybackCompleter = null;
    if (interrupted != null && !interrupted.isCompleted) interrupted.complete();
    // Stop the mixer before awaiting any native synthesis/network cleanup.
    final stopping = _pcmPlayer.stop().catchError((_) {});
    final fileStopping = _audioPlayer.stop().catchError((_) {});
    _socket?.abort();
    final offlineStopping =
        offlineChannel.invokeMethod<void>('stop').catchError((_) {});
    // Kill the network leg too. Raising the generation only made us ignore the
    // reply; the request itself kept running, kept the connection busy, and on
    // the free tier still counted against the character cap.
    try {
      _elevenClient?.close();
      _fishAudioService.abortInFlight();
    } catch (_) {}
    await Future.wait([stopping, fileStopping, offlineStopping]);
    if (generation != _playbackGeneration) return;
    if (_state == VoiceState.speaking || _state == VoiceState.thinking) {
      setState(VoiceState.idle);
    }
  }

  /// Synthesizes and plays a stream of speakable text chunks with real concurrent
  /// prefetch pipeline: pre-synthesizes up to 2 chunks ahead while current is playing,
  /// plays strictly in order, and gracefully falls back on error without crashing.
  /// Speak by streaming text in and PCM out over one open socket.
  ///
  /// Returns false if the route could not be taken at all, so the caller can
  /// fall back rather than leave the operator in silence. Once audio has
  /// started it returns true even on a later error: cutting to a second,
  /// different-sounding voice mid-sentence is worse than stopping.
  Future<bool> _speakStreaming({
    required Stream<String> textStream,
    required String apiKey,
    required String voiceId,
    required String model,
    required double speed,
    required int generation,
    required VoidCallback onFree,
  }) async {
    final socket = _streamServiceFactory();
    _socket = socket;
    final player = _pcmPlayer;
    var heardAudio = false;

    bool stale() => _isPlaybackCancelled || generation != _playbackGeneration;

    try {
      if (!await player.beginTurn()) return false;

      if (stale()) return true;
      final audio = socket.start(
        apiKey: apiKey,
        voiceId: voiceId,
        model: model,
        speed: speed,
      );

      // Group tokens into whole phrases before they reach the synthesiser.
      //
      // The model emits a word or less at a time. Pushing each one and
      // flushing made Fish synthesise "Good", "evening", "Sir" as three
      // separate utterances, which is precisely how you get speech delivered
      // word by word instead of spoken. A flush is a commitment to say what
      // has been sent, so it has to land on a phrase boundary.
      var spoken = 0;
      final pumping = () async {
        try {
          await for (final phrase
              in _bufferStreamIntoSpeechChunks(textStream)) {
            if (stale()) break;
            final clean = sanitizeTextForSpeech(phrase);
            if (clean.isEmpty) continue;
            _words.addAll(clean.split(' '));
            spoken += clean.length;
            socket.pushText(clean);
            socket.flush();
          }
        } finally {
          if (!stale()) socket.finish();
        }
      }();

      final tempo =
          localFishRate(model) && speed != 1 ? SpeechTempo(speed) : null;
      var inputBytes = 0, playedBytes = 0;
      await for (final chunk in audio.timeout(const Duration(seconds: 15))) {
        if (stale()) {
          socket.abort();
          return true;
        }
        if (!heardAudio) {
          debugPrint('[Amber] first PCM ${chunk.elapsed.inMilliseconds}ms');
        }
        heardAudio = true;
        final bytes = tempo?.add(chunk.pcm) ?? chunk.pcm;
        inputBytes += chunk.pcm.length;
        playedBytes += bytes.length;
        if (bytes.isNotEmpty) await player.feed(bytes);
      }

      await pumping;
      if (stale()) return true;

      if (tempo != null) {
        final tail = tempo.add(Uint8List(0), last: true);
        playedBytes += tail.length;
        if (tail.isNotEmpty) await player.feed(tail);
        if (stale()) return true;
      }
      debugPrint(
          '[Jarvis] speech PCM $inputBytes to $playedBytes bytes at $speed');
      player.endOfSpeech();
      await player.waitUntilDone();
      if (spoken > 0) await _settingsService.recordFishUsage(spoken);
      if (!stale() && _state == VoiceState.speaking) setState(VoiceState.idle);
      return heardAudio || spoken == 0;
    } catch (e) {
      debugPrint('[VoiceService] streaming voice failed: ${e.runtimeType}');
      if (stale()) return true;
      await player.stop();
      if (!heardAudio &&
          !stale() &&
          model == fishPaid &&
          e is FishStreamException &&
          fishDenied(e.statusCode)) {
        onFree();
      }
      // Only worth retrying by another route if nothing was ever heard.
      return heardAudio;
    } finally {
      if (identical(_socket, socket)) _socket = null;
      socket.dispose();
    }
  }

  Future<void> _readReplies(
      Stream<String> input, int generation, String provider, String locale,
      {String? previewVoice, double? rateOverride}) async {
    final client = http.Client();
    _elevenClient = client;
    bool stale() =>
        generation != _playbackGeneration || _disposed || _isPlaybackCancelled;
    var rate = 0;
    Future<void> feed(int hz, Uint8List pcm) async {
      if (stale()) return;
      if (rate != hz) {
        if (rate != 0) {
          _pcmPlayer.endOfSpeech();
          await _pcmPlayer.waitUntilDone();
        }
        if (stale()) return;
        if (!await _pcmPlayer.beginTurn(rate: hz)) {
          throw StateError('Audio output unavailable');
        }
        rate = hz;
      }
      if (!stale()) await _pcmPlayer.feed(pcm);
    }

    try {
      final requested = rateOverride ?? await _settingsService.getSpeechSpeed();
      await for (final raw
          in _bufferStreamIntoSpeechChunks(input, wholeSentences: true)) {
        if (stale()) return;
        final clean = sanitizeTextForSpeech(raw);
        if (clean.isEmpty) continue;
        _words.addAll(clean.split(' '));
        final lang = speechLanguage(clean, locale);
        _pace = requested;
        if (provider == 'eleven' && lang == 'en') {
          _pace = requested.clamp(.7, 1.2);
          var heard = false;
          try {
            final key = await _settingsService.elevenKey();
            final voice = await _settingsService.elevenVoice();
            if (stale()) return;
            await for (final pcm in elevenSpeech(client, key,
                voice.isEmpty ? defaultElevenVoice : voice, clean, _pace)) {
              if (stale()) return;
              await feed(24000, pcm);
              heard = true;
            }
            if (heard) continue;
          } catch (_) {
            if (stale()) return;
          }
          provider = 'offline';
          onNotice?.call(
              'ElevenLabs unavailable. Using offline speech. Check your key, voice ID and credits.');
          if (heard) continue;
        }
        if (stale()) return;
        final voiceId =
            previewVoice ?? await _settingsService.playbackVoice(lang);
        if (stale()) return;
        final audio = await offlineChannel.invokeMapMethod<String, dynamic>(
            'synthesize', {
          'text': clean,
          'language': lang,
          'voice': voiceId,
          'speed': _pace
        }).timeout(const Duration(seconds: 45));
        if (stale()) return;
        await feed(audio!['rate'] as int, audio['pcm'] as Uint8List);
      }
      if (!stale() && rate != 0) {
        _pcmPlayer.endOfSpeech();
        await _pcmPlayer.waitUntilDone();
      }
    } catch (_) {
      if (!stale()) {
        onNotice?.call(
            'Voice unavailable. Choose or install a voice in Settings → Speech provider.');
        await _pcmPlayer.stop();
      }
    } finally {
      client.close();
      if (identical(client, _elevenClient)) _elevenClient = null;
      if (!stale() && !_isHolding) setState(VoiceState.idle);
    }
  }

  void prepareSpeech() {
    unawaited(_pcmPlayer.ensureInitialised());
  }

  Future<void> previewReadVoice(String language, String text, String id) async {
    await stopPlayback();
    if (_disposed || _isHolding) return;
    final generation = ++_playbackGeneration;
    _isPlaybackCancelled = false;
    setState(VoiceState.thinking);
    _pcmPlayer.gain = await _settingsService.getVolume();
    if (generation == _playbackGeneration) {
      await _readReplies(Stream.value(text), generation, 'offline', language,
          previewVoice: id);
    }
  }

  Future<void> speakChunks(
    Stream<String> textStream, {
    bool? overrideSpeakReplies,
  }) async {
    final before = _playbackGeneration;
    final speakAllowed =
        overrideSpeakReplies ?? await _settingsService.getSpeakReplies();
    if (!speakAllowed || before != _playbackGeneration || _disposed) return;

    _playbackGeneration++;
    final currentGen = _playbackGeneration;
    _isPlaybackCancelled = false;
    setState(VoiceState.thinking);

    _pcmPlayer.gain = await _settingsService.getVolume();
    final provider = await _settingsService.speechProvider();
    final speechSpeed = await _settingsService.getSpeechSpeed();
    final locale = await _settingsService.getSttLanguage();
    if (currentGen != _playbackGeneration) return;
    if (provider == 'offline' ||
        provider == 'eleven' ||
        speechLanguage('', locale) != 'en') {
      return _readReplies(textStream, currentGen, provider, locale,
          rateOverride: speechSpeed);
    }
    final fishKey = await _settingsService.getFishApiKey();
    final voiceId = await _settingsService.getFishVoiceId();
    final choice = await _settingsService.getFishModel();
    _pace = speechSpeed;
    final isCapReached = await _settingsService.isFishDailyCapReached();

    // Preferred route: stream text into Fish's live socket and play the PCM
    // as it lands, so synthesis overlaps generation instead of following it.
    // Falls through to the per-chunk REST path below when the socket cannot
    // be established — a long-lived connection on a mobile network is not
    // something to depend on without a way back.
    if (currentGen != _playbackGeneration) return;
    if (fishKey.trim().isEmpty || isCapReached) {
      onNotice?.call('Fish Audio unavailable. Using offline speech.');
      return _readReplies(textStream, currentGen, 'offline', locale,
          rateOverride: speechSpeed);
    }
    var fishModel = await _settingsService.fishTier.resolve(choice, fishKey);
    if (currentGen != _playbackGeneration) return;
    void switchToFree() {
      if (currentGen != _playbackGeneration || fishModel != fishPaid) return;
      fishModel = kDefaultFishModel;
      _settingsService.fishTier.denied();
      onNotice?.call(fishFallbackNotice);
    }

    var remainingText = textStream;
    if (_streamingWorthTrying) {
      // Duplicate the single-subscription token stream while the socket opens.
      // The backup queues tokens until we know whether REST needs them.
      final primary = StreamController<String>();
      final backup = StreamController<String>();
      final source = textStream.listen((token) {
        if (!primary.isClosed) primary.add(token);
        if (!backup.isClosed) backup.add(token);
      }, onDone: () {
        primary.close();
        backup.close();
      }, onError: (Object e) {
        primary.close();
        backup.close();
      }, cancelOnError: true);
      backup.onCancel = source.cancel;
      final streamed = await _speakStreaming(
        textStream: primary.stream,
        apiKey: fishKey,
        voiceId: voiceId,
        model: fishModel,
        speed: speechSpeed,
        generation: currentGen,
        onFree: switchToFree,
      );
      primary.close();
      if (streamed || currentGen != _playbackGeneration) {
        await source.cancel();
        backup.close();
      }
      if (currentGen != _playbackGeneration) return;
      if (streamed) {
        setState(VoiceState.idle);
        return;
      }
      // Opening the socket costs time, and a network that refused it once will
      // usually refuse it again. Stand down briefly rather than making every
      // reply wait on the same failure before falling back.
      _streamingDownUntil = DateTime.now().add(const Duration(minutes: 2));
      _words.clear();
      remainingText = backup.stream;
    }

    bool useFish = true;

    final chunkStream = _bufferStreamIntoSpeechChunks(remainingText);

    final preparedChunks = <_PreparedChunk>[];
    bool streamFinished = false;

    int currentlyPlayingIndex = 0;
    int nextChunkToSynthesizeIndex = 0;

    // Background producer: buffers chunks and starts synthesis up to 2 ahead
    void startProducer() async {
      try {
        await for (final rawChunk in chunkStream) {
          if (_isPlaybackCancelled || currentGen != _playbackGeneration) break;
          final clean = sanitizeTextForSpeech(rawChunk);
          if (clean.isEmpty) continue;

          final chunkIndex = nextChunkToSynthesizeIndex++;

          // Concurrency limit: wait if prefetch is already 2 chunks ahead of playing
          while ((chunkIndex - currentlyPlayingIndex) > 2 &&
              !_isPlaybackCancelled &&
              currentGen == _playbackGeneration) {
            await Future.delayed(const Duration(milliseconds: 25));
          }

          if (_isPlaybackCancelled || currentGen != _playbackGeneration) break;

          Future<_ChunkAudioResult> audioFuture;
          if (useFish) {
            audioFuture = _synthesizeFishChunk(
              apiKey: fishKey,
              cleanText: clean,
              voiceId: voiceId,
              model: fishModel,
              speed: speechSpeed,
              onDisableFish: () => useFish = false,
              onFree: switchToFree,
            );
          } else {
            audioFuture = Future.value(const _ChunkAudioResult());
          }

          preparedChunks.add(_PreparedChunk(chunkIndex, clean, audioFuture));
        }
      } catch (e) {
        debugPrint('[VoiceService] Stream chunking error: $e');
      } finally {
        streamFinished = true;
      }
    }

    startProducer();

    // Foreground consumer: sequentially plays chunks in strict arrival order
    int playIndex = 0;
    while (!_isPlaybackCancelled && currentGen == _playbackGeneration) {
      if (playIndex >= preparedChunks.length) {
        if (streamFinished) break;
        // Wait for more chunks to be yielded by producer
        await Future.delayed(const Duration(milliseconds: 25));
        continue;
      }

      final item = preparedChunks[playIndex];
      currentlyPlayingIndex = item.index;

      final audioResult = await item.audioFuture;
      if (_isPlaybackCancelled || currentGen != _playbackGeneration) break;

      if (!audioResult.failed &&
          audioResult.bytes != null &&
          audioResult.bytes!.isNotEmpty) {
        try {
          _words.addAll(item.cleanText.split(' '));
          setState(VoiceState.speaking);
          await _playAudioBytes(
              audioResult.bytes!, audioResult.localRate ? speechSpeed : 1);
        } catch (e) {
          debugPrint('[VoiceService] Audio playback error: $e');
        }
      } else {
        await _readReplies(
            Stream.value(item.cleanText), currentGen, 'offline', locale,
            rateOverride: speechSpeed);
      }

      playIndex++;
    }

    if (!_isPlaybackCancelled &&
        currentGen == _playbackGeneration &&
        !_isHolding) {
      setState(VoiceState.idle);
    }
  }

  Future<_ChunkAudioResult> _synthesizeFishChunk({
    required String apiKey,
    required String cleanText,
    required String voiceId,
    required String model,
    required double speed,
    required VoidCallback onDisableFish,
    required VoidCallback onFree,
  }) async {
    try {
      final clip = await _fishAudioService.render(
        onFree: onFree,
        apiKey: apiKey,
        text: cleanText,
        voiceId: voiceId,
        model: model,
        speed: speed,
      );

      if (clip.bytes.isNotEmpty) {
        await _settingsService.recordFishUsage(cleanText.length);
        return _ChunkAudioResult(
            bytes: clip.bytes, localRate: localFishRate(clip.model));
      }
      return const _ChunkAudioResult(failed: true);
    } catch (e) {
      final friendlyErr = sanitizeErrorMessage(e, apiKey);
      debugPrint('[VoiceService] Fish Audio failed on chunk: $friendlyErr');
      onDisableFish();
      onNotice?.call('Jarvis voice unavailable: $friendlyErr');
      return _ChunkAudioResult(failed: true, error: friendlyErr);
    }
  }

  /// User-friendly, safe error message formatter that strips API keys and secrets.
  static String sanitizeErrorMessage(dynamic error, [String? secretKey]) {
    var msg = error.toString().replaceFirst('Exception: ', '');
    if (secretKey != null && secretKey.trim().isNotEmpty) {
      msg = msg.replaceAll(secretKey.trim(), '[REDACTED]');
    }
    msg = msg.replaceAll(
      RegExp(r'(?:Bearer\s+|api[_-]?key[:=]\s*)[a-zA-Z0-9_\-\.]{8,}',
          caseSensitive: false),
      '[REDACTED]',
    );
    if (msg.contains('401') || msg.contains('403')) {
      return 'Authentication failed (401). Check Fish Audio key in Settings.';
    }
    if (msg.contains('402')) {
      return 'Fish Audio credits exhausted (402).';
    }
    if (msg.contains('429')) {
      return 'Rate limit reached (429).';
    }
    if (msg.contains('SocketException') ||
        msg.contains('Network is unreachable')) {
      return 'Network connection error.';
    }
    return msg;
  }

  /// Speaks a single complete text response.
  Future<void> speakIntroduction(String line) =>
      speakChunks(Stream.value(line));

  Future<void> speakText(
    String fullText, {
    bool? overrideSpeakReplies,
  }) async {
    final stream = Stream<String>.value(fullText);
    await speakChunks(stream, overrideSpeakReplies: overrideSpeakReplies);
  }

  /// Plays MP3 audio bytes sequentially.
  Future<void> _playAudioBytes(Uint8List bytes, double speed) async {
    if (_isPlaybackCancelled) return;
    final generation = _playbackGeneration;
    bool stale() => generation != _playbackGeneration || _isPlaybackCancelled;
    final finished = _currentPlaybackCompleter = Completer<void>();

    final tempFile = File(
        '${Directory.systemTemp.path}/jarvis_speech_${DateTime.now().microsecondsSinceEpoch}.mp3');
    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      if (stale()) return;

      if (_audioPlayer is DefaultAudioPlayer) {
        await _audioPlayer.rate(speed);
      }
      if (stale()) return;
      await _audioPlayer.play(DeviceFileSource(tempFile.path));
      try {
        await finished.future.timeout(const Duration(seconds: 45));
      } on TimeoutException {
        debugPrint(
            '[VoiceService] Audio playback timed out waiting for platform completion');
      }
    } catch (e) {
      debugPrint('[VoiceService] Audio playback error: $e');
    } finally {
      try {
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {}
    }
  }

  /// Buffers streamed tokens into complete sentence and clause chunks.
  Stream<String> _bufferStreamIntoSpeechChunks(Stream<String> tokenStream,
      {bool wholeSentences = false}) async* {
    var buffer = '';
    var sentCount = 0;

    await for (final token in tokenStream) {
      if (_isPlaybackCancelled) break;
      buffer += token;
      while (buffer.isNotEmpty) {
        // Check for complete sentence
        final sentenceCut = findSentenceBoundary(buffer, minLength: 4);
        if (sentenceCut > 0) {
          final chunk = buffer.substring(0, sentenceCut).trim();
          buffer = buffer.substring(sentenceCut).trimLeft();
          if (chunk.isNotEmpty) {
            sentCount++;
            yield chunk;
            continue;
          }
        }

        // Check clause boundary if buffer has grown
        final clauseCut = findClauseBoundary(buffer, sentCount: sentCount);
        if (!wholeSentences && clauseCut > 0 && buffer.length > 30) {
          final chunk = buffer.substring(0, clauseCut).trim();
          buffer = buffer.substring(clauseCut).trimLeft();
          if (chunk.isNotEmpty) {
            sentCount++;
            yield chunk;
            continue;
          }
        }

        // Safety run-on flush at 160+ chars
        final safetyCut = findSafetyFlushBoundary(buffer);
        if (safetyCut > 0) {
          final chunk = buffer.substring(0, safetyCut).trim();
          buffer = buffer.substring(safetyCut).trimLeft();
          if (chunk.isNotEmpty) {
            sentCount++;
            yield chunk;
            continue;
          }
        }
        break;
      }
    }

    // Flush any remaining buffer
    final remaining = buffer.trim();
    if (remaining.isNotEmpty && !_isPlaybackCancelled) {
      yield remaining;
    }
  }

  void dispose() {
    _disposed = true;
    endLive();
    _isHolding = false;
    _invalidateSession();
    if (_isSttInitialized) unawaited(_speechRecognizer.cancel());
    unawaited(stopPlayback().whenComplete(() {
      _pcmPlayer.dispose();
      _audioPlayer.dispose();
    }));
    energy.dispose();
    caption.dispose();
    _playerCompleteSub?.cancel();
    stateNotifier.dispose();
  }
}
