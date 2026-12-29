import 'package:flutter/material.dart';

/// Denim and brass: the jacket and the chip in its pocket.
abstract final class Palette {
  static const midnight = Color(0xFF0E1D3A);
  static const denim = Color(0xFF1A3160);
  static const seam = Color(0xFF35528F);
  static const washed = Color(0xFFABC2F0);
  static const bone = Color(0xFFF7F1E3);
  static const brass = Color(0xFFF4B63F);
  static const flare = Color(0xFFFF6B5E);
}

const displayFont = 'Bowlby One';

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Palette.seam, brightness: Brightness.dark).copyWith(
    primary: Palette.brass,
    onPrimary: Palette.midnight,
    primaryContainer: Palette.brass,
    onPrimaryContainer: Palette.midnight,
    secondaryContainer: Palette.seam,
    onSecondaryContainer: Palette.bone,
    surface: Palette.midnight,
    onSurface: Palette.bone,
    onSurfaceVariant: Palette.washed,
    surfaceContainerHighest: Palette.denim,
    outline: Palette.seam,
    outlineVariant: Palette.seam,
    error: Palette.flare,
    onError: Palette.midnight,
  );
  const button = TextStyle(fontFamily: 'Barlow', fontWeight: FontWeight.w700, fontSize: 17);
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Barlow',
    scaffoldBackgroundColor: Palette.midnight,
    textTheme: const TextTheme(
      bodyMedium: TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w500),
      bodyLarge: TextStyle(fontSize: 17, height: 1.35, fontWeight: FontWeight.w500),
    ),
    appBarTheme: const AppBarTheme(
        backgroundColor: Palette.midnight, surfaceTintColor: Colors.transparent, titleSpacing: 20),
    cardTheme: CardThemeData(
      color: Palette.denim,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            textStyle: button, shape: buttonShape, minimumSize: const Size(48, 48))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            foregroundColor: Palette.bone,
            side: const BorderSide(color: Palette.washed),
            textStyle: button, shape: buttonShape, minimumSize: const Size(48, 48))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.midnight,
      hintStyle: const TextStyle(color: Palette.washed),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.seam)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Palette.denim,
      selectedColor: Palette.brass,
      checkmarkColor: Palette.midnight,
      side: const BorderSide(color: Palette.seam),
      labelStyle: TextStyle(
          fontFamily: 'Barlow', fontSize: 15, fontWeight: FontWeight.w700,
          color: WidgetStateColor.resolveWith(
              (states) => states.contains(WidgetState.selected) ? Palette.midnight : Palette.bone)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Palette.denim,
      indicatorColor: Palette.brass,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? Palette.midnight : Palette.washed)),
      labelTextStyle: const WidgetStatePropertyAll(TextStyle(
          fontFamily: 'Barlow', fontSize: 12, fontWeight: FontWeight.w700, color: Palette.bone)),
    ),
  );
}

const headingStyle = TextStyle(fontFamily: displayFont, fontSize: 20, height: 1.2);

Widget card(BuildContext c, Widget child) => Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(padding: const EdgeInsets.all(18), child: child),
    );
