import 'package:flutter/material.dart';

import 'screens/chat_screen.dart';
import 'screens/setup_tour.dart';
import 'package:flutter/services.dart';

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
    return SetupTour(
        settings: widget.settingsService, finish: continueToJarvis);
  }
}
