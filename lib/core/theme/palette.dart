import 'package:flutter/material.dart';

/// Theme-aware bridge for legacy Telware widgets.
///
/// Keep colors here semantic instead of scattering light/dark literals through
/// screens. Every widget that reads this palette binds to Theme.of(context)
/// from its build method so an app-wide ThemeMode change rebuilds it.
class Palette {
  Palette._();

  static bool _isDark = true;

  static void bind(BuildContext context) {
    _isDark = Theme.of(context).brightness == Brightness.dark;
  }

  static Color get background =>
      _isDark ? const Color(0xFF151E27) : const Color(0xFFFFFFFF);
  static Color get primary =>
      _isDark ? const Color(0xFF5FA3DE) : const Color(0xFF3390EC);
  static Color get secondary =>
      _isDark ? const Color(0xFF1D2733) : const Color(0xFFFFFFFF);
  static Color get trinary =>
      _isDark ? const Color(0xFF212D3B) : const Color(0xFFFFFFFF);
  static Color get quaternary =>
      _isDark ? const Color(0xFF293849) : const Color(0xFFF2F3F5);
  static Color get tabBar =>
      _isDark ? const Color(0xFF242D39) : const Color(0xFFFFFFFF);
  static Color get scrollBar =>
      _isDark ? const Color(0xFF3D4A59) : const Color(0xFFB8C0C8);
  static Color get accent =>
      _isDark ? const Color(0xFF6EB2EF) : const Color(0xFF3390EC);
  static Color get primaryText =>
      _isDark ? const Color(0xFFFFFFFF) : const Color(0xFF212121);
  static Color get accentText =>
      _isDark ? const Color(0xFF7D8B99) : const Color(0xFF707579);
  static Color get icons =>
      _isDark ? const Color(0xFFFFFFFF) : const Color(0xFF7E8791);
  static Color get inactiveSwitch =>
      _isDark ? const Color(0xFF5E6265) : const Color(0xFFC6CBD1);
  static const Color error = Color(0xFFD32F2F);

  /// Historically used for very subtle separators rather than foreground text.
  static Color get black =>
      _isDark ? const Color(0xFF000000) : const Color(0xFFE5E8EB);
  static Color get drawerHeader =>
      _isDark ? const Color(0xFF222D3A) : const Color(0xFFFFFFFF);

  static const Color valid = Color(0xFF4CAF50);
  static const Color banned = Color(0xFFEE686F);
  static const Color deactivated = Color(0xFFFF9800);
  static const Color active = Color(0xFF4CAF50);
}
