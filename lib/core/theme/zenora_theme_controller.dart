import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

final zenoraThemeModeProvider =
    StateNotifierProvider<ZenoraThemeController, ThemeMode>(
  (ref) => ZenoraThemeController(),
);

/// Stores the selected appearance only on this device/account installation.
/// Theme preferences are intentionally never read from or written to the API.
class ZenoraThemeController extends StateNotifier<ThemeMode> {
  ZenoraThemeController() : super(_readStoredMode());

  static const String _modeKey = 'appearance-mode';

  Box<String>? get _localBox => Hive.isBoxOpen('zenora-local-preferences')
      ? Hive.box<String>('zenora-local-preferences')
      : null;

  static ThemeMode _readStoredMode() {
    if (!Hive.isBoxOpen('zenora-local-preferences')) return ThemeMode.system;
    return _parseMode(Hive.box<String>('zenora-local-preferences').get(_modeKey));
  }

  static ThemeMode _parseMode(dynamic value) {
    switch ((value ?? '').toString().toLowerCase()) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static String _modeName(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  Future<void> toggle() async {
    final brightness = state == ThemeMode.system
        ? WidgetsBinding.instance.platformDispatcher.platformBrightness
        : state == ThemeMode.dark
            ? Brightness.dark
            : Brightness.light;
    await setMode(
      brightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    await _localBox?.put(_modeKey, _modeName(mode));
  }
}
