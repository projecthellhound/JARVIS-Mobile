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
  bool active = false;
  String? error;
  @override
  void initState() {
    super.initState();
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
    token.clear();
    setState(() {
      active = enabled;
      error = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(active
            ? 'VoiceStudio selected. Use Preview to check playback.'
            : 'Fish Audio Pro (paid) selected.')));
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.graphic_eq),
          title: const Text('Speech provider'),
          subtitle: Text(
              active ? 'VoiceStudio · This phone' : 'Fish Audio Pro (paid)'),
          children: [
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
                    child: const Text('Use Fish Audio Pro (paid)'))
            ])
          ]);
}
