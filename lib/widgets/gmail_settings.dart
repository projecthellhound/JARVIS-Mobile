import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/gmail.dart';

class GmailSettings extends StatefulWidget {
  const GmailSettings({super.key});
  @override
  State<GmailSettings> createState() => _GmailSettingsState();
}

class _GmailSettingsState extends State<GmailSettings> {
  bool busy = false;
  String? status;
  Future<void> link() async {
    setState(() => busy = true);
    try {
      await Gmail.authorize();
      status = 'Gmail authorized. Ask Jarvis to summarize your unread email.';
    } on PlatformException catch (e) {
      status = e.code == 'cancelled'
          ? 'Link cancelled.'
          : 'Google could not authorize Jarvis. Check the Android OAuth registration and test account.';
    } catch (_) {
      status = 'Could not connect to Google.';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.mail_outline),
          title: const Text('Gmail'),
          subtitle: Text(status ?? 'Read-only inbox summaries on request'),
          children: [
            const Text(
                'Google grants read-only access. Jarvis asks before sending up to five inbox previews to your model and the spoken summary to your speech provider. Background job alerts require separate approval under Reminders.'),
            TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Gmail setup guide'),
                onPressed: () => launchUrl(
                    Uri.parse(
                        'https://github.com/projecthellhound/JARVIS-Mobile/blob/main/GMAIL.md'),
                    mode: LaunchMode.externalApplication)),
            Wrap(children: [
              TextButton(
                  onPressed: busy ? null : link,
                  child: Text(busy ? 'Connecting…' : 'Link Gmail')),
              TextButton(
                  onPressed: () async {
                    await launchUrl(
                        Uri.parse('https://myaccount.google.com/connections'),
                        mode: LaunchMode.externalApplication);
                    if (mounted) setState(() => status = null);
                  },
                  child: const Text('Manage Google access')),
            ])
          ]);
}
