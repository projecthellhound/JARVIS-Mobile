import '../services/english_speech.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/settings_service.dart';

class StudioSettings extends StatefulWidget {
  final SettingsService settings;
  const StudioSettings(this.settings, {super.key});
  @override
  State<StudioSettings> createState() => _StudioSettingsState();
}

class _StudioSettingsState extends State<StudioSettings> {
  final port = TextEditingController(), token = TextEditingController();
  bool active = false, installed = false, downloading = false;
  String provider = 'offline';
  final key = TextEditingController(), voice = TextEditingController();

  Future<void> load() async {
    final selection = await widget.settings.speechProvider();
    final stored = await widget.settings.elevenKey();
    final id = await widget.settings.elevenVoice();
    if (!mounted) return;
    setState(() {
      provider = selection;
      key.text = stored;
      voice.text = id;
    });
    try {
      final hasVoice = await offlineChannel.invokeMethod<bool>('installed');
      if (mounted) setState(() => installed = hasVoice == true);
    } catch (_) {}
  }

  Future<void> choose(String value) async {
    setState(() {
      provider = value;
      error = null;
    });
    await widget.settings.setSpeechProvider(value);
  }

  Future<void> download() async {
    setState(() {
      downloading = true;
      error = null;
    });
    var ok = false;
    try {
      ok = await offlineChannel.invokeMethod<bool>('download') == true;
    } catch (_) {}
    if (mounted) {
      setState(() {
        installed = ok;
        downloading = false;
        if (!ok) {
          error = 'Download failed. Check your connection and try again.';
        }
      });
    }
  }

  String? error;
  @override
  void initState() {
    super.initState();
    load();
    widget.settings.studioPort().then((value) {
      if (!mounted) return;
      if (value != null) {
        port.text = '$value';
        setState(() => active = true);
      }
    });
  }

  @override
  void dispose() {
    key.dispose();
    voice.dispose();
    port.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> save(bool enabled) async {
    final number = int.tryParse(port.text.trim()) ?? 0;
    if (enabled &&
        (number < 1 || number > 65535 || token.text.trim().isEmpty)) {
      setState(() =>
          error = 'Enter the port and current token shown by VoiceStudio.');
      return;
    }
    await widget.settings.setStudio(enabled ? number : null, token.text.trim());
    if (!mounted) return;
    await choose(enabled ? 'studio' : 'offline');
    if (!mounted) return;
    token.clear();
    setState(() {
      active = enabled;
      error = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(active
            ? 'VoiceStudio selected. Use Preview to check playback.'
            : 'Offline speech selected.')));
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.graphic_eq),
          title: const Text('Speech provider'),
          subtitle: Text(const {
                'offline': 'Offline · Free',
                'eleven': 'ElevenLabs',
                'fish': 'Fish Audio Pro · Paid',
                'studio': 'VoiceStudio'
              }[provider] ??
              'Offline'),
          children: [
            DropdownButtonFormField<String>(
                key: ValueKey(provider),
                initialValue: provider,
                decoration: const InputDecoration(labelText: 'English voice'),
                items: const [
                  DropdownMenuItem(
                      value: 'offline', child: Text('Offline · Free')),
                  DropdownMenuItem(
                      value: 'eleven', child: Text('ElevenLabs · Cloud')),
                  DropdownMenuItem(
                      value: 'fish', child: Text('Fish Audio Pro · Paid')),
                  DropdownMenuItem(
                      value: 'studio', child: Text('VoiceStudio · Advanced')),
                ],
                onChanged: (v) {
                  if (v != null) choose(v);
                }),
            const SizedBox(height: 12),
            const Text(
                'Tamil and Malayalam use downloaded Android voices. For English, install Alan or use a voice already on this phone.'),
            TextButton.icon(
                icon: const Icon(Icons.download_outlined),
                onPressed: installed || downloading ? null : download,
                label: Text(installed
                    ? 'Alan · British English installed'
                    : downloading
                        ? 'Installing Alan…'
                        : 'Download Alan · 21 MB')),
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
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.orange)),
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
              TextField(
                  controller: voice,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                      labelText: 'Voice ID (optional)',
                      helperText: 'Blank uses Eldrin · British baritone'),
                  onChanged: widget.settings.setElevenVoice),
              TextButton(
                  onPressed: () => launchUrl(
                      Uri.parse('https://elevenlabs.io/app/settings/api-keys'),
                      mode: LaunchMode.externalApplication),
                  child: const Text('Get ElevenLabs key')),
            ],
            if (provider == 'fish')
              const Text(
                  'Use only with paid Fish API access. Enter your key below.'),
            if (provider == 'studio') ...[
              const Text(
                  'In VoiceStudio, start Phone speech API with a saved voice. Keep it running. Paste the new token each time you restart the server. Jarvis connects only to this phone.'),
              TextButton(
                  onPressed: () => launchUrl(
                      Uri.parse(
                          'https://github.com/debpalash/VoiceStudio/blob/main/docs/mobile.md'),
                      mode: LaunchMode.externalApplication),
                  child: const Text('VoiceStudio setup')),
              TextField(
                  controller: port,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Local port')),
              TextField(
                  controller: token,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                      labelText: 'VoiceStudio bearer token', errorText: error)),
              Wrap(children: [
                TextButton(
                    onPressed: () => save(true),
                    child: const Text('Use VoiceStudio')),
                if (active)
                  TextButton(
                      onPressed: () => save(false),
                      child: const Text('Return to offline'))
              ])
            ]
          ]);
}
