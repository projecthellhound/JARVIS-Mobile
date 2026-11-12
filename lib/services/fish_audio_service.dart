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
  final http.Client _client;

  FishAudioService({http.Client? client}) : _client = client ?? http.Client();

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
  }) async {
    final cleanText = sanitizeTextForSpeech(text);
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
      'model': model,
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
