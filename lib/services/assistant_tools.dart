import 'clock_format.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

typedef ToolResult = ({String title, String text, Uri? source, bool speak});
ToolResult card(String title, String text, {Uri? source, bool speak = false}) =>
    (title: title, text: text, source: source, speak: speak);

class AssistantTool {
  final String kind, query;
  final bool rainQuestion;
  final bool tomorrow;
  final DateTime? due;
  const AssistantTool(this.kind,
      [this.query = '',
      this.rainQuestion = false,
      this.tomorrow = false,
      this.due]);
  static const channel = MethodChannel('jarvis/launch');

  String get reviewLabel {
    final value = int.tryParse(query) ?? -1;
    if (kind == 'alarm') {
      return clock12(DateTime(2000, 1, 1, value ~/ 60, value % 60));
    }
    if (kind != 'timer') return query;
    final parts = <String>[];
    void add(int amount, String unit) {
      if (amount > 0) parts.add('$amount $unit${amount == 1 ? "" : "s"}');
    }

    add(value ~/ 3600, 'hour');
    add((value % 3600) ~/ 60, 'minute');
    add(value % 60, 'second');
    return parts.join(' ');
  }

  String? progress(String locale, String address) {
    final activity = switch (kind) {
      'system' when query == 'all' => 'Checking my systems',
      'weather' => 'Checking the forecast',
      'search' => 'Looking that up',
      'wiki' => 'Checking Wikipedia',
      'agenda' => 'Checking your calendar',
      'gmail' => 'Reviewing your inbox',
      _ => null
    };
    if (activity == null) return null;
    return switch (locale.split('-').first) {
      'ta' => 'இதோ, பார்த்துச் சொல்கிறேன்.',
      'ml' => 'ഇപ്പോൾ നോക്കാം.',
      _ =>
        address.trim().isEmpty ? '$activity now.' : '$activity now, $address.'
    };
  }

  Uri get url => switch (kind) {
        'navigate' => Uri.https('www.google.com', '/maps/dir/',
            {'api': '1', 'destination': query, 'dir_action': 'navigate'}),
        'map' => Uri.https(
            'www.google.com', '/maps/search/', {'api': '1', 'query': query}),
        _ => Uri.https('www.google.com', '/search', {'q': query}),
      };

  Future<ToolResult?> run(String locale) async {
    try {
      final lang = locale.split('-').first;
      if (kind == 'timer' || kind == 'alarm') {
        final value = int.tryParse(query);
        if (value == null ||
            (kind == 'timer'
                ? value < 1 || value >= 86400
                : value < 0 || value >= 1440)) {
          return card('Clock', 'Please tell me the exact time or duration.');
        }
        final opened = await channel.invokeMethod<bool>(
            kind, {kind == 'alarm' ? 'minutes' : 'seconds': value});
        return opened == true
            ? card('Clock',
                'I sent the $reviewLabel $kind to Clock. Check it there.')
            : card('Clock', 'I couldn’t open a compatible Clock app.');
      }
      if (kind == 'time' || kind == 'date') {
        final now = DateTime.now();
        const days = [
          'Monday',
          'Tuesday',
          'Wednesday',
          'Thursday',
          'Friday',
          'Saturday',
          'Sunday'
        ];
        const months = [
          'January',
          'February',
          'March',
          'April',
          'May',
          'June',
          'July',
          'August',
          'September',
          'October',
          'November',
          'December'
        ];
        if (kind == 'date') {
          return card('Calendar',
              'Today is ${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}, ${now.year}.');
        }
        return card('Local time',
            'It’s ${clock12(now)} on ${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}.');
      }
      if (const ['calculator', 'clock', 'phone settings'].contains(kind)) {
        if (await channel.invokeMethod<bool>(kind) == true) return null;
        return card('Unable to open', 'I couldn’t open $kind on this phone.');
      }
      if (kind == 'calendar' || kind == 'event') {
        if (await channel.invokeMethod<bool>(kind, {'title': query}) == true) {
          return null;
        }
        return card('Calendar', 'No compatible calendar app found.');
      }
      if (kind == 'access') {
        final flags = await channel.invokeMapMethod<String, bool>('access');
        if (flags == null) {
          return card('Permissions', 'Please check Settings → Permissions.');
        }
        String status(String key) => flags[key] == true ? 'allowed' : 'off';
        return card(
            'Android permissions',
            'I checked this phone just now. Calendar is ${status("calendar")}, '
                'approximate location is ${status("location")}, and microphone is ${status("microphone")}. '
                '${flags["calendar"] == true ? "I can read today’s or tomorrow’s schedule from your visible calendars." : "You can enable calendar access in Settings → Permissions."} ');
      }
      if (kind == 'agenda') {
        final rows = await channel.invokeListMethod<String>(
            'agenda', {'tomorrow': query == 'tomorrow'});
        return card(
            'Your calendar · $query',
            rows == null || rows.isEmpty
                ? 'Your visible calendars are clear $query.'
                : "You have ${rows.length == 1 ? 'one event' : '${rows.length} events'} $query. ${rows.join('. ')}.");
      }
      if (kind == 'weather') return await weather(lang);
      if (kind == 'wiki') {
        return await wiki(['ta', 'ml'].contains(lang) ? lang : 'en');
      }
      final target = kind == 'location'
          ? AssistantTool('map', (await coordinates()).join(',')).url
          : url;
      if (await launchUrl(target, mode: LaunchMode.externalApplication)) {
        return null;
      }
      return card(
          'Unable to open', 'Check that a browser or maps app is installed.');
    } on PlatformException catch (e) {
      return card(
          'Access unavailable',
          e.code == 'denied'
              ? 'Permission was declined. You can enable it in Android app settings.'
              : kind == 'agenda'
                  ? 'Could not read the calendar.'
                  : 'Check location services or specify a city.');
    } catch (_) {
      return card(
          'Unable to complete request', 'Check your connection and try again.');
    }
  }

  Future<List<String>> coordinates() async {
    final point = await channel.invokeListMethod<double>('location');
    return point!.map((x) => x.toStringAsFixed(2)).toList();
  }

  Future<Map<String, dynamic>> get(Uri uri) async {
    final response = await http.get(uri, headers: {
      'User-Agent':
          'JarvisMobile/1.1 (https://github.com/projecthellhound/JARVIS-Mobile)'
    }).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) throw const FormatException();
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<ToolResult> wiki(String lang) async {
    final host = '$lang.wikipedia.org';
    final data = await get(Uri.https(host, '/w/api.php', {
      'action': 'query',
      'generator': 'search',
      'gsrsearch': query,
      'gsrlimit': '1',
      'prop': 'extracts',
      'exintro': '1',
      'explaintext': '1',
      'exsentences': '2',
      'format': 'json',
      'formatversion': '2'
    }));
    final pages = data['query']?['pages'] as List?;
    if (pages == null || pages.isEmpty) {
      if (lang != 'en') return wiki('en');
      return card('Wikipedia', 'No matching article found.');
    }
    final page = pages.first;
    final body = (page['extract'] as String? ?? '').trim();
    return card('Wikipedia · ${page["title"]}',
        body.isEmpty ? 'Open the article to read more.' : body,
        source: Uri.https(
            host, '/w/index.php', {'curid': page['pageid'].toString()}),
        speak: body.isNotEmpty);
  }

  Future<ToolResult> weather(String lang) async {
    var place =
        switch (lang) { 'ta' => 'இங்கே', 'ml' => 'ഇവിടെ', _ => 'Near you' };
    late List<String> point;
    if (query.isEmpty) {
      point = await coordinates();
    } else {
      final results = (await get(Uri.https(
              'geocoding-api.open-meteo.com',
              '/v1/search',
              {'name': query, 'count': '1', 'language': lang})))['results']
          as List?;
      if (results == null || results.isEmpty) {
        return card('Weather', 'City not found. Try another spelling.');
      }
      final city = results.first;
      place = [city['name'], city['country']].whereType<String>().join(', ');
      point = [city['latitude'].toString(), city['longitude'].toString()];
    }
    final forecast = await get(Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': point.first,
      'longitude': point.last,
      'current':
          'temperature_2m,weather_code,relative_humidity_2m,apparent_temperature',
      'daily': 'precipitation_probability_max,temperature_2m_max',
      'timezone': 'auto',
      'forecast_days': tomorrow ? '2' : '1'
    }));
    final current = forecast['current'];
    final feels = (current['apparent_temperature'] as num).round();
    final day = tomorrow ? 1 : 0;
    final rain =
        (forecast['daily']['precipitation_probability_max'][day] as num?)
            ?.round();
    final high = (forecast['daily']['temperature_2m_max'][day] as num).round();
    if (tomorrow || rainQuestion) {
      final when = tomorrow ? 'tomorrow' : 'today';
      final text = switch (lang) {
        'ta' =>
          '$place. ${tomorrow ? "நாளை" : "இன்று"} மழை வாய்ப்பு ${rain == null ? "தெரியவில்லை" : "$rain சதவீதம்"}. அதிகபட்ச வெப்பநிலை $high டிகிரி.',
        'ml' =>
          '$place. ${tomorrow ? "നാളെ" : "ഇന്ന്"} മഴയ്ക്കുള്ള സാധ്യത ${rain == null ? "ലഭ്യമല്ല" : "$rain ശതമാനം"}. ഉയർന്ന താപനില $high ഡിഗ്രി.',
        _ =>
          "$place. ${rain == null ? 'I don’t have a rain estimate for $when.' : 'The peak chance of rain $when is $rain percent.'} The forecast high is $high degrees Celsius.${rain != null && rain >= 50 ? ' I’d take an umbrella.' : ''}"
      };
      return card('Forecast · Open-Meteo', text,
          source: Uri.https('open-meteo.com'), speak: true);
    }
    final outlook = switch (lang) {
      'ta' =>
        'இன்றைய அதிகபட்ச வெப்பநிலை $high டிகிரி. ${rain == null ? "" : "மழைக்கு $rain சதவீத வாய்ப்பு. ${rain >= 50 ? 'குடை எடுத்துக்கொள்ளுங்கள்.' : ''}"}',
      'ml' =>
        'ഇന്ന് പരമാവധി $high ഡിഗ്രി വരെ ആകാം. ${rain == null ? "" : "മഴയ്ക്ക് $rain ശതമാനം സാധ്യതയുണ്ട്. ${rain >= 50 ? 'കുട എടുത്തോളൂ.' : ''}"}',
      _ =>
        "It feels like $feels degrees, with a high of $high today. ${rain == null ? '' : "The peak chance of rain today is $rain percent. ${rain >= 50 ? 'I’d take an umbrella.' : ''}"}"
    };
    final temp = (current['temperature_2m'] as num).round();
    final humidity = current['relative_humidity_2m'];
    final conditions = switch (current['weather_code'] as int) {
      0 => ['clear skies', 'தெளிவான வானம்', 'തെളിഞ്ഞ ആകാശം'],
      <= 3 => ['cloudy skies', 'மேகமூட்டம்', 'മേഘാവൃതം'],
      <= 48 => ['fog', 'மூடுபனி', 'മൂടൽമഞ്ഞ്'],
      >= 95 => ['thunderstorms', 'இடியுடன் மழை', 'ഇടിമിന്നലോടു കൂടിയ മഴ'],
      >= 71 && <= 77 || 85 || 86 => ['snow', 'பனிப்பொழிவு', 'മഞ്ഞുവീഴ്ച'],
      _ => ['rain', 'மழை', 'മഴ']
    };
    final body = switch (lang) {
      'ta' =>
        '$place. இப்போது $temp டிகிரி செல்சியஸ். ${conditions[1]}. ஈரப்பதம் $humidity சதவீதம்.',
      'ml' =>
        '$place. ഇപ്പോൾ $temp ഡിഗ്രി സെൽഷ്യസ്. ${conditions[2]}. ഈർപ്പം $humidity ശതമാനം.',
      _ =>
        '$place. It’s $temp degrees Celsius with ${conditions[0]}. Humidity is $humidity percent.'
    };
    return card('Current weather · Open-Meteo', '$body $outlook'.trim(),
        source: Uri.https('open-meteo.com'), speak: true);
  }
}
