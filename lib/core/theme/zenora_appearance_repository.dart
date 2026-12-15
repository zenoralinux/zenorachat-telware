import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Loads only the server-resolved appearance accent. Preset palettes and
/// custom/preset precedence remain exclusively owned by the PHP backend.
class ZenoraAppearanceRepository {
  ZenoraAppearanceRepository._();

  static final ZenoraAppearanceRepository instance =
      ZenoraAppearanceRepository._();

  static const String _cachePrefix = 'zenora_appearance_accent_';
  final ZenoraApiClient _api = ZenoraApiClient.instance;

  static Color? parseAccentColor(dynamic raw) {
    final value = (raw ?? '').toString().trim();
    if (!RegExp(r'^#[0-9a-fA-F]{6}

  String _cacheKey(int userId, String resolvedMode) =>
      '$_cachePrefix${userId}_$resolvedMode';

  Color? readCachedAccentColor(
    int userId, {
    required String clientMode,
  }) {
    if (userId <= 0 ||
        !const {'light', 'dark'}.contains(clientMode) ||
        !Hive.isBoxOpen('zenora-session')) {
      return null;
    }
    final raw = Hive.box<String>('zenora-session')
        .get(_cacheKey(userId, clientMode));
    return parseAccentColor(raw);
  }

  Future<Color> fetchAndCacheAccentColor(
    int userId, {
    required String clientMode,
  }) async {
    if (userId <= 0) {
      throw ArgumentError.value(userId, 'userId', 'Must be positive.');
    }
    if (!const {'light', 'dark'}.contains(clientMode)) {
      throw ArgumentError.value(
        clientMode,
        'clientMode',
        'Must be light or dark.',
      );
    }

    final response = await _api.dio.get(
      'appearance_preferences.php',
      queryParameters: {'resolved_mode': clientMode},
      options: Options(
        headers: const {
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
        },
      ),
    );

    final payload = _asMap(response.data);
    final effectiveAccent = resolveServerAccentResponse(payload);
    final resolvedMode = (payload['resolvedMode'] ?? '').toString();

    final hex =
        '#${effectiveAccent.value.toRadixString(16).substring(2).padLeft(6, '0')}';
    if (Hive.isBoxOpen('zenora-session')) {
      await Hive.box<String>('zenora-session')
          .put(_cacheKey(userId, clientMode), hex);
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
).hasMatch(value)) return null;
    final rgb = int.tryParse(value.substring(1), radix: 16);
    return rgb == null ? null : Color(0xFF000000 | rgb);
  }

  /// Validates the authoritative API contract. Flutter intentionally does
  /// not resolve presets or custom-color precedence locally.
  static Color resolveServerAccentResponse(Map<String, dynamic> payload) {
    if (payload['ok'] != true || payload['preferences'] is! Map) {
      throw StateError(
        (payload['error'] ?? 'APPEARANCE_PREFERENCES_UNAVAILABLE').toString(),
      );
    }
    final resolvedMode = (payload['resolvedMode'] ?? '').toString();
    if (!const {'light', 'dark'}.contains(resolvedMode)) {
      throw const FormatException(
        'The server did not return a valid resolvedMode.',
      );
    }
    final color = parseAccentColor(payload['effectiveAccentColor']);
    if (color == null) {
      throw const FormatException(
        'The server did not return a valid effectiveAccentColor. '
        'Deploy the Zenora appearance API contract update.',
      );
    }
    return color;
  }

  String _cacheKey(int userId, String resolvedMode) =>
      '$_cachePrefix${userId}_$resolvedMode';

  Color? readCachedAccentColor(
    int userId, {
    required String clientMode,
  }) {
    if (userId <= 0 ||
        !const {'light', 'dark'}.contains(clientMode) ||
        !Hive.isBoxOpen('zenora-session')) {
      return null;
    }
    final raw = Hive.box<String>('zenora-session')
        .get(_cacheKey(userId, clientMode));
    return parseAccentColor(raw);
  }

  Future<Color> fetchAndCacheAccentColor(
    int userId, {
    required String clientMode,
  }) async {
    if (userId <= 0) {
      throw ArgumentError.value(userId, 'userId', 'Must be positive.');
    }
    if (!const {'light', 'dark'}.contains(clientMode)) {
      throw ArgumentError.value(
        clientMode,
        'clientMode',
        'Must be light or dark.',
      );
    }

    final response = await _api.dio.get(
      'appearance_preferences.php',
      queryParameters: {'resolved_mode': clientMode},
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

    final resolvedMode = (payload['resolvedMode'] ?? '').toString();
    if (!const {'light', 'dark'}.contains(resolvedMode)) {
      throw const FormatException(
        'The server did not return a valid resolvedMode.',
      );
    }

    final effectiveAccent = parseAccentColor(payload['effectiveAccentColor']);
    if (effectiveAccent == null) {
      throw const FormatException(
        'The server did not return a valid effectiveAccentColor. '
        'Deploy the Zenora appearance API contract update.',
      );
    }

    final hex =
        '#${effectiveAccent.value.toRadixString(16).substring(2).padLeft(6, '0')}';
    if (Hive.isBoxOpen('zenora-session')) {
      await Hive.box<String>('zenora-session')
          .put(_cacheKey(userId, resolvedMode), hex);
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
