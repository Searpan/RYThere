import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rythere2/features/map/map_screen.dart';
import 'package:rythere2/app/theme.dart';

class RYThereApp extends StatefulWidget {
  const RYThereApp({super.key});

  @override
  State<RYThereApp> createState() => _RYThereAppState();
}

class _RYThereAppState extends State<RYThereApp> {
  static const _themePreferenceKey = 'dark_mode_enabled';
  ThemeMode _themeMode = ThemeMode.light;

  @override
  void initState() {
    super.initState();
    _loadThemePreference();
  }

  Future<void> _loadThemePreference() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool(_themePreferenceKey) ?? false;
    if (!mounted) return;
    setState(() => _themeMode = isDark ? ThemeMode.dark : ThemeMode.light);
  }

  Future<void> _toggleTheme(bool dark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_themePreferenceKey, dark);
    if (!mounted) return;
    setState(() => _themeMode = dark ? ThemeMode.dark : ThemeMode.light);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RYThere',
      theme: RYThereTheme.light,
      darkTheme: RYThereTheme.dark,
      themeMode: _themeMode,
      home: MapScreen(onToggleTheme: _toggleTheme, isDarkMode: _themeMode == ThemeMode.dark),
    );
  }
}
