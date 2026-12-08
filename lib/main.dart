import 'package:flutter/material.dart';

import 'screens/chat_screen.dart';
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
      title: 'J.A.R.V.I.S.',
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
  // No tab bar. The app is the core and the conversation; settings and the
  // speed test are somewhere you go, not a permanent third of the chrome.
  @override
  Widget build(BuildContext context) {
    return ChatScreen(settingsService: widget.settingsService);
  }
}
