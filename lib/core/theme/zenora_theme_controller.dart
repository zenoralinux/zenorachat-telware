import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

final zenoraThemeModeProvider =
    StateNotifierProvider<ZenoraThemeController, ThemeMode>(
  (ref) => ZenoraThemeController(),
);

/// Persists the local theme immediately and mirrors the complete appearance
/// preference document to the existing Zenora PHP API when a session exists.
class ZenoraThemeController extends StateNotifier<ThemeMode> {
  ZenoraThemeController() : super(_readStoredMode());

  static const String _modeKey = 'appearance-mode';
  static const String _preferencesKey = 'appearance-preferences-json';

  Map<String, dynamic>? _preferences;
  bool _isRemoteLoading = false;
  int _localRevision = 0;

  Box<String>? get _sessionBox =>
      Hive.isBoxOpen('zenora-session')
          ? Hive.box<String>('zenora-session')
          : null;

  static ThemeMode _readStoredMode() {
    if (!Hive.isBoxOpen('zenora-session')) return ThemeMode.system;
    return _parseMode(Hive.box<String>('zenora-session').get(_modeKey));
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

  Future<void> refreshFromServer() async {
    if (_isRemoteLoading) return;
    _isRemoteLoading = true;
    final revisionAtStart = _localRevision;
    try {
      final preferences =
          await ZenoraApiClient.instance.fetchAppearancePreferences();
      _preferences = Map<String, dynamic>.from(preferences);
      await _sessionBox?.put(
        _preferencesKey,
        jsonEncode(_preferences),
      );

      if (revisionAtStart == _localRevision) {
        final remoteMode = _parseMode(_preferences?['mode']);
        state = remoteMode;
        await _sessionBox?.put(_modeKey, _modeName(remoteMode));
      } else {
        unawaited(_saveModeToServer(state));
      }
    } catch (error) {
      debugPrint('Zenora appearance preference sync failed: $error');
    } finally {
      _isRemoteLoading = false;
    }
  }

  Future<void> toggle() async {
    final currentBrightness = state == ThemeMode.system
        ? WidgetsBinding.instance.platformDispatcher.platformBrightness
        : state == ThemeMode.dark
            ? Brightness.dark
            : Brightness.light;
    await setMode(
      currentBrightness == Brightness.dark
          ? ThemeMode.light
          : ThemeMode.dark,
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    _localRevision++;
    state = mode;
    await _sessionBox?.put(_modeKey, _modeName(mode));
    unawaited(_saveModeToServer(mode));
  }

  Future<void> _saveModeToServer(ThemeMode mode) async {
    try {
      var preferences = _preferences;
      if (preferences == null) {
        final cached = _sessionBox?.get(_preferencesKey);
        if (cached != null && cached.isNotEmpty) {
          final decoded = jsonDecode(cached);
          if (decoded is Map) {
            preferences = decoded.map(
              (key, value) => MapEntry(key.toString(), value),
            );
          }
        }
      }
      preferences ??=
          await ZenoraApiClient.instance.fetchAppearancePreferences();

      final updated = Map<String, dynamic>.from(preferences)
        ..['mode'] = _modeName(mode);
      final saved = await ZenoraApiClient.instance
          .saveAppearancePreferences(updated);
      _preferences = Map<String, dynamic>.from(saved);
      await _sessionBox?.put(
        _preferencesKey,
        jsonEncode(_preferences),
      );
    } catch (error) {
      // The local mode remains active when the network or an older server
      // revision cannot persist the optional appearance preference.
      debugPrint('Zenora appearance preference save failed: $error');
    }
  }
}
