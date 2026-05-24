import 'package:flutter/material.dart';

class RYThereTheme {
  static const Color primary = Color(0xFF0A2A5A); // deep navy
  static const Color accent = Color(0xFFFF7A18); // orange

  static final ThemeData light = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme(
      brightness: Brightness.light,
      primary: primary,
      onPrimary: Colors.white,
      secondary: accent,
      onSecondary: Colors.white,
      error: Colors.red,
      onError: Colors.white,
      surface: Colors.white,
      onSurface: Colors.black,
    ),
    scaffoldBackgroundColor: const Color(0xFFF4F6F9),
    appBarTheme: const AppBarTheme(
      backgroundColor: primary,
      foregroundColor: Colors.white,
      centerTitle: false,
      elevation: 0,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.white),
    ),
    textTheme: const TextTheme(
      bodyLarge: TextStyle(fontSize: 16.0),
      titleLarge: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
      labelLarge: TextStyle(fontWeight: FontWeight.w600),
    ),
  );

  static final ThemeData dark = ThemeData(
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(seedColor: primary, brightness: Brightness.dark),
    useMaterial3: true,
    scaffoldBackgroundColor: const Color(0xFF0A0F14),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF071426),
      foregroundColor: Colors.white,
      elevation: 0,
    ),
  );
}
