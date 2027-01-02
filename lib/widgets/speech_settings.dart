import '../services/fish_profile.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/english_speech.dart';
import '../nvidia_defaults.dart';
import '../services/settings_service.dart';

class SpeechSettings extends StatefulWidget {
  final SettingsService settings;
  final Future<void> Function(String, String, String)? preview;
  const SpeechSettings(this.settings, {super.key, this.preview});
  @override
  State<SpeechSettings> createState() => _SpeechSettingsState();
}

class _SpeechSettingsState extends State<SpeechSettings>
    with WidgetsBindingObserver {
  static const labels = {'en': 'English', 'ta': 'Tamil', 'ml': 'Malayalam'};
  static const samples = {
    'en':
        'Welcome back, sir. All systems are online. Shall I bring up your schedule?',
    'ta': 'வணக்கம். உங்களுக்கு என்ன உதவி வேண்டும்?',
    'ml': 'നമസ്കാരം. ഞാൻ എങ്ങനെ സഹായിക്കട്ടെ?',
  };
  static const providers = {
    'offline': 'Speech Aloud · Offline',
    'eleven': 'ElevenLabs',
    'fish': 'Fish Audio'
  };
  final key = TextEditingController();
  final fishKey = TextEditingController();
  final selected = <String, String>{};
  List<Map<String, String>>? voices;
  String provider = 'offline';
  String? error;
  bool expanded = false;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (expanded && state == AppLifecycleState.resumed) refresh();
  }

  Future<void> load() async {
    final choice = await widget.settings.speechProvider();
    final saved = {
      for (final lang in labels.keys)
        lang: await widget.settings.playbackVoice(lang)
    };
    final api = await widget.settings.getFishApiKey();
    final secret = await widget.settings.elevenKey();
    if (!mounted) return;
    setState(() {
      provider = choice;
      fishKey.text = api;
      selected.addAll(saved);
      key.text = secret;
    });
  }

  Future<void> refresh() async {
    final request = ++revision;
    try {
      final items = await offlineChannel
          .invokeListMethod<dynamic>('list')
          .timeout(const Duration(seconds: 10));
      if (!mounted || request != revision) return;
      setState(() {
        voices = [
          for (final v in items ?? []) Map<String, String>.from(v as Map)
        ];
        error = voices!.isEmpty
            ? 'No downloaded voices found. Install voice data below.'
            : null;
      });
    } catch (_) {
      if (!mounted || request != revision) return;
      setState(() {
        voices = [];
        error =
            'Android speech is unavailable. Check your text-to-speech settings.';
      });
    }
  }

  List<Map<String, String>> options(String lang) {
    final all = voices!.where((v) => v['language'] == lang).toList();
    // Android also returns aliases for the current regional defaults.
    final distinct =
        all.where((v) => !v['name']!.endsWith('-language')).toList();
    if (lang != 'en' || distinct.length < 10) return all;
    final first = <Map<String, String>>[];
    for (final region in ['gb', 'in', 'us']) {
      first.addAll(distinct
          .where((v) => v['name']!.toLowerCase().startsWith('en-$region-'))
          .take(region == 'gb' ? 6 : 2));
    }
    return [
      ...first,
      ...distinct.where((v) => !first.contains(v)),
      ...all.where((v) => !distinct.contains(v))
    ];
  }

  Future<void> pick(String lang) async {
    final choices = options(lang);
    final current = selected[lang] ?? '';
    final id = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => VoicePicker(
            lang: lang,
            title: labels[lang]!,
            text: samples[lang]!,
            choices: choices,
            current: current,
            preview: widget.preview,
            speed: widget.settings.getSpeechSpeed()));
    if (!mounted || id == null) return;
    await widget.settings.setReadVoice(lang, id);
    if (lang == 'en') await widget.settings.setSpeechProvider('offline');
    if (mounted) {
      setState(() {
        if (lang == 'en') provider = 'offline';
        selected[lang] = id;
      });
    }
  }

  Widget selector(String lang) {
    final value = selected[lang] ?? '';
    final choices = options(lang);
    final missing = value != 'recommended' &&
        value.isNotEmpty &&
        !choices.any((v) => v['name'] == value);
    return ListTile(
      key: ValueKey('$lang:$value'),
      contentPadding: EdgeInsets.zero,
      title: Text(labels[lang]!),
      subtitle: Text(choices.isEmpty
          ? 'Install voice data below'
          : missing
              ? 'Voice removed. Choose another.'
              : value == 'recommended'
                  ? 'Jarvis choice · ${choices.length} options'
                  : value.isEmpty
                      ? 'Android default · ${choices.length} options'
                      : 'Voice ${(choices.indexWhere((v) => v["name"] == value) + 1).toString().padLeft(2, "0")} · ${choices.firstWhere((v) => v["name"] == value)["region"]}'),
      trailing: const Icon(Icons.chevron_right),
      enabled: choices.isNotEmpty,
      onTap: () => pick(lang),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    fishKey.dispose();
    key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.graphic_eq),
          title: const Text('Speech provider'),
          subtitle: Text(providers[provider]!),
          onExpansionChanged: (open) {
            expanded = open;
            if (open) refresh();
          },
          children: [
            DropdownButtonFormField<String>(
                key: ValueKey(provider),
                initialValue: provider,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'English replies'),
                items: [
                  for (final e in providers.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value))
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  await widget.settings.setSpeechProvider(v);
                  if (mounted) setState(() => provider = v);
                }),
            if (provider == 'eleven') ...[
              const Text(
                  'English replies go to ElevenLabs and use credits. If unavailable, Jarvis uses offline speech.'),
              TextField(
                  controller: key,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration:
                      const InputDecoration(labelText: 'ElevenLabs API key'),
                  onChanged: widget.settings.setElevenKey),
              TextButton(
                  onPressed: () => launchUrl(
                      Uri.parse('https://elevenlabs.io/app/settings/api-keys'),
                      mode: LaunchMode.externalApplication),
                  child: const Text('Get ElevenLabs key')),
            ],
            if (provider == 'fish') ...[
              const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                      'Jarvis uses your saved Fish voice. Change the voice or free and paid models in Advanced settings.')),
              TextField(
                  controller: fishKey,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration:
                      const InputDecoration(labelText: 'Fish Audio API key'),
                  onChanged: widget.settings.setFishApiKey),
              TextButton(
                  onPressed: () => launchUrl(
                      Uri.parse('https://fish.audio/app/developers/api-keys/'),
                      mode: LaunchMode.externalApplication),
                  child: const Text('Get Fish API key')),
            ],
            const SizedBox(height: 16),
            const Align(
                alignment: Alignment.centerLeft,
                child: Text('Speech Aloud',
                    style: TextStyle(fontWeight: FontWeight.bold))),
            Text(provider == 'offline'
                ? 'Tap a language to compare voices. Previews stay on this phone.'
                : 'Choosing a local English voice switches English replies to Speech Aloud. Previews do not switch providers.'),
            if (voices == null)
              const LinearProgressIndicator()
            else
              for (final lang in labels.keys) selector(lang),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.orange)),
            TextButton(
                onPressed: () async {
                  try {
                    await offlineChannel.invokeMethod<void>('voices');
                  } catch (_) {
                    if (mounted) {
                      setState(() => error =
                          'Open Android text-to-speech settings to install voice data.');
                    }
                  }
                },
                child: const Text('Install Android voice data')),
          ]);
}

class VoicePicker extends StatefulWidget {
  const VoicePicker(
      {super.key,
      required this.title,
      required this.lang,
      required this.choices,
      required this.current,
      required this.text,
      required this.preview,
      required this.speed});
  final String title, lang, current, text;
  final List<Map<String, String>> choices;
  final Future<void> Function(String, String, String)? preview;
  final Future<double> speed;
  @override
  State<VoicePicker> createState() => _VoicePickerState();
}

class _VoicePickerState extends State<VoicePicker> {
  String? playing, note;
  bool saving = false;
  Future<void> listen(String id) async {
    setState(() => playing = id);
    try {
      await widget.preview!(widget.lang, widget.text, id);
    } finally {
      if (mounted) setState(() => playing = null);
    }
  }

  Future<void> export() async {
    setState(() => saving = true);
    var count = 0;
    final speed = await widget.speed;
    for (final item in widget.choices) {
      if (!mounted || count == 10) break;
      final id = item['name']!;
      setState(() => note = 'Saving sample ${count + 1}…');
      try {
        final result = await offlineChannel
            .invokeMapMethod<String, dynamic>('synthesize', {
          'text': widget.text,
          'language': 'en',
          'voice': id,
          'speed': speed,
          'sampleNumber': count + 1,
        }).timeout(const Duration(seconds: 20));
        if (result?['saved'] == true) count++;
      } catch (_) {
        continue;
      }
    }
    if (mounted) {
      setState(() {
        saving = false;
        note = count == 0
            ? 'Could not save samples on this device.'
            : 'Saved $count in Downloads/Jarvis Voices';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = saving || playing != null;
    final count = widget.choices.length.clamp(0, 10);
    return SafeArea(
        child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .82,
            child: Column(children: [
              ListTile(
                  title: Text('${widget.title} voices',
                      style: Theme.of(context).textTheme.titleLarge),
                  subtitle: const Text(
                      'Play a sample, then tap a row to use that voice.'),
                  trailing: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context))),
              if (widget.lang == 'en')
                TextButton.icon(
                    onPressed: busy ? null : export,
                    icon: const Icon(Icons.download_outlined),
                    label: Text(saving
                        ? note ?? 'Saving…'
                        : 'Save $count English samples')),
              if (!saving && note != null) Text(note!),
              const Divider(height: 1),
              Expanded(
                  child: ListView.separated(
                      itemCount: widget.choices.length + 2,
                      separatorBuilder: (_, index) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final v = index < 2 ? null : widget.choices[index - 2];
                        final id =
                            index == 0 ? 'recommended' : v?['name'] ?? '';
                        final region = v?['region'] ?? '';
                        final title = index == 0
                            ? 'Jarvis choice'
                            : index == 1
                                ? 'Android default'
                                : '${(index - 1).toString().padLeft(2, "0")}  ${region.isEmpty ? widget.title : region}';
                        return ListTile(
                          leading: Icon(id == widget.current
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked),
                          title: Text(title),
                          subtitle: index == 0
                              ? const Text(
                                  'Uses a preferred voice when installed')
                              : id.isEmpty
                                  ? null
                                  : Text(id),
                          selected: id == widget.current,
                          onTap: busy ? null : () => Navigator.pop(context, id),
                          trailing: IconButton(
                              tooltip: 'Preview $title',
                              onPressed: busy || widget.preview == null
                                  ? null
                                  : () => listen(id),
                              icon: playing == id
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.play_circle_outline)),
                        );
                      })),
            ])));
  }
}

class AdvancedVoices extends StatefulWidget {
  const AdvancedVoices(this.settings, {super.key});
  final SettingsService settings;
  @override
  State<AdvancedVoices> createState() => _AdvancedVoicesState();
}

class _AdvancedVoicesState extends State<AdvancedVoices> {
  final fishVoice = TextEditingController(), voice = TextEditingController();
  String fishModel = kDefaultFishModel;
  bool ready = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final model = await widget.settings.getFishModel();
    final reference = await widget.settings.getFishVoiceId();
    final id = await widget.settings.elevenVoice();
    if (!mounted) return;
    setState(() {
      fishModel = model;
      fishVoice.text = reference == kDefaultFishVoiceId ? '' : reference;
      voice.text = id;
      ready = true;
    });
  }

  @override
  void dispose() {
    fishVoice.dispose();
    voice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const LinearProgressIndicator();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(
          initialValue: fishModel,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Fish model · English'),
          items: [
            const DropdownMenuItem(
                value: kDefaultFishModel, child: Text('Free · S3 Pro')),
            const DropdownMenuItem(
                value: fishAuto,
                child: Text('Auto · Use credit when available')),
            const DropdownMenuItem(
                value: 's2.1-pro-free', child: Text('S2.1 Pro Free · Legacy')),
            const DropdownMenuItem(
                value: 's3-pro', child: Text('Pro mode · S3 Pro (paid)')),
            if (!{fishAuto, kDefaultFishModel, 's3-pro', 's2.1-pro-free'}
                .contains(fishModel))
              DropdownMenuItem(value: fishModel, child: Text(fishModel)),
          ],
          onChanged: (v) async {
            if (v == null) return;
            await widget.settings.setFishModel(v);
            if (mounted) setState(() => fishModel = v);
          }),
      Text(fishModel.endsWith('-free')
          ? 'Free for testing within Fish limits. Speaking rate is applied on this phone. If unavailable, Jarvis uses local speech.'
          : fishModel == fishAuto
              ? 'Auto checks your Fish API credit and uses paid Pro when funds are available. Otherwise it uses Free.'
              : 'Pro uses paid Fish API credit. If access is denied, Jarvis tries Free.'),
      const SizedBox(height: 16),
      TextField(
          controller: fishVoice,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
              labelText: 'Fish voice ID (optional)',
              hintText: 'Jarvis',
              helperText: 'Clear to use the default voice'),
          onChanged: widget.settings.setFishVoiceId),
      TextButton(
          onPressed: () async {
            fishVoice.clear();
            await widget.settings.setFishVoiceId('');
          },
          child: const Text('Restore Jarvis voice')),
      TextField(
          controller: voice,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
              labelText: 'ElevenLabs voice ID (optional)',
              helperText: 'Blank uses Eldrin · British baritone'),
          onChanged: widget.settings.setElevenVoice),
    ]);
  }
}
