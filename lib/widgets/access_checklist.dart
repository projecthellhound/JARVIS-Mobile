import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Always read permission state from Android, including after a one-time grant
/// expires or the user comes back from system settings.
class AccessChecklist extends StatefulWidget {
  const AccessChecklist({super.key});

  @override
  State<AccessChecklist> createState() => _AccessChecklistState();
}

class _AccessChecklistState extends State<AccessChecklist>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('jarvis/launch');
  static const entries = {
    'microphone': ('Microphone', 'Listen while you hold the mic.'),
    'calendar': ('Calendar', 'Read your agenda for today or tomorrow.'),
    'location': (
      'Approximate location',
      'Find nearby weather or your position on a map.'
    ),
  };
  Map<String, bool>? grants;
  bool busy = false;
  String? message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh() async {
    try {
      final current = await channel.invokeMapMethod<String, bool>('access');
      if (mounted) setState(() => grants = current);
    } on PlatformException {
      if (mounted) {
        setState(() => message = 'Could not read Android permissions.');
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() => message = 'Permission checks require Android.');
      }
    }
  }

  Future<void> request(String? key) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (key == null) {
        if (await channel.invokeMethod<bool>('appSettings') != true) {
          throw PlatformException(code: 'unavailable');
        }
      } else {
        await channel.invokeMethod<bool>('requestAccess', {'key': key});
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => message = e.code == 'denied'
            ? 'Access is off. You can change it in Android settings.'
            : 'Unable to open the Android permission screen.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
      if (mounted) await refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final e in entries.entries)
        ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
                grants?[e.key] == true
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                color: grants?[e.key] == true
                    ? const Color(0xff52d8c0)
                    : Colors.white54),
            title: Text(e.value.$1),
            subtitle: Text(e.value.$2),
            trailing: grants?[e.key] == true
                ? const Text('Allowed')
                : TextButton(
                    onPressed:
                        busy || grants == null ? null : () => request(e.key),
                    child: const Text('Allow'))),
      if (message != null) Text(message!),
      TextButton.icon(
          onPressed: busy ? null : () => request(null),
          icon: const Icon(Icons.open_in_new, size: 16),
          label: const Text('Manage in Android settings')),
    ]);
  }
}
