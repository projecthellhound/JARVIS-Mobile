import 'package:flutter/material.dart';

import 'screens/chat_screen.dart';
import 'widgets/access_checklist.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/settings_service.dart';
import 'theme/hud_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() => ready = prefs.getBool('accessReviewed') ?? false);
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
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      children: [
        const Icon(Icons.tune, size: 42, color: Color(0xffff9d2e)),
        const SizedBox(height: 20),
        Text('Choose what Jarvis can access',
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        const Text(
            'Each permission is optional. Tap Allow to review Android’s prompt, or continue and decide later in Settings.'),
        const SizedBox(height: 18),
        const AccessChecklist(),
        const SizedBox(height: 24),
        FilledButton(
            onPressed: continueToJarvis,
            child: const Text('Continue to Jarvis')),
      ],
    )));
  }
}
