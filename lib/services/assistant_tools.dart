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
  const AssistantTool(this.kind,
      [this.query = '', this.rainQuestion = false, this.tomorrow = false]);
  static const channel = MethodChannel('jarvis/launch');

  // Run only on direct user input. Never parse assistant replies or web content.
  static AssistantTool? parse(String message) {
    final text = message
        .trim()
        .replaceFirst(
            RegExp(
                r'^(?:(?:hey )?jarvis[, ]+)?(?:please |can you |could you )?',
                caseSensitive: false),
            '')
        .replaceFirst(RegExp(r'[.?!]+$'), '')
        .trim();
    final lower = text.toLowerCase().replaceAll('’', "'");
    if ([
      'open calendar',
      'open my calendar',
      'show calendar',
      'காலண்டரைத் திற',
      'കലണ്ടർ തുറക്കൂ'
    ].contains(lower)) {
      return const AssistantTool('calendar');
    }
    if ([
      'where am i',
      'my location',
      'show my location',
      'நான் எங்கே இருக்கிறேன்',
      'ഞാൻ എവിടെയാണ്'
    ].contains(lower)) {
      return const AssistantTool('location');
    }
    final request = lower.replaceAll(RegExp(r'[,\s]+'), ' ').trim();
    final agenda = request
        .replaceFirst(
            RegExp(r'^(?:please |would you |can you |could you )*'), '')
        .replaceFirst(
            RegExp(
                r'^(?:see|read|look at|check) (?:my |the )?calendar (?:and )?'),
            '')
        .replaceFirst(
            RegExp(r'^(?:tell me |let me know |check |read out )'), '');
    if (RegExp(r"^(?:what(?:'s| is) (?:on )?my |my |show (?:me )?(?:my )?|read (?:my )?)?(?:agenda|schedule|calendar|appointments|events)(?: for)?(?: today| tomorrow)?$|^(?:today|tomorrow)'?s? (?:agenda|calendar|schedule|events)$|^what (?:do i have|is on my calendar) (?:today|tomorrow)$")
            .hasMatch(agenda) ||
        [
          'இன்றைய நிகழ்வுகள்',
          'நாளைய நிகழ்வுகள்',
          'ഇന്നത്തെ പരിപാടികൾ',
          'നാളത്തെ പരിപാടികൾ'
        ].contains(lower)) {
      return AssistantTool(
          'agenda',
          lower.contains(RegExp('tomorrow|நாளைய|നാളത്തെ'))
              ? 'tomorrow'
              : 'today');
    }
    if (RegExp(r'\b(?:permissions?|access to (?:my |the )?(?:calendars?|mic(?:rophone)?|location)|what (?:device )?access do you have|(?:see|access|use) my (?:calendar|location|microphone)$)\b')
            .hasMatch(request) &&
        !RegExp(r'^(?:search|google|wiki|explain|define)\b')
            .hasMatch(request)) {
      return const AssistantTool('access');
    }
    // Strip conversational lead-ins without changing the spelling of a place.
    final weatherText = text.replaceFirst(
        RegExp(
            r'^(?:(?:please|can you|could you|would you|see|tell me|find out|check|let me know|show me)\s+)+',
            caseSensitive: false),
        '');
    final weather = RegExp(
            r"^(?:(?:what(?:’s|s|\x27s| is| will be)|how(?:s|\x27s| is)|give me|is there|will it|is it|is it going to|will there be|do we have|are we expecting) )?(?:(?:the|any|a|chances?|of|possible|possibility|probability|for|current|today.s|tomorrow.s|local|some) )*(weather|temperature|forecast|rain(?:ing|fall)?|showers?|வானிலை|மழை|കാലാവസ്ഥ|മഴ)\b(.*)$",
            caseSensitive: false)
        .firstMatch(weatherText);
    if (weather != null) {
      var place = weather[2]!.trim();
      place = place.replaceFirst(
          RegExp(
              r'^(?:(?:like|report|forecast|expected|possible|chances?|today|tomorrow|right now|now|in|at|for|around|near)\b\s*)+',
              caseSensitive: false),
          '');
      place = place
          .replaceFirst(
              RegExp(
                  r'(?:\s+(?:right now|today|tomorrow|now|please|tonight))+$',
                  caseSensitive: false),
              '')
          .trim();
      if ([
        'here',
        'near me',
        'me',
        'my location',
        'my area',
        'outside',
        'my current location',
        'my city'
      ].contains(place.toLowerCase())) {
        place = '';
      }
      return AssistantTool(
          'weather',
          place,
          RegExp(r'rain|shower', caseSensitive: false).hasMatch(weather[1]!),
          lower.contains('tomorrow'));
    }
    final onWiki = RegExp(r'^(?:look up |search (?:for )?)?(.+) on wikipedia$',
            caseSensitive: false)
        .firstMatch(text);
    if (onWiki != null) return AssistantTool('wiki', onWiki[1]!);
    const commands = {
      'event':
          r'^(?:add|create|new)(?: a| an)? (?:calendar )?event(?: called| titled)?(?: (.+))?$',
      'weather':
          r"^(?:(?:what(?:’s|s|\x27s| is)|how(?:s|\x27s| is)|show me|tell me|check|give me)(?: the)? )?(?:current |today.s )?(?:weather|temperature|வானிலை|കാലാവസ്ഥ)(?: like| report| now| today| right now)?(?: (?:in |at |for )?(.+))?$",
      'wiki':
          r'^(?:search (?:on )?|look up (?:on )?)?(?:wikipedia|wiki|விக்கிபீடியா|വിക്കിപീഡിയ)(?: search)?(?: for| about| on)? (.+)$',
      'navigate':
          r'^(?:navigate to|directions to|get directions to|take me to|route to|வழிகாட்டு|വഴി കാണിക്കൂ) (.+)$',
      'map':
          r'^(?:find on maps|show on maps|map of|where is|maps|geo|வரைபடம்|ഭൂപടം) (.+)$',
      'search':
          r'^(?:search(?: (?:the )?(?:web|internet|google|online))?|web search|google|தேடு|തിരയൂ)(?: for)? (.+)$',
    };
    for (final command in commands.entries) {
      final match =
          RegExp(command.value, caseSensitive: false).firstMatch(text);
      if (match == null) continue;
      var term = (match[1] ?? '').trim();
      if (command.key == 'weather') {
        term = term.replaceFirst(
            RegExp(r' (?:today|now|right now)$', caseSensitive: false), '');
        if ([
          'here',
          'near me',
          'my location',
          'my area',
          'right now',
          'right',
          'outside',
          'இங்கே',
          'ഇവിടെ'
        ].contains(term.toLowerCase())) {
          term = '';
        }
      }
      return AssistantTool(command.key, term);
    }
    for (final pattern in {
      'weather':
          r'^(.+?)(?:இல்|யில்|യിൽ|ലെ)? (?:வானிலை|കാലാവസ്ഥ|weather)(?: today| now)?$',
      'search': r'^(.+) (?:தேடு|തിരയൂ)$',
      'navigate': r'^(.+)(?:க்கு வழி காட்டு|യിലേക്ക് വഴി കാണിക്കൂ)$'
    }.entries) {
      final match =
          RegExp(pattern.value, caseSensitive: false).firstMatch(text);
      if (match != null) return AssistantTool(pattern.key, match[1]!.trim());
    }
    return null;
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
                '${flags["calendar"] == true ? "I can read today’s or tomorrow’s schedule from your visible calendars." : "You can enable calendar access in Settings → Permissions."} '
                'I ask before sharing your location and listen while you hold the mic. '
                'These permissions are separate from saved preferences and recent chat history.');
      }
      if (kind == 'agenda') {
        final rows = await channel.invokeListMethod<String>(
            'agenda', {'tomorrow': query == 'tomorrow'});
        return card(
            'Your calendar · $query',
            rows == null || rows.isEmpty
                ? 'No events on your visible calendars.'
                : rows.join('\n\n'));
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
