import 'package:flutter/material.dart';

class Brand {
  static const navy = Color(0xFF0A1628);
  static const navy2 = Color(0xFF0F2A4A);
  static const card = Color(0xFF132B48);
  static const turquoise = Color(0xFF19D3C5);
  static const warn = Color(0xFFFFB020);
  static const danger = Color(0xFFFF5C5C);
  static const textDim = Color(0xFF9FB3C8);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.turquoise,
    brightness: Brightness.dark,
    surface: Brand.navy,
  ).copyWith(primary: Brand.turquoise, secondary: Brand.turquoise);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.navy,
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.navy,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: Brand.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Brand.navy2,
      indicatorColor: Brand.turquoise.withValues(alpha: 0.2),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

String formatBps(int bps) {
  final bits = bps * 8;
  if (bits >= 1000000) return '${(bits / 1000000).toStringAsFixed(1)} Mbps';
  if (bits >= 1000) return '${(bits / 1000).toStringAsFixed(0)} Kbps';
  return '$bits bps';
}

String formatBytes(int b) {
  if (b >= 1073741824) return '${(b / 1073741824).toStringAsFixed(2)} GB';
  if (b >= 1048576) return '${(b / 1048576).toStringAsFixed(1)} MB';
  if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  return '$b B';
}

String formatDuration(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  return '${two(h)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}
