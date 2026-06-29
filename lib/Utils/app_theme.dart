import 'package:flutter/material.dart';

// ── Brand colors (same for both modes) ──────────────
class AppColors {
  static const blue   = Color(0xFF2B4FC7);
  static const green  = Color(0xFF2E9E3E);
  static const amber  = Color(0xFFF5C518);
  static const red    = Color(0xFFD32F2F);
  static const teal   = Color(0xFF00897B);
  static const purple = Color(0xFF9C27B0);
  static const orange  = Color(0xFFFF5722);
  static const cyan = Color(0xFF00BCD4);
  static const orange1  = Color(0xFFFF5722);

  // Light
  static const lightBg      = Color(0xFFFFFFFF);
  static const lightSurface = Color(0xFFF5F5F5);
  static const lightBorder  = Color(0x22000000);
  static const lightTextHi  = Color(0xFF1A1A2E);
  static const lightTextLo  = Color(0xFF666666);

  // Dark
  static const darkBg      = Color(0xFF0F1117);
  static const darkSurface = Color(0xFF1A1D27);
  static const darkBorder  = Color(0x12FFFFFF);
  static const darkTextHi  = Colors.white;
  static const darkTextLo  = Color(0x99FFFFFF);
}

// ── Theme helper ─────────────────────────────────────
class AppTheme {
  final bool isDark;
  AppTheme(this.isDark);

  Color get bg      => isDark ? AppColors.darkBg      : AppColors.lightBg;
  Color get surface => isDark ? AppColors.darkSurface  : AppColors.lightSurface;
  Color get border  => isDark ? AppColors.darkBorder   : AppColors.lightBorder;
  Color get textHi  => isDark ? AppColors.darkTextHi   : AppColors.lightTextHi;
  Color get textLo  => isDark ? AppColors.darkTextLo   : AppColors.lightTextLo;
  Color get blue    => AppColors.blue;
  Color get green   => AppColors.green;
  Color get amber   => AppColors.amber;
  Color get red     => AppColors.red;
  Color get teal    => AppColors.teal;
  Color get purple  => AppColors.purple;
  Color get orange  => AppColors.orange;
  Color get cyan    => AppColors.cyan;

  Color get chipBg => isDark
      ? const Color(0xFF1E2742)
      : const Color(0xFFEEF2FF);

  Color get chipBorder => isDark
      ? const Color(0xFF3A4570)
      : const Color(0xFFC7D2FE);

  Color get chipText => isDark
      ? const Color(0xFFAAB8FF)
      : const Color(0xFF3949AB);

  Color get chipDanger => isDark
      ? const Color(0xFFFF7B7B)
      : const Color(0xFFC0392B);

  // ← these were outside the class due to the stray } above
  Color get rowAlt => isDark
      ? const Color(0x14FFFFFF)
      : const Color(0xFFF9FAFB);

  Color get softBg => isDark
      ? const Color(0xFF151821)
      : const Color(0xFFF9FAFB);

  Color get cardTint => isDark
      ? const Color(0xFF1F2330)
      : const Color(0xFFFFFFFF);

  double get selectedOpacity => isDark ? 0.16 : 0.08;
  double get tintOpacity     => isDark ? 0.14 : 0.08;
} // ← the ONE closing brace for AppTheme

// ── Global notifier — import this everywhere ─────────
class ThemeNotifier extends ValueNotifier<bool> {
  ThemeNotifier() : super(false);

  bool get isDark => value;
  void toggle()   => value = !value;
  AppTheme get theme => AppTheme(isDark);
}

final themeNotifier = ThemeNotifier();