import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const offlineChannel = MethodChannel('jarvis/offline');
const defaultElevenVoice = '6WwXjDDEMyNmFG95zycZ';

String speechLanguage(String text, String locale) {
  if (RegExp(r'[\u0B80-\u0BFF]').hasMatch(text)) return 'ta';
  if (RegExp(r'[\u0D00-\u0D7F]').hasMatch(text)) return 'ml';
  return locale.startsWith('ta')
      ? 'ta'
      : locale.startsWith('ml')
          ? 'ml'
          : 'en';
}

Stream<Uint8List> elevenSpeech(http.Client client, String key, String voice,
    String text, double speed) async* {
  if (key.trim().isEmpty ||
      !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(voice)) {
    throw const FormatException('Check your ElevenLabs key and voice ID.');
  }
  final request = http.Request(
      'POST',
      Uri.https('api.elevenlabs.io', '/v1/text-to-speech/$voice/stream',
          {'output_format': 'pcm_24000'}))
    ..followRedirects = false
    ..headers.addAll({'xi-api-key': key, 'Content-Type': 'application/json'})
    ..bodyBytes = utf8.encode(jsonEncode({
      'text': text,
      'model_id': 'eleven_flash_v2_5',
      'language_code': 'en',
      'voice_settings': {
        'speed': speed.clamp(.7, 1.2),
        'stability': .5,
        'similarity_boost': .8
      }
    }));
  final response =
      await client.send(request).timeout(const Duration(seconds: 10));
  if (response.statusCode != 200 ||
      (response.headers['content-type'] ?? '').contains('json')) {
    await response.stream.listen(null).cancel();
    throw http.ClientException('ElevenLabs HTTP ${response.statusCode}');
  }
  int? odd;
  await for (final bytes
      in response.stream.timeout(const Duration(seconds: 10))) {
    if (bytes.isEmpty) continue;
    final data = Uint8List.fromList([if (odd != null) odd, ...bytes]);
    odd = data.length.isOdd ? data.last : null;
    if (data.length >= 2) {
      yield Uint8List.sublistView(data, 0, data.length & ~1);
    }
  }
  if (odd != null) throw const FormatException('Incomplete PCM');
}
