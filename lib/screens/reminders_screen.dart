import '../widgets/quiet_hours.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../services/clock_format.dart';
import '../services/settings_service.dart';
import '../services/gmail.dart';
import '../services/reminders.dart';

String dueLabel(DateTime time) =>
    '${time.day}/${time.month}/${time.year} · ${clock12(time)}';

class RemindersScreen extends StatefulWidget {
  final SettingsService settings;
  const RemindersScreen(this.settings, {super.key});
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen>
    with WidgetsBindingObserver {
  List<Map> items = [];
  QuietHours quiet = const QuietHours();
  String? notice;
  Timer? _refreshDue;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    _refreshDue?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh() async {
    final rows =
        await Reminders.channel.invokeListMethod<dynamic>('listAlerts');
    QuietHours status = quiet;
    try {
      status = await QuietHours.read(details: true);
    } catch (_) {}
    if (!mounted) return;
    quiet = status;
    _refreshDue?.cancel();
    setState(() {
      final next = rows?.cast<Map>() ?? [];
      if (notice != null && items.length > next.length && next.isEmpty) {
        notice = null;
      }
      items = next;
    });
    for (final row in items) {
      if (row['watch'] == true) continue;
      final left = (row['at'] as int) - DateTime.now().millisecondsSinceEpoch;
      _refreshDue =
          Timer(Duration(milliseconds: left < 0 ? 5000 : left + 500), refresh);
      break;
    }
  }

  Future<void> create({bool watch = false, bool test = false}) async {
    final msg = await reviewReminder(context, widget.settings,
        watch: watch,
        text: test ? 'This is a test from Jarvis.' : '',
        test: test);
    if (mounted && msg != null) setState(() => notice = msg);
    await refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
        if (quiet.items.isNotEmpty) ...[
          Text(quiet.summary, style: Theme.of(context).textTheme.titleMedium),
          for (final item in quiet.items)
            ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item['text']),
                subtitle: Text(
                    dueLabel(DateTime.fromMillisecondsSinceEpoch(item['at'])))),
          TextButton(
              onPressed: () async {
                await Reminders.channel.invokeMethod<void>('dismissHeld', {
                  'ids': [for (final i in quiet.items) i['id']]
                });
                if (mounted) await refresh();
              },
              child: const Text('Dismiss summary')),
          const Divider(),
        ],
        FilledButton.icon(
            onPressed: () => create(),
            icon: const Icon(Icons.add),
            label: const Text('New reminder')),
        OutlinedButton.icon(
            onPressed: () => create(test: true),
            icon: const Icon(Icons.volume_up_outlined),
            label: const Text('Test spoken notification')),
        const SizedBox(height: 10),
        const Text(
            'Alerts use notification volume and respect silent mode and Do Not Disturb. Speech is prepared when you save.'),
        if (notice != null)
          Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(notice!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.primary))),
        const Divider(height: 30),
        QuietHoursPanel(changed: refresh),
        const SizedBox(height: 16),
        for (final item in items)
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item['watch'] == true
                  ? 'Job application updates'
                  : item['text']),
              subtitle: Text(item['watch'] == true
                  ? 'Every 4 hours · ${item['last']}'
                  : '${dueLabel(DateTime.fromMillisecondsSinceEpoch(item['at']))} · ${item['voice'] == true ? "Spoken" : "Silent"}${item['allowDuringQuiet'] == true ? " · Even in quiet hours" : ""}'),
              trailing: IconButton(
                  tooltip: 'Cancel reminder',
                  icon: const Icon(Icons.close),
                  onPressed: () async {
                    await Reminders.channel
                        .invokeMethod<void>('cancelAlert', {'id': item['id']});
                    await refresh();
                    if (mounted) setState(() => notice = 'Cancelled.');
                  })),
        const Divider(),
        if (!items.any((i) => i['watch'] == true))
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Job application updates'),
              subtitle: const Text('Check linked Gmail about every four hours'),
              leading: const Icon(Icons.mark_email_unread_outlined),
              onTap: () => create(watch: true)),
        ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Precise timing'),
            subtitle: const Text(
                'Allow Alarms & reminders in Android for on-time delivery. Otherwise Android can delay alerts.'),
            onTap: () async {
              try {
                await Reminders.channel.invokeMethod<void>('exactSettings');
              } catch (_) {
                if (mounted) {
                  setState(() =>
                      notice = 'Check Alarms & reminders in Android settings.');
                }
              }
            }),
      ])));
}

Future<String?> reviewReminder(BuildContext context, SettingsService settings,
        {String text = '',
        bool watch = false,
        bool test = false,
        DateTime? when}) =>
    showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _Review(settings, text, watch, test, when));

class _Review extends StatefulWidget {
  const _Review(this.settings, this.text, this.watch, this.test, this.when);
  final SettingsService settings;
  final String text;
  final bool watch, test;
  final DateTime? when;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  late final input = TextEditingController(text: widget.text);
  late DateTime when =
      widget.when ?? DateTime.now().add(const Duration(minutes: 10));
  bool busy = false, voice = true, allowDuringQuiet = false, loaded = false;
  QuietHours quiet = const QuietHours();
  @override
  void initState() {
    super.initState();
    QuietHours.read().then((v) {
      if (mounted) {
        setState(() {
          quiet = v;
          loaded = true;
          // A requested specific time is confirmed explicitly on this screen.
          allowDuringQuiet = inQuiet && !widget.test && widget.when != null;
        });
      }
    }).catchError((_) {
      if (mounted) {
        setState(() => error = 'Could not read quiet hours. Close and retry.');
      }
    });
  }

  bool get held => inQuiet && !allowDuringQuiet;
  bool get inQuiet =>
      !widget.watch &&
      quiet.covers(
          widget.test ? DateTime.now().add(const Duration(seconds: 15)) : when);
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> selectTime() async {
    final now = DateTime.now();
    final day = await showDatePicker(
        context: context,
        firstDate: DateUtils.dateOnly(now),
        lastDate: DateTime(now.year + 6),
        initialDate: when);
    if (day == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(when));
    if (time != null && mounted) {
      setState(() {
        when = DateTime(day.year, day.month, day.day, time.hour, time.minute);
        allowDuringQuiet = inQuiet;
      });
    }
  }

  Future<void> save() async {
    if (busy) return;
    final text = widget.watch ? Reminders.mailText : input.text.trim();
    setState(() {
      busy = true;
      error = null;
    });
    String fail =
        'Enable notifications for Jarvis in Android settings, then try again.';
    try {
      if (text.isEmpty) {
        fail = 'Enter the reminder first.';
        throw const FormatException();
      }
      if (await Reminders.channel
              .invokeMethod<bool>('notificationPermission') !=
          true) {
        throw const FormatException();
      }
      if (widget.watch) {
        fail = 'Link Gmail and grant read-only access first.';
        await Gmail.authorize();
      }
      fail = 'Speech unavailable. Check the voice or turn off spoken delivery.';
      final audio = voice && !held
          ? await Reminders.render(widget.settings,
              await Reminders.announcement(widget.settings, text, widget.watch))
          : null;
      if (!mounted) return;
      if (widget.test) when = DateTime.now().add(const Duration(seconds: 15));
      if (!widget.watch && !when.isAfter(DateTime.now())) {
        fail = 'Choose a future time.';
        throw const FormatException();
      }
      fail = 'I couldn’t schedule that alert. Please try again.';
      final exact = await Reminders.channel.invokeMethod<bool>('saveAlert', {
        'text': text,
        'at': when.millisecondsSinceEpoch,
        'watch': widget.watch,
        'allowDuringQuiet': inQuiet && allowDuringQuiet,
        'audio': audio?.audio,
        'rate': audio?.rate ?? 1.0
      });
      if (!mounted) return;
      Navigator.pop(
          context,
          widget.watch
              ? 'I’ll check Gmail for possible job updates about every four hours.'
              : held
                  ? 'That falls within quiet hours. Look in Reminders after waking.'
                  : widget.test
                      ? 'Test scheduled in 15 seconds.${exact == true ? "" : " Android may delay it without precise timing."}'
                      : 'Reminder saved for ${dueLabel(when)}${inQuiet && allowDuringQuiet ? ', even during quiet hours' : ''}.${exact == true ? "" : " Android may delay it without precise timing."}');
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = fail;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: AlertDialog(
          scrollable: true,
          title: Text(widget.watch
              ? 'Monitor Gmail?'
              : widget.test
                  ? 'Test notification'
                  : 'Review reminder'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.watch)
                  const Text(
                      'Check for new messages with job-related English subject lines about every 4 hours in the background. Jarvis receives matching IDs only. It can miss updates and cannot confirm an outcome. Stop anytime in Reminders.')
                else if (widget.test)
                  const Text(
                      'A test reminder will be scheduled 15 seconds after the voice is ready.')
                else ...[
                  TextField(
                      controller: input,
                      enabled: !busy,
                      maxLength: 220,
                      maxLines: 3,
                      decoration:
                          const InputDecoration(labelText: 'Remind me to')),
                  TextButton(
                      onPressed: busy ? null : selectTime,
                      child: Text(dueLabel(when)))
                ],
                if (inQuiet)
                  SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Alert during quiet hours'),
                      subtitle: Text(
                          'Only this reminder. Quiet hours are ${quiet.range}.'),
                      value: allowDuringQuiet,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => allowDuringQuiet = v)),
                if (held)
                  Text(
                      'Quiet hours · ${quiet.range}. This reminder will wait silently in your summary.',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.primary))
                else
                  SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Speak aloud'),
                      value: voice,
                      onChanged:
                          busy ? null : (v) => setState(() => voice = v)),
                if (voice && !held)
                  Text(
                      'Can be heard while locked. Your selected voice service receives ${widget.watch ? "a generic alert" : "the spoken text"} at setup. If unavailable, Jarvis tries offline speech.'),
                if (error != null)
                  Text(error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                if (busy) const LinearProgressIndicator()
              ]),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: busy || !loaded ? null : save,
                child: Text(widget.watch
                    ? 'Enable checks'
                    : inQuiet && allowDuringQuiet
                        ? 'Alert anyway'
                        : 'Schedule'))
          ]));
}
