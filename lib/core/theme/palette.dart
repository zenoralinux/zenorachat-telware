import 'package:flutter/material.dart';

class Palette {
  static const Color background = Color.fromRGBO(21, 30, 39, 1);
  static const Color primary = Color.fromRGBO(95, 163, 222, 1);
  static const Color secondary = Color.fromRGBO(29, 39, 51, 1);
  static const Color trinary = Color.fromRGBO(33, 45, 59, 1.0);
  static const Color quaternary = Color.fromRGBO(41, 56, 73, 1);
  static const Color tabBar = Color.fromRGBO(36, 45, 57, 1.0);
  static const Color scrollBar = Color.fromRGBO(61, 74, 89, 1.0);
  /// Neutral, non-branded color used only before an authenticated server
  /// appearance preference is available.
  static const Color neutralAction = Color.fromRGBO(158, 158, 158, 1);

  /// The single dynamic accent source for all interactive UI elements.
  /// It is populated from ZenoraChat's authenticated appearance API.
  static Color _accent = neutralAction;
  static Color get accent => _accent;

  /// Temporary source-compatible alias. It deliberately has no local color:
  /// every read resolves to the currently applied server accent.
  static Color get primary => _accent;

  static void setAccent(Color color) {
    _accent = color;
  }

  static void resetAccent() {
    _accent = neutralAction;
  }
  static const Color primaryText = Color.fromRGBO(255, 255, 255, 1);
  static const Color accentText = Color.fromRGBO(125, 139, 153, 1);
  static const Color icons = Colors.white;
  static const Color inactiveSwitch = Color.fromRGBO(94, 98, 101, 1.0);
  static const Color error = Color.fromRGBO(211, 47, 47, 1.0);
  static const Color black = Color.fromRGBO(0, 0, 0, 1);
  static const Color drawerHeader = Color.fromRGBO(34, 45, 58, 1);
  static const Color valid = Color.fromRGBO(76, 175, 80, 1.0);
  static const Color banned = Color.fromRGBO(238, 104, 111, 1);
  static const Color deactivated = Color.fromRGBO(255, 152, 0, 1);
  static const Color active = Color.fromRGBO(76, 175, 80, 1.0);
}
