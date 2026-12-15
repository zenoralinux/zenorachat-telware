import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Loads the signed-in user's effective accent from the same appearance
/// preferences endpoint used by ZenoraChat Web.
class ZenoraAppearanceRepository {
  ZenoraAppearanceRepository._();

  static final ZenoraAppearanceRepository instance =
      ZenoraAppearanceRepository._();

  static const String _cachePrefix = 'zenora_appearance_accent_';
  final ZenoraApiClient _api = ZenoraApiClient.instance;

  static const Map<String, List<String>> _presetAccents = {
    'graphite': ['#568af2', '#477fce'],
    'midnight': ['#829dff', '#596fc4'],
    'ocean': ['#42b8c7', '#168d9c'],
    'lavender': ['#b59af4', '#8964c5'],
    'arctic': ['#83c1ef', '#4f91bd'],
    'classic': ['#2aabee', '#229ed9'],
    'deep-space': ['#ad93ff', '#805fc4'],
    'pure-light': ['#a9bbef', '#516eac'],
    'emerald': ['#4cc89a', '#16845e'],
    'aurora': ['#63d6d0', '#168f93'],
    'sandstone': ['#e0b47a', '#a86d32'],
    'cyber-neon': ['#c7f36b', '#608b19'],
  };

  static Color? parseAccentColor(dynamic raw) {
    final value = (raw ?? '').toString().trim();
    if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) return null;
    final rgb = int.tryParse(value.substring(1), radix: 16);
    return rgb == null ? null : Color(0xFF000000 | rgb);
  }

  /// Mirrors the web appearance engine: custom colors win; otherwise the
  /// selected preset and mode determine the active accent. Telware retains its
  /// current dark visual mode, so "system" maps to the dark preset accent.
  static Color? resolveEffectiveAccent(Map<String, dynamic> preferences) {
    final rawCustom = preferences['accentCustom'];
    final isCustom = rawCustom == true ||
        rawCustom == 1 ||
        rawCustom == '1' ||
        rawCustom?.toString().toLowerCase() == 'true';

    if (isCustom) {
      return parseAccentColor(preferences['accentColor']);
    }

    final preset = (preferences['preset'] ?? 'graphite').toString();
    final colors = _presetAccents[preset];
    if (colors == null) {
      return parseAccentColor(preferences['accentColor']);
    }

    final mode = (preferences['mode'] ?? 'system').toString();
    final modeIndex = mode == 'light' ? 1 : 0;
    return parseAccentColor(colors[modeIndex]);
  }

  String _cacheKey(int userId) => '$_cachePrefix$userId';

  Color? readCachedAccentColor(int userId) {
    if (userId <= 0 || !Hive.isBoxOpen('zenora-session')) return null;
    final raw = Hive.box<String>('zenora-session').get(_cacheKey(userId));
    return parseAccentColor(raw);
  }

  Future<Color> fetchAndCacheAccentColor(int userId) async {
    if (userId <= 0) {
      throw ArgumentError.value(userId, 'userId', 'Must be positive.');
    }

    final response = await _api.dio.get(
      'appearance_preferences.php',
      options: Options(
        headers: const {
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
        },
      ),
    );

    final payload = _asMap(response.data);
    if (payload['ok'] != true || payload['preferences'] is! Map) {
      throw StateError(
        (payload['error'] ?? 'APPEARANCE_PREFERENCES_UNAVAILABLE').toString(),
      );
    }

    final preferences = _asMap(payload['preferences']);
    final effectiveAccent = resolveEffectiveAccent(preferences);
    if (effectiveAccent == null) {
      throw const FormatException('The server returned an invalid accent color.');
    }

    final hex = '#${effectiveAccent.value.toRadixString(16).substring(2).padLeft(6, '0')}';
    if (Hive.isBoxOpen('zenora-session')) {
      await Hive.box<String>('zenora-session').put(_cacheKey(userId), hex);
    }
    return effectiveAccent;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) return <String, dynamic>{};
    return value.map(
      (key, item) => MapEntry(key.toString(), item),
    );
  }
}
