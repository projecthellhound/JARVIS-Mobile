import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class StudioSpeech {
  static Future<Uint8List> generate(http.Client client, int port, String token,
      String text, double speed) async {
    if (port < 1 ||
        port > 65535 ||
        token.trim().isEmpty ||
        text.length > 2000) {
      throw const FormatException();
    }
    // A local bearer token may never travel to another host, even via redirects.
    final request = http.Request(
        'POST',
        Uri(
            scheme: 'http',
            host: '127.0.0.1',
            port: port,
            path: '/v1/audio/speech'))
      ..followRedirects = false
      ..headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token'
      })
      ..body = jsonEncode({
        'input': text,
        'voice': 'default',
        'speed': speed.clamp(.5, 2),
        'response_format': 'mp3'
      });
    final response = await http.Response.fromStream(await client.send(request));
    if (response.statusCode != 200 ||
        response.bodyBytes.isEmpty ||
        response.headers['content-type']?.contains('json') == true) {
      throw const FormatException();
    }
    return response.bodyBytes;
  }
}
