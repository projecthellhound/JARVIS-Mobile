import 'package:flutter/material.dart';

import 'screens/chat_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import 'nvidia_defaults.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/settings_service.dart';
import 'theme/hud_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarDividerColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light));
  runApp(const JarvisMobileApp());
}

class JarvisMobileApp extends StatefulWidget {
  final SettingsService? settingsService;

  const JarvisMobileApp({super.key, this.settingsService});

  @override
  State<JarvisMobileApp> createState() => _JarvisMobileAppState();
}

class _JarvisMobileAppState extends State<JarvisMobileApp> {
  late final SettingsService _settingsService;

  @override
  void initState() {
    super.initState();
    _settingsService = widget.settingsService ?? SettingsService();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Jarvis',
      debugShowCheckedModeBanner: false,
      theme: HudTheme.themeData,
      home: _HomeShell(settingsService: _settingsService),
    );
  }
}

class _HomeShell extends StatefulWidget {
  final SettingsService settingsService;

  const _HomeShell({required this.settingsService});

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  bool? ready;
  final key = TextEditingController();
  String provider = 'nvidia';
  bool busy = false;
  String? error;
  @override
  void dispose() {
    key.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final id = await widget.settingsService.getProvider();
    if (mounted) {
      provider = id;
      setState(() => ready = prefs.getBool('accessReviewed') ?? false);
    }
  }

  Future<void> connect() async {
    if (busy || key.text.trim().isEmpty) return;
    final secret = key.text.trim();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final settings = widget.settingsService;
      await settings.setProvider(provider);
      await settings.setApiKey(secret);
      if (await settings.getApiKey() != secret) {
        throw StateError('Key unavailable');
      }
      if (!mounted) return;
      key.clear();
      await continueToJarvis();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Couldn’t save your key. Try again or continue to Settings.';
        });
      }
    }
  }

  Future<void> continueToJarvis() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('accessReviewed', true);
    if (mounted) setState(() => ready = true);
  }

  @override
  Widget build(BuildContext context) {
    if (ready == null) return const Scaffold();
    if (ready == true) {
      return ChatScreen(settingsService: widget.settingsService);
    }
    return Scaffold(
        body: SafeArea(
            child: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
      children: [
        const Icon(Icons.graphic_eq, size: 46, color: HudTheme.orange),
        const SizedBox(height: 18),
        Text('Meet Jarvis', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        const Text(
            'Add one AI key to chat. Your phone provides the voice for free.'),
        const SizedBox(height: 24),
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
        const SizedBox(height: 16),
        FilledButton(
            onPressed: busy || key.text.trim().isEmpty ? null : connect,
            child: Text(busy ? 'Saving…' : 'Start chatting')),
        TextButton(
            onPressed: busy ? null : continueToJarvis,
            child: const Text('Set up later')),
        const SizedBox(height: 16),
        const Text(
            'Microphone, calendar and location access are optional. Manage them in Settings → Permissions.'),
      ],
    )));
  }
}
