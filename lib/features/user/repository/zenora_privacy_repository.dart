import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

class ZenoraPrivacyPolicies {
  static const lastSeen = 'last_seen';
  static const profilePhoto = 'profile_photo';
  static const privateUsername = 'private_username';
  static const groupsChannels = 'groups_channels';
  static const all = <String>{lastSeen, profilePhoto, privateUsername, groupsChannels};
}

class ZenoraPrivacyState {
  const ZenoraPrivacyState({
    this.loaded = false,
    this.loading = false,
    this.saving = false,
    this.settings = const <String, String>{
      ZenoraPrivacyPolicies.lastSeen: 'everybody',
      ZenoraPrivacyPolicies.profilePhoto: 'everybody',
      ZenoraPrivacyPolicies.privateUsername: 'everybody',
      ZenoraPrivacyPolicies.groupsChannels: 'everybody',
    },
    this.exceptionCounts = const <String, Map<String, int>>{},
    this.error,
  });

  final bool loaded;
  final bool loading;
  final bool saving;
  final Map<String, String> settings;
  final Map<String, Map<String, int>> exceptionCounts;
  final String? error;

  ZenoraPrivacyState copyWith({
    bool? loaded,
    bool? loading,
    bool? saving,
    Map<String, String>? settings,
    Map<String, Map<String, int>>? exceptionCounts,
    String? error,
    bool clearError = false,
  }) =>
      ZenoraPrivacyState(
        loaded: loaded ?? this.loaded,
        loading: loading ?? this.loading,
        saving: saving ?? this.saving,
        settings: settings ?? this.settings,
        exceptionCounts: exceptionCounts ?? this.exceptionCounts,
        error: clearError ? null : (error ?? this.error),
      );
}

final zenoraPrivacyControllerProvider =
    StateNotifierProvider<ZenoraPrivacyController, ZenoraPrivacyState>(
  (ref) => ZenoraPrivacyController(ZenoraPrivacyRepository.instance),
);

class ZenoraPrivacyController extends StateNotifier<ZenoraPrivacyState> {
  ZenoraPrivacyController(this._repository) : super(const ZenoraPrivacyState());

  final ZenoraPrivacyRepository _repository;

  Future<void> load({bool force = false}) async {
    if (state.loading || (state.loaded && !force)) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final result = await _repository.fetchSettings();
      state = state.copyWith(
        loaded: true,
        loading: false,
        settings: result.settings,
        exceptionCounts: result.exceptionCounts,
        clearError: true,
      );
    } catch (error, stack) {
      debugPrint('[Zenora privacy] settings load failed: $error\n$stack');
      state = state.copyWith(loading: false, error: error.toString());
    }
  }

  Future<void> updatePolicy({
    required String policyKey,
    required String visibility,
  }) async {
    if (!ZenoraPrivacyPolicies.all.contains(policyKey)) {
      throw ArgumentError.value(policyKey, 'policyKey');
    }
    if (!const <String>{'everybody', 'contacts', 'nobody'}.contains(visibility)) {
      throw ArgumentError.value(visibility, 'visibility');
    }
    state = state.copyWith(saving: true, clearError: true);
    try {
      final result = await _repository.updatePolicy(
        policyKey: policyKey,
        visibility: visibility,
      );
      state = state.copyWith(
        loaded: true,
        saving: false,
        settings: result.settings,
        exceptionCounts: result.exceptionCounts,
        clearError: true,
      );
    } catch (error, stack) {
      debugPrint('[Zenora privacy] policy update failed: $error\n$stack');
      state = state.copyWith(saving: false, error: error.toString());
      rethrow;
    }
  }

  Future<void> refreshCounts() async {
    try {
      final result = await _repository.fetchSettings();
      state = state.copyWith(
        loaded: true,
        settings: result.settings,
        exceptionCounts: result.exceptionCounts,
        clearError: true,
      );
    } catch (error) {
      state = state.copyWith(error: error.toString());
    }
  }
}

class ZenoraPrivacySettingsResult {
  const ZenoraPrivacySettingsResult({
    required this.settings,
    required this.exceptionCounts,
  });
  final Map<String, String> settings;
  final Map<String, Map<String, int>> exceptionCounts;
}

class ZenoraPrivacyRepository {
  ZenoraPrivacyRepository({ZenoraApiClient? api}) : _apiOverride = api;

  static final instance = ZenoraPrivacyRepository();
  final ZenoraApiClient? _apiOverride;
  ZenoraApiClient get _api => _apiOverride ?? ZenoraApiClient.instance;

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  String _string(dynamic value) => value == null ? '' : value.toString();
  int _int(dynamic value) => int.tryParse(_string(value)) ?? 0;

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final response = await _api.dio.get(
        path,
        queryParameters: queryParameters,
        options: Options(headers: const {
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
        }),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true) {
        throw ZenoraApiException(
          _string(payload['error']).isEmpty
              ? 'ZENORA_PRIVACY_REQUEST_FAILED'
              : _string(payload['error']),
          response.statusCode ?? 502,
        );
      }
      return payload;
    } on DioException catch (error) {
      final payload = _map(error.response?.data);
      throw ZenoraApiException(
        _string(payload['error']).isEmpty
            ? 'ZENORA_PRIVACY_REQUEST_FAILED'
            : _string(payload['error']),
        error.response?.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> _postForm(
    String path,
    Map<String, dynamic> fields,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final csrf = await _api.getCsrfToken(forceRefresh: attempt > 0);
      try {
        final response = await _api.dio.post(
          path,
          data: FormData.fromMap(fields),
          options: Options(
            headers: {'X-CSRF-Token': csrf},
            contentType: Headers.multipartFormDataContentType,
          ),
        );
        final payload = _map(response.data);
        if (payload['ok'] == true) return payload;
        final code = _string(payload['error']);
        if (attempt == 0 && code == 'CSRF_INVALID') continue;
        throw ZenoraApiException(
          code.isEmpty ? 'ZENORA_PRIVACY_UPDATE_FAILED' : code,
          response.statusCode ?? 502,
        );
      } on DioException catch (error) {
        final payload = _map(error.response?.data);
        final code = _string(payload['error']);
        final status = error.response?.statusCode;
        if (attempt == 0 && (status == 419 || code == 'CSRF_INVALID')) {
          continue;
        }
        throw ZenoraApiException(
          code.isEmpty ? 'ZENORA_PRIVACY_UPDATE_FAILED' : code,
          status,
        );
      }
    }
    throw const ZenoraApiException('CSRF_TOKEN_UNAVAILABLE', 419);
  }

  ZenoraPrivacySettingsResult _settingsResult(Map<String, dynamic> payload) {
    final rawSettings = _map(payload['settings']);
    final settings = <String, String>{};
    for (final key in ZenoraPrivacyPolicies.all) {
      final value = _string(rawSettings[key]).toLowerCase();
      settings[key] = const <String>{'everybody', 'contacts', 'nobody'}
              .contains(value)
          ? value
          : 'everybody';
    }
    final rawCounts = _map(payload['exception_counts']);
    final counts = <String, Map<String, int>>{};
    for (final key in ZenoraPrivacyPolicies.all) {
      final item = _map(rawCounts[key]);
      counts[key] = <String, int>{
        'allow': _int(item['allow']),
        'deny': _int(item['deny']),
      };
    }
    return ZenoraPrivacySettingsResult(
      settings: settings,
      exceptionCounts: counts,
    );
  }

  Future<ZenoraPrivacySettingsResult> fetchSettings() async {
    return _settingsResult(await _getJson('privacy_settings_get.php'));
  }

  Future<ZenoraPrivacySettingsResult> updatePolicy({
    required String policyKey,
    required String visibility,
  }) async {
    final payload = await _postForm('privacy_settings_update.php', {
      'privacy_key': policyKey,
      'visibility': visibility,
    });
    return _settingsResult(payload);
  }

  Future<List<Map<String, dynamic>>> fetchExceptions({
    required String policyKey,
    required String effect,
  }) async {
    if (!ZenoraPrivacyPolicies.all.contains(policyKey) ||
        !const <String>{'allow', 'deny'}.contains(effect)) {
      throw ArgumentError('Invalid privacy exception request.');
    }
    final payload = await _getJson(
      'privacy_exceptions_list.php',
      queryParameters: {'privacy_key': policyKey, 'effect': effect},
    );
    final values = payload['users'];
    if (values is! List) {
      throw const ZenoraApiException('PRIVACY_EXCEPTIONS_RESPONSE_INVALID', 502);
    }
    return values.whereType<Map>().map(_map).toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> searchTargets({
    required String query,
    String scope = 'contacts',
    int limit = 60,
  }) async {
    final validScope =
        const <String>{'contacts', 'all'}.contains(scope) ? scope : 'contacts';
    final normalized = query.trim();
    if (validScope == 'all' && normalized.length < 2) {
      return <Map<String, dynamic>>[];
    }
    final payload = await _getJson(
      'privacy_targets_search.php',
      queryParameters: {
        'scope': validScope,
        'q': normalized,
        'limit': limit.clamp(10, 80),
      },
    );
    final values = payload['users'];
    if (values is! List) {
      throw const ZenoraApiException('PRIVACY_TARGET_SEARCH_RESPONSE_INVALID', 502);
    }
    return values.whereType<Map>().map(_map).toList(growable: false);
  }

  Future<Map<String, dynamic>> updateExceptions({
    required String policyKey,
    required String effect,
    required String action,
    required List<int> userIds,
  }) async {
    if (!ZenoraPrivacyPolicies.all.contains(policyKey) ||
        !const <String>{'allow', 'deny'}.contains(effect) ||
        !const <String>{'add', 'remove'}.contains(action)) {
      throw ArgumentError('Invalid privacy exception mutation.');
    }
    final ids = userIds.where((id) => id > 0).toSet().toList(growable: false);
    if (ids.isEmpty) throw const ZenoraApiException('USERS_REQUIRED', 422);
    if (ids.length > 100) throw const ZenoraApiException('TOO_MANY_USERS', 422);
    final response = await _postForm('privacy_exceptions_update.php', {
      'privacy_key': policyKey,
      'effect': effect,
      'action': action,
      'user_ids': jsonEncode(ids),
    });

    // A successful HTTP/JSON envelope is not enough: older server schemas
    // could acknowledge a write while a restrictive unique index discarded
    // all but one target. Require the server's post-write verification count.
    if (action == 'add' && _int(response['applied_count']) != ids.length) {
      throw const ZenoraApiException(
        'PRIVACY_EXCEPTION_WRITE_NOT_CONFIRMED',
        502,
      );
    }
    return response;
  }
}
