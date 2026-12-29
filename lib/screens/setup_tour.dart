import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import '../services/settings_service.dart';
import '../services/voice_service.dart';
import '../theme/hud_theme.dart';
import '../nvidia_defaults.dart';
import '../widgets/quiet_hours.dart';
import '../widgets/access_checklist.dart';
import '../widgets/speech_settings.dart';
import '../widgets/briefing_display.dart';

class SetupTour extends StatefulWidget {
  final SettingsService settings;
  final Future<void> Function()? finish;
  final VoiceService? voice;
  final bool muted;
  const SetupTour(
      {super.key,
      required this.settings,
      this.finish,
      this.voice,
      this.muted = false});
  @override
  State<SetupTour> createState() => _SetupTourState();
}

class _SetupTourState extends State<SetupTour> with WidgetsBindingObserver {
  static const pages = [
    (
      'Meet Jarvis',
      'I’m Jarvis. Choose an AI provider and tap the link for a key. Paste it here to chat, or explore the controls first.',
      'AI connection'
    ),
    (
      'Find your voice',
      'Open Speech provider to hear samples. You can use a downloaded voice for free. A cloud voice sends the words I speak to that service.',
      'Tap to choose a voice'
    ),
    (
      'Choose my access',
      'Allow the microphone to talk. Calendar and location are optional. You can change any of these later in Settings.',
      'Only allow what you need'
    ),
    (
      'Protect your sleep',
      'Set your sleep and wake times, then turn on quiet hours. I’ll save routine alerts for your return. Your alarms still work.',
      'Your daily schedule'
    ),
    (
      'Stay in control',
      'Your provider receives your questions and recent context. Keep your keys private. Check important information against the source, and review actions before confirming.',
      'What stays available'
    ),
    (
      'Ready when you are',
      'Hold the microphone and release to send. Drag the orb down for chat and up to return. Tap the grid for quick actions. You can replay this guide in Settings.',
      'Try a gesture below'
    )
  ];
  final key = TextEditingController();
  final scroll = ScrollController();
  int page = 0, revision = 0;
  bool busy = false, connected = false, muted = true, typing = false;
  String? error;
  String provider = 'nvidia';
  VoiceService? voice;
  bool get fresh => widget.finish != null;
  String get narration => page == 0 && (!fresh || connected)
      ? 'I’m Jarvis. In Settings, open AI connection to choose your provider and paste a key. Let me show you how to use your voice and manage access.'
      : pages[page].$2;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    voice = widget.voice;
    if (voice == null && Platform.isAndroid) {
      voice = VoiceService(settingsService: widget.settings)..prepareSpeech();
    }
    load();
  }

  Future<void> load() async {
    final id = await widget.settings.getProvider();
    bool quiet = false;
    try {
      quiet = (await QuietHours.read()).active;
    } catch (_) {}
    final speak = !widget.muted &&
        !quiet &&
        await widget.settings.getSpeakReplies() &&
        await widget.settings.getVolume() > 0;
    if (!mounted || revision != 0) return;
    setState(() {
      provider = id;
      muted = !speak;
    });
    if (speak) unawaited(narrate());
  }

  Future<void> narrate() async {
    final ticket = ++revision;
    await voice?.stopPlayback();
    if (!mounted || ticket != revision || muted) return;
    try {
      await voice?.speakText(narration, overrideSpeakReplies: true);
    } catch (_) {
      if (mounted && ticket == revision) setState(() => muted = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      revision++;
      unawaited(voice?.stopPlayback());
    }
  }

  @override
  void dispose() {
    revision++;
    WidgetsBinding.instance.removeObserver(this);
    key.dispose();
    scroll.dispose();
    if (widget.voice == null) {
      voice?.dispose();
    } else {
      unawaited(voice?.stopPlayback());
    }
    super.dispose();
  }

  Future<void> finish() async {
    revision++;
    await voice?.stopPlayback();
    if (!mounted) return;
    if (fresh) {
      await widget.finish!();
    } else {
      Navigator.pop(context);
    }
  }

  void go(int index) {
    FocusScope.of(context).unfocus();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      page = index;
      error = null;
    });
    unawaited(narrate());
  }

  Future<void> connect({bool quick = false}) async {
    if (busy || key.text.trim().isEmpty) return;
    final secret = key.text.trim();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final settings = widget.settings;
      await settings.setProvider(provider);
      await settings.setApiKey(secret);
      if (await settings.getApiKey() != secret) {
        throw StateError('Key unavailable');
      }
      if (!mounted) return;
      key.clear();
      setState(() {
        busy = false;
        connected = true;
      });
      if (quick) {
        await finish();
      } else {
        go(1);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Couldn’t save your key. Try again or continue to Settings.';
        });
      }
    }
  }

  List<Widget> controls() {
    switch (page) {
      case 0:
        if (connected || !fresh) {
          return [
            ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.key),
                title: Text(providerById(provider).label),
                subtitle: Text(connected
                    ? 'Key saved on this phone.'
                    : 'Return to Settings → AI connection to change your provider or key.'))
          ];
        }
        return [
          DropdownButtonFormField<String>(
              initialValue: provider,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'AI provider'),
              items: [
                for (final p in kChatProviders)
                  if (!p.isCustom || p.id == provider)
                    DropdownMenuItem(value: p.id, child: Text(p.label))
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null && v != provider) {
                        setState(() {
                          provider = v;
                          key.clear();
                        });
                      }
                    }),
          const SizedBox(height: 18),
          TextField(
              controller: key,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              enabled: !busy,
              decoration: const InputDecoration(labelText: 'AI provider key'),
              onChanged: (_) => setState(() {})),
          if (providerById(provider).keyUrl.isNotEmpty)
            TextButton.icon(
                onPressed: () => launchUrl(
                    Uri.parse(providerById(provider).keyUrl),
                    mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(
                    'Get a key from ${providerById(provider).label.split(" (").first}')),
          if (error != null)
            Text(error!, style: const TextStyle(color: HudTheme.danger)),
          const SizedBox(height: 12),
          TextButton(
              onPressed: busy || key.text.trim().isEmpty
                  ? null
                  : () => connect(quick: true),
              child: const Text('Start chatting')),
        ];
      case 1:
        return [
          SpeechSettings(widget.settings,
              preview: (language, sample, id) async {
            revision++;
            await voice?.previewReadVoice(language, sample, id);
          })
        ];
      case 2:
        return [
          const AccessChecklist(),
          const Text(
              'Gmail checks require a separate approval. A spoken reminder may be heard by anyone nearby, even while the phone is locked.')
        ];
      case 3:
        return [const QuietHoursPanel()];
      case 4:
        return [
          for (final item in const [
            (
              Icons.lock_outline,
              'Privacy',
              'Keys use secure storage on this device. Chat history stays on your phone and recent messages go to your AI provider when you ask.'
            ),
            (
              Icons.fact_check_outlined,
              'Accuracy',
              'Check sources and review reminder details. A job email alert only indicates a possible match.'
            ),
            (
              Icons.wifi_off,
              'Offline use',
              'The clock, phone status and saved reminders work offline. Chat, Gmail and live searches need a connection. Android can delay background work.'
            )
          ])
            ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(item.$1, color: HudTheme.orange),
                title: Text(item.$2),
                subtitle: Text(item.$3))
        ];
      default:
        return [
          Semantics(
              label: 'Practice dragging the orb',
              child: GestureDetector(
                  onVerticalDragUpdate: (d) {
                    if (d.delta.dy.abs() > 1) {
                      setState(() => typing = d.delta.dy > 0);
                    }
                  },
                  onTap: () => setState(() => typing = !typing),
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                      height: 170,
                      child: Stack(alignment: Alignment.center, children: [
                        AnimatedAlign(
                            alignment: typing
                                ? Alignment.bottomCenter
                                : Alignment.topCenter,
                            duration: const Duration(milliseconds: 420),
                            curve: Curves.easeOutCubic,
                            child: Container(
                                height: 76,
                                width: 76,
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: HudTheme.orange),
                                    gradient: const RadialGradient(colors: [
                                      HudTheme.orangeGlow,
                                      Colors.black
                                    ]),
                                    boxShadow: const [
                                      BoxShadow(
                                          color: HudTheme.orangeDim,
                                          blurRadius: 16)
                                    ]),
                                child: Icon(
                                    typing
                                        ? Icons.keyboard_arrow_up
                                        : Icons.keyboard_arrow_down,
                                    size: 36,
                                    color: HudTheme.orange))),
                        Align(
                            alignment: typing
                                ? Alignment.topCenter
                                : Alignment.bottomCenter,
                            child: Text(typing
                                ? 'Chat · drag up for voice'
                                : 'Voice · drag down for chat'))
                      ])))),
          const SizedBox(height: 12),
          const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.mic),
              title: Text('Hold to talk'),
              subtitle: Text('Try “Check your system.”')),
          const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.grid_view_rounded),
              title: Text('Quick actions'),
              subtitle: Text('Find Reminders, the clock and more.'))
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = pages[page];
    final last = page == pages.length - 1;
    final add = page == 0 && fresh && key.text.trim().isNotEmpty;
    return Scaffold(
        appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: IconButton(
                tooltip: muted ? 'Enable narration' : 'Mute narration',
                icon: Icon(muted
                    ? Icons.volume_off_outlined
                    : Icons.volume_up_outlined),
                onPressed: () {
                  setState(() => muted = !muted);
                  unawaited(narrate());
                }),
            title: const SizedBox(
                width: 92,
                height: 24,
                child: CustomPaint(painter: Nameplate())),
            actions: [
              TextButton(
                  onPressed: busy ? null : finish,
                  child: Text(fresh ? 'Skip' : 'Close'))
            ]),
        body: SafeArea(
            child: Column(children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
              child: Row(children: [
                for (int i = 0; i < pages.length; i++)
                  Expanded(
                      child: AnimatedContainer(
                          duration: const Duration(milliseconds: 330),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          height: 3,
                          color: i <= page ? HudTheme.orange : Colors.white12))
              ])),
          Expanded(
              child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
                  children: [
                TweenAnimationBuilder<double>(
                    key: ValueKey(page),
                    duration: const Duration(milliseconds: 410),
                    curve: Curves.easeOutCubic,
                    tween: Tween(begin: 0, end: 1),
                    builder: (_, v, child) => Opacity(
                        opacity: v,
                        child: Transform.translate(
                            offset: Offset(28 * (1 - v), 0), child: child)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Expanded(
                                child: Text('SETUP   0${page + 1} / 06',
                                    style: const TextStyle(
                                        color: HudTheme.orange,
                                        letterSpacing: 2,
                                        fontSize: 12))),
                            IconButton(
                                tooltip: 'Replay this step',
                                icon: const Icon(Icons.replay),
                                onPressed: () {
                                  setState(() => muted = false);
                                  unawaited(narrate());
                                })
                          ]),
                          Text(current.$1,
                              style:
                                  Theme.of(context).textTheme.headlineMedium),
                          const SizedBox(height: 12),
                          Text(narration,
                              style: const TextStyle(
                                  height: 1.5,
                                  fontSize: 16,
                                  color: Colors.white)),
                          const SizedBox(height: 20),
                          Row(children: [
                            TweenAnimationBuilder<double>(
                                duration: const Duration(milliseconds: 1150),
                                tween: Tween(begin: 0, end: 1),
                                builder: (_, v, child) => Transform.translate(
                                    offset: Offset(0, -10 * (1 - v)),
                                    child: child),
                                curve: Curves.elasticOut,
                                child: const Icon(Icons.south_rounded,
                                    color: HudTheme.orange)),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(current.$3,
                                    style: const TextStyle(
                                        color: HudTheme.orangeText,
                                        fontWeight: FontWeight.w600)))
                          ]),
                          const SizedBox(height: 14),
                        ])),
                ...controls(),
              ])),
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                if (page > 0)
                  IconButton(
                      tooltip: 'Previous step',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: busy ? null : () => go(page - 1)),
                Expanded(
                    child: FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () {
                                if (last) {
                                  finish();
                                } else if (add) {
                                  connect();
                                } else {
                                  go(page + 1);
                                }
                              },
                        icon: Icon(last ? Icons.check : Icons.arrow_forward),
                        label: Text(last
                            ? (fresh ? 'Open Jarvis' : 'Finish tour')
                            : add
                                ? 'Save and continue'
                                : page == 0 && fresh && !connected
                                    ? 'Continue without key'
                                    : 'Next')))
              ]))
        ])));
  }
}
