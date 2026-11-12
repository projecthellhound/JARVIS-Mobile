import 'package:flutter/material.dart';

import 'screens/chat_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/speed_test_screen.dart';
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
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final screens = <Widget>[
      ChatScreen(settingsService: widget.settingsService),
      SpeedTestScreen(settingsService: widget.settingsService),
      SettingsScreen(settingsService: widget.settingsService),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: screens,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: HudTheme.bg1,
          border: Border(
            top: BorderSide(color: HudTheme.borderSubtle, width: 0.8),
          ),
        ),
        child: NavigationBar(
          backgroundColor: HudTheme.bg1,
          indicatorColor: HudTheme.cyanDim,
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline, color: HudTheme.textSecondary),
              selectedIcon: Icon(Icons.chat_bubble, color: HudTheme.cyan),
              label: 'Chat',
            ),
            NavigationDestination(
              icon: Icon(Icons.speed_outlined, color: HudTheme.textSecondary),
              selectedIcon: Icon(Icons.speed, color: HudTheme.cyan),
              label: 'Speed Test',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_outlined, color: HudTheme.textSecondary),
              selectedIcon: Icon(Icons.tune, color: HudTheme.cyan),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
