import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class Gmail {
  static const channel = MethodChannel('jarvis/gmail');
  static Future<String> authorize() async {
    final token = await channel.invokeMethod<String>('authorize');
    if (token == null || token.isEmpty) throw const FormatException();
    return token;
  }

  // Fetch only inbox previews. Never mark messages read or load attachments.
  static Future<List<String>> previews(
      String token, bool unread, http.Client client) async {
    Future<Map> get(String path, Map<String, String> query) async {
      final request = http.Request(
          'GET',
          Uri.https('gmail.googleapis.com', '/gmail/v1/users/me/messages$path',
              query))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $token';
      final response =
          await http.Response.fromStream(await client.send(request));
      if (response.statusCode != 200) {
        throw const FormatException('Inbox unavailable');
      }
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    }

    final list = await get('', {
      'q': unread ? 'in:inbox is:unread' : 'in:inbox',
      'maxResults': '5',
      'fields': 'messages(id)'
    });
    return Future.wait(
        (list['messages'] as List? ?? []).take(5).map((row) async {
      final id = Uri.encodeComponent(row['id'] as String);
      final message = await get(
          '/$id', {'format': 'full', 'fields': 'snippet,payload/headers'});
      final headers = message['payload']?['headers'] as List? ?? [];
      final fields = [
        for (final h in headers)
          if (['from', 'subject'].contains(h['name']?.toString().toLowerCase()))
            h['value'],
        message['snippet']
      ];
      return fields
          .whereType<String>()
          .join(' — ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .split('')
          .take(650)
          .join();
    }));
  }
}
