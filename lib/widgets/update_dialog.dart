import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/update_service.dart';
import '../theme/hud_theme.dart';

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.update});
  final AvailableUpdate update;
  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  static const channel = MethodChannel('jarvis/updates');
  bool busy = false, ready = false, permission = false;
  int bytes = 0;
  String? error;

  @override
  void initState() {
    super.initState();
    channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'progress') {
        setState(() => bytes = call.arguments as int);
      }
    });
  }

  @override
  void dispose() {
    channel.setMethodCallHandler(null);
    if (busy) channel.invokeMethod<void>('cancel');
    super.dispose();
  }

  Future<void> act() async {
    final update = widget.update;
    setState(() {
      busy = true;
      error = null;
      bytes = 0;
    });
    try {
      final result = await channel.invokeMethod<String>(
          permission
              ? 'settings'
              : ready
                  ? 'install'
                  : 'download',
          {
            'tag': update.version,
            'digest': update.digest,
            'size': update.sizeBytes
          });
      if (!mounted) return;
      if (result == 'opened') {
        Navigator.pop(context);
      } else {
        ready = true;
        permission = result == 'permission';
      }
    } on PlatformException catch (e) {
      error = e.message ?? 'Update interrupted. Please try again.';
      ready = permission = false;
    } on MissingPluginException {
      error = 'In-app installation requires Android.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    final size = update.sizeBytes ?? 0;
    final progress = size > 0 ? bytes / size : 0.0;
    final mb = (size / 1048576).toStringAsFixed(1);
    return AlertDialog(
      backgroundColor: HudTheme.bgRaised,
      title: Text('Jarvis ${update.version}',
          style: const TextStyle(color: HudTheme.textPrimary)),
      scrollable: true,
      content: DefaultTextStyle(
        style: const TextStyle(color: HudTheme.textSecondary, height: 1.5),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy) ...[
                LinearProgressIndicator(
                    backgroundColor: HudTheme.cyanDim,
                    value: ready || progress >= 1 ? null : progress,
                    color: HudTheme.cyan),
                const SizedBox(height: 12),
                Text(ready || progress >= 1
                    ? 'Checking update…'
                    : '${(progress * 100).floor()}%   ${(bytes / 1048576).toStringAsFixed(1)} of $mb MB'),
              ] else if (error != null)
                Text(error!)
              else if (permission)
                const Text(
                    'Android needs your permission to install apps from Jarvis. Allow it in Settings, then return here and tap Install again.')
              else if (ready)
                const Text(
                    'Download verified. Install this update now? Android will ask you to confirm.')
              else
                Text(
                    'You have v${update.currentVersion}. Download the update here and keep your keys and chat history.'),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(busy ? 'Cancel' : 'Later')),
        if (!busy)
          TextButton(
              onPressed: act,
              child: Text(permission
                  ? 'Open settings'
                  : ready
                      ? 'Install'
                      : error != null
                          ? 'Retry'
                          : 'Download ($mb MB)')),
      ],
    );
  }
}
