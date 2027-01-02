import 'fish_profile.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

import '../nvidia_defaults.dart';

/// Exception thrown when Fish Audio synthesis fails.
class FishAudioException implements Exception {
  final String message;
  final int? statusCode;

  FishAudioException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class FishAudioService {
  http.Client _client;
  final http.Client Function() _newClient;

  FishAudioService({http.Client? client, http.Client Function()? clientFactory})
      : _newClient = clientFactory ?? http.Client.new,
        _client = client ?? (clientFactory ?? http.Client.new)();

  /// Abandon any synthesis currently on the wire.
  ///
  /// Closing the client aborts in-flight requests rather than letting them run
  /// to completion and be discarded on arrival. Without this a barge-in still
  /// paid for, waited on, and decoded audio nobody would ever hear — and on
  /// Fish's free tier that audio is also billed against the character cap.
  ///
  /// The old client is always closed, then replaced, so the next turn starts
  /// on a healthy connection.
  void abortInFlight() {
    final old = _client;
    _client = _newClient();
    try {
      old.close();
    } catch (_) {
      // Already closed, or closed mid-request: both are the desired state.
    }
  }

  /// Warms up HTTP / TLS connection in background.
  Future<void> warmup({
    required String apiKey,
    String baseUrl = kDefaultFishBaseUrl,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) return;
    try {
      final uri = Uri.parse(baseUrl);
      await _client.head(
        uri,
        headers: {
          'Authorization': 'Bearer $trimmedKey',
        },
      ).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Warmup is best-effort
    }
  }

  Future<({Uint8List bytes, String model})> render({
    required String apiKey,
    required String text,
    required String voiceId,
    required String model,
    required double speed,
    void Function()? onFree,
  }) async {
    final connection = _client;
    Future<Uint8List> run(String tier) => synthesize(
        apiKey: apiKey,
        text: text,
        voiceId: voiceId,
        model: tier,
        speed: speed);
    try {
      return (bytes: await run(model), model: model);
    } on FishAudioException catch (e) {
      if (!identical(connection, _client) ||
          model != fishPaid ||
          !fishDenied(e.statusCode)) {
        rethrow;
      }
      onFree?.call();
      return (bytes: await run(kDefaultFishModel), model: kDefaultFishModel);
    }
  }

  /// Synthesizes [text] using Fish Audio REST TTS endpoint.
  ///
  /// Ported from desktop `jarvis_voice.py:1464-1488`.
  /// Returns MP3 audio bytes on success.
  /// Throws [FishAudioException] on authentication, credit exhaustion, rate limit,
  /// or network failures without leaking API keys.
  Future<Uint8List> synthesize({
    required String apiKey,
    required String text,
    String voiceId = kDefaultFishVoiceId,
    String model = kDefaultFishModel,
    String baseUrl = kDefaultFishBaseUrl,
    double speed = kDefaultSpeechSpeed,
  }) async {
    final cleanText = fishText(text, model);
    if (cleanText.isEmpty) {
      return Uint8List(0);
    }

    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw FishAudioException('Fish Audio API key is not configured.');
    }

    final uri = Uri.parse(baseUrl);
    final headers = {
      'Authorization': 'Bearer $trimmedKey',
      'Content-Type': 'application/json',
      'model': model,
    };

    final payload = jsonEncode({
      'text': cleanText,
      'reference_id': voiceId,
      'format': 'mp3',
      ...fishOptions(model, speed),
    });

    http.Response response;
    try {
      response = await _client
          .post(uri, headers: headers, body: payload)
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      if (e is FishAudioException) rethrow;
      throw FishAudioException('Fish Audio connection failed: $e');
    }

    final code = response.statusCode;
    if (code == 200 && response.bodyBytes.isNotEmpty) {
      return response.bodyBytes;
    }

    if (code == 401 || code == 403) {
      throw FishAudioException(
        'Voice authentication failed ($code). Check your Fish Audio API key.',
        statusCode: code,
      );
    }

    if (code == 402 || response.body.toLowerCase().contains('insufficient')) {
      throw FishAudioException(
        'Fish Audio credit depleted ($code).',
        statusCode: code,
      );
    }

    if (code == 429) {
      throw FishAudioException(
        'Fish Audio rate limit reached ($code). Please wait.',
        statusCode: code,
      );
    }

    throw FishAudioException(
      'Fish Audio API returned status $code.',
      statusCode: code,
    );
  }
}
