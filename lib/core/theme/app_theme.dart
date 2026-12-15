import 'package:flutter/material.dart';

class AppTheme {
  static const Color purple = Color(0xFF6739D5);
  static const Color orange = Color(0xFFFF762E);
  static const Color green = Color(0xFF13B987);

  static ThemeData get light => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: purple,
          primary: purple,
          secondary: orange,
          tertiary: green,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF8F7FC),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF8F7FC),
          foregroundColor: Color(0xFF17243B),
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      );

  static ThemeData get dark => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: purple,
          primary: const Color(0xFFB9A1FF),
          secondary: const Color(0xFFFFA36F),
          brightness: Brightness.dark,
        ),
      );
}
