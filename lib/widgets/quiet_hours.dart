import 'package:flutter/material.dart';
import '../services/clock_format.dart';
import '../services/reminders.dart';

class QuietHours {
  final bool enabled, active;
  final int start, end, count;
  final List<Map> items;
  const QuietHours(
      {this.enabled = false,
      this.active = false,
      this.start = 0,
      this.end = 540,
      this.count = 0,
      this.items = const []});
  static Future<QuietHours> read({bool details = false}) async {
    final v = await Reminders.channel
        .invokeMapMethod<String, dynamic>('quietHours', {'details': details});
    return QuietHours(
        enabled: v?['enabled'] == true,
        active: v?['active'] == true,
        start: v?['start'] ?? 0,
        end: v?['end'] ?? 540,
        count: v?['count'] ?? 0,
        items: (v?['items'] as List?)?.cast<Map>() ?? []);
  }

  bool covers(DateTime time) {
    final t = time.hour * 60 + time.minute;
    return enabled &&
        (start < end ? t >= start && t < end : t >= start || t < end);
  }

  static String label(int m) => clock12(DateTime(2000, 1, 1, m ~/ 60, m % 60));
  String get range => '${label(start)} – ${label(end)}';
  String get summary => count == 1
      ? 'One update from quiet hours'
      : '$count updates from quiet hours';
}

class QuietHoursPanel extends StatefulWidget {
  final VoidCallback? changed;
  const QuietHoursPanel({super.key, this.changed});
  @override
  State<QuietHoursPanel> createState() => _QuietHoursPanelState();
}

class _QuietHoursPanelState extends State<QuietHoursPanel> {
  QuietHours? hours;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await QuietHours.read();
      if (mounted) setState(() => hours = value);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Quiet hours are unavailable on this device.');
      }
    }
  }

  Future<void> save(bool on, int start, int end) async {
    if (busy) return;
    if (start == end) {
      setState(() => error = 'Choose different sleep and wake times.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await Reminders.channel.invokeMethod<void>(
          'setQuietHours', {'enabled': on, 'start': start, 'end': end});
      await load();
      if (mounted) widget.changed?.call();
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Couldn’t save quiet hours. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick(bool bed) async {
    final h = hours!, value = bed ? h.start : h.end;
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: value ~/ 60, minute: value % 60),
        helpText: bed ? 'SLEEP TIME' : 'WAKE TIME',
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
            child: child!));
    if (!mounted || t == null) return;
    final m = t.hour * 60 + t.minute;
    await save(h.enabled, bed ? m : h.start, bed ? h.end : m);
  }

  @override
  Widget build(BuildContext context) {
    final h = hours;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (h != null) ...[
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Quiet hours'),
            subtitle: Text(h.active
                ? 'Holding alerts now'
                : 'Use this phone’s local time'),
            value: h.enabled,
            onChanged: busy ? null : (v) => save(v, h.start, h.end)),
        Wrap(spacing: 10, runSpacing: 6, children: [
          for (final bed in [true, false])
            OutlinedButton.icon(
                icon: Icon(
                    bed ? Icons.bedtime_outlined : Icons.wb_sunny_outlined,
                    size: 18),
                onPressed: busy ? null : () => pick(bed),
                label: Text(
                    '${bed ? "Sleep" : "Wake"}  ${QuietHours.label(bed ? h.start : h.end)}'))
        ]),
        const SizedBox(height: 8),
        const Text(
            'Routine reminders and Gmail alerts wait here until you return. Choose Alert anyway when scheduling a specific reminder to hear it during quiet hours. Clock alarms still work.',
            style: TextStyle(fontSize: 13, color: Colors.white70))
      ],
      if (error != null)
        Text(error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error))
    ]);
  }
}
