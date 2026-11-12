import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../nvidia_defaults.dart';
import 'fish_audio_service.dart';
import 'settings_service.dart';

enum VoiceState {
  idle,
  listening,
  thinking,
  speaking,
}

/// Fallback reason or notification callback for UI toasts/notices.
typedef VoiceNoticeCallback = void Function(String message);

class VoiceService {
  final SettingsService _settingsService;
  final FishAudioService _fishAudioService;
  final stt.SpeechToText _speechRecognizer;
  final AudioPlayer _audioPlayer;
  final FlutterTts _flutterTts;

  VoiceState _state = VoiceState.idle;
  VoiceState get state => _state;

  final ValueNotifier<VoiceState> stateNotifier =
      ValueNotifier<VoiceState>(VoiceState.idle);

  VoiceNoticeCallback? onNotice;

  // ── STT State ──────────────────────────────────────────────
  bool _isHolding = false;
  bool _isSttInitialized = false;
  String _accumulatedTranscript = '';
  String _activePartialTranscript = '';
  void Function(String transcript)? _onPartialTranscript;

  // ── TTS Queue & Playback State ──────────────────────────────
  bool _isCancelled = false;
  Completer<void>? _currentPlaybackCompleter;
  StreamSubscription? _playerCompleteSub;

  VoiceService({
    SettingsService? settingsService,
    FishAudioService? fishAudioService,
    stt.SpeechToText? speechRecognizer,
    AudioPlayer? audioPlayer,
    FlutterTts? flutterTts,
  })  : _settingsService = settingsService ?? SettingsService(),
        _fishAudioService = fishAudioService ?? FishAudioService(),
        _speechRecognizer = speechRecognizer ?? stt.SpeechToText(),
        _audioPlayer = audioPlayer ?? AudioPlayer(),
        _flutterTts = flutterTts ?? FlutterTts() {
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

  void setState(VoiceState newState) {
    _state = newState;
    stateNotifier.value = newState;
  }

  // ── Speech-To-Text (Hold to Talk) ──────────────────────────

  /// Initializes the speech recognizer if not already initialized.
  Future<bool> initSpeech() async {
    if (_isSttInitialized) return true;
    try {
      _isSttInitialized = await _speechRecognizer.initialize(
        onError: (SpeechRecognitionError error) {
          debugPrint('[VoiceService] STT error: ${error.errorMsg}');
          // If listening stopped prematurely while user is still holding, restart
          if (_isHolding && !_isCancelled) {
            _restartListening();
          }
        },
        onStatus: (status) {
          debugPrint('[VoiceService] STT status: $status');
          if (status == 'notListening' && _isHolding && !_isCancelled) {
            _restartListening();
          }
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
  Future<bool> startListening({
    void Function(String transcript)? onPartial,
  }) async {
    _isHolding = true;
    _isCancelled = false;
    _accumulatedTranscript = '';
    _activePartialTranscript = '';
    _onPartialTranscript = onPartial;

    // Interrupt any ongoing speech playback
    await stopPlayback();

    final ok = await initSpeech();
    if (!ok) {
      onNotice?.call('Speech recognition unavailable on this device.');
      return false;
    }

    setState(VoiceState.listening);
    await _startRecognizerSession();
    return true;
  }

  Future<void> _startRecognizerSession() async {
    if (!_isHolding || _isCancelled) return;

    final lang = await _settingsService.getSttLanguage();
    final preferOffline =
        await _settingsService.getPreferOfflineRecognition();

    try {
      await _speechRecognizer.listen(
        onResult: (result) {
          _activePartialTranscript = result.recognizedWords;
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
    } catch (e) {
      debugPrint('[VoiceService] STT listen error: $e');
    }
  }

  void _restartListening() {
    if (!_isHolding || _isCancelled) return;
    if (_activePartialTranscript.trim().isNotEmpty) {
      _accumulatedTranscript = _combineTranscripts(
          _accumulatedTranscript, _activePartialTranscript.trim());
      _activePartialTranscript = '';
    }
    Timer(const Duration(milliseconds: 150), () {
      if (_isHolding && !_isCancelled) {
        _startRecognizerSession();
      }
    });
  }

  String _combineTranscripts(String prefix, String current) {
    final p = prefix.trim();
    final c = current.trim();
    if (p.isEmpty) return c;
    if (c.isEmpty) return p;
    return '$p $c';
  }

  /// Called when the user releases the mic button to finalize speech.
  Future<String> stopListening() async {
    _isHolding = false;
    try {
      await _speechRecognizer.stop();
    } catch (_) {}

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
    _isCancelled = true;
    _accumulatedTranscript = '';
    _activePartialTranscript = '';
    try {
      await _speechRecognizer.cancel();
    } catch (_) {}
    setState(VoiceState.idle);
  }

  // ── Speech Synthesis (TTS & Fish Audio) ─────────────────────

  /// Barge-in: stops audio immediately, clears queue, and resets state.
  Future<void> stopPlayback() async {
    _isCancelled = true;
    try {
      await _audioPlayer.stop();
    } catch (_) {}
    try {
      await _flutterTts.stop();
    } catch (_) {}
    if (_currentPlaybackCompleter != null &&
        !_currentPlaybackCompleter!.isCompleted) {
      _currentPlaybackCompleter!.complete();
    }
    if (_state == VoiceState.speaking || _state == VoiceState.thinking) {
      setState(VoiceState.idle);
    }
  }

  /// Synthesizes and plays a list of speakable text chunks sequentially,
  /// prefetching chunk N+1 while chunk N is playing to minimize latency.
  Future<void> speakChunks(
    Stream<String> textStream, {
    bool? overrideSpeakReplies,
  }) async {
    final speakAllowed =
        overrideSpeakReplies ?? await _settingsService.getSpeakReplies();
    if (!speakAllowed) return;

    _isCancelled = false;
    setState(VoiceState.speaking);

    final fishKey = await _settingsService.getFishApiKey();
    final voiceId = await _settingsService.getFishVoiceId();
    final fishModel = await _settingsService.getFishModel();
    final fallbackAllowed =
        await _settingsService.getFallbackToPhoneVoice();
    final isCapReached = await _settingsService.isFishDailyCapReached();

    bool useFish = fishKey.trim().isNotEmpty && !isCapReached;

    // Buffer LLM stream into speakable chunks
    final chunkStream = _bufferStreamIntoSpeechChunks(textStream);

    // Pipeline: sequentially play each chunk
    await for (final chunk in chunkStream) {
      if (_isCancelled) break;
      final clean = sanitizeTextForSpeech(chunk);
      if (clean.isEmpty) continue;

      bool chunkPlayed = false;

      if (useFish) {
        try {
          final audioBytes = await _fishAudioService.synthesize(
            apiKey: fishKey,
            text: clean,
            voiceId: voiceId,
            model: fishModel,
          );

          if (_isCancelled) break;

          if (audioBytes.isNotEmpty) {
            await _settingsService.recordFishUsage(clean.length);
            await _playAudioBytes(audioBytes);
            chunkPlayed = true;
          }
        } catch (e) {
          debugPrint('[VoiceService] Fish Audio failed on chunk: $e');
          // If auth or credits fail, disable Fish Audio for the remainder of this message
          useFish = false;
          if (fallbackAllowed) {
            onNotice?.call(
                'Fish Audio unavailable ($e). Falling back to system voice.');
          } else {
            onNotice?.call('Fish Audio failed: $e');
          }
        }
      }

      if (!chunkPlayed && fallbackAllowed && !_isCancelled) {
        await _playNativeTts(clean);
      }
    }

    if (!_isCancelled && _state == VoiceState.speaking) {
      setState(VoiceState.idle);
    }
  }

  /// Speaks a single complete text response.
  Future<void> speakText(
    String fullText, {
    bool? overrideSpeakReplies,
  }) async {
    final stream = Stream<String>.value(fullText);
    await speakChunks(stream, overrideSpeakReplies: overrideSpeakReplies);
  }

  /// Plays MP3 audio bytes sequentially.
  Future<void> _playAudioBytes(Uint8List bytes) async {
    if (_isCancelled) return;
    _currentPlaybackCompleter = Completer<void>();

    try {
      // Write to a temporary file for rock-solid playback across Android versions
      final tempFile = File(
          '${Directory.systemTemp.path}/jarvis_speech_${DateTime.now().microsecondsSinceEpoch}.mp3');
      await tempFile.writeAsBytes(bytes, flush: true);

      await _audioPlayer.play(DeviceFileSource(tempFile.path));
      try {
        await _currentPlaybackCompleter!.future
            .timeout(const Duration(seconds: 45));
      } on TimeoutException {
        debugPrint(
            '[VoiceService] Audio playback timed out waiting for platform completion');
      }

      // Clean up temporary file
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    } catch (e) {
      debugPrint('[VoiceService] Audio playback error: $e');
    }
  }

  /// Plays text using FlutterTts native Android voice.
  Future<void> _playNativeTts(String text) async {
    if (_isCancelled) return;
    _currentPlaybackCompleter = Completer<void>();

    try {
      await _flutterTts.setLanguage('en-GB'); // British accent preference
      await _flutterTts.setPitch(0.92); // Slightly lower pitch for Jarvis persona
      await _flutterTts.setSpeechRate(0.5);

      _flutterTts.setCompletionHandler(() {
        if (_currentPlaybackCompleter != null &&
            !_currentPlaybackCompleter!.isCompleted) {
          _currentPlaybackCompleter!.complete();
        }
      });

      _flutterTts.setCancelHandler(() {
        if (_currentPlaybackCompleter != null &&
            !_currentPlaybackCompleter!.isCompleted) {
          _currentPlaybackCompleter!.complete();
        }
      });

      _flutterTts.setErrorHandler((_) {
        if (_currentPlaybackCompleter != null &&
            !_currentPlaybackCompleter!.isCompleted) {
          _currentPlaybackCompleter!.complete();
        }
      });

      await _flutterTts.speak(text);
      try {
        await _currentPlaybackCompleter!.future
            .timeout(const Duration(seconds: 45));
      } on TimeoutException {
        debugPrint(
            '[VoiceService] Native TTS timed out waiting for platform completion');
      }
    } catch (e) {
      debugPrint('[VoiceService] Native TTS error: $e');
    }
  }

  /// Buffers streamed tokens into complete sentence and clause chunks.
  Stream<String> _bufferStreamIntoSpeechChunks(Stream<String> tokenStream) async* {
    var buffer = '';
    var sentCount = 0;

    await for (final token in tokenStream) {
      if (_isCancelled) break;
      buffer += token;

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

      // Check for early speech start on first sentence
      if (sentCount == 0) {
        final earlyCut = findEarlySpeechBoundary(buffer, sentCount);
        if (earlyCut > 0) {
          final chunk = buffer.substring(0, earlyCut).trim();
          buffer = buffer.substring(earlyCut).trimLeft();
          if (chunk.isNotEmpty) {
            sentCount++;
            yield chunk;
            continue;
          }
        }
      }

      // Check clause boundary if buffer has grown
      final clauseCut = findClauseBoundary(buffer, sentCount: sentCount);
      if (clauseCut > 0 && buffer.length > 30) {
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
    }

    // Flush any remaining buffer
    final remaining = buffer.trim();
    if (remaining.isNotEmpty && !_isCancelled) {
      yield remaining;
    }
  }

  void dispose() {
    _playerCompleteSub?.cancel();
    _audioPlayer.dispose();
    stateNotifier.dispose();
  }
}
