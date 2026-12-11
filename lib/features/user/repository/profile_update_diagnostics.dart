import 'dart:convert';

import 'package:dio/dio.dart';

/// Builds a safe, copyable diagnostic report for a failed profile update.
///
/// The report intentionally omits request bodies, headers, cookies, CSRF
/// tokens, and arbitrary response fields that could contain private data.
class ZenoraProfileUpdateDiagnostics {
  static const marker = 'PROFILE_UPDATE_DIAGNOSTIC\n';

  static String fromDio(DioException error) {
    final response = error.response;
    return _format(
      requestOptions: error.requestOptions,
      statusCode: response?.statusCode,
      dioType: error.type.name,
      contentType: response?.headers.value('content-type'),
      body: response?.data,
      transportMessage: response == null ? error.message : null,
    );
  }

  static String fromResponse(Response<dynamic> response) {
    return _format(
      requestOptions: response.requestOptions,
      statusCode: response.statusCode,
      dioType: 'none',
      contentType: response.headers.value('content-type'),
      body: response.data,
    );
  }

  static String fromUnexpected(Object error) {
    return '${marker}Operation: POST profile_update.php\n'
        'HTTP status: unavailable\n'
        'Error type: ${error.runtimeType}\n'
        'Details: ${_safeText(error.toString(), maxLength: 700)}';
  }

  static String _format({
    required RequestOptions requestOptions,
    required int? statusCode,
    required String dioType,
    required String? contentType,
    required dynamic body,
    String? transportMessage,
  }) {
    final uri = requestOptions.uri.replace(
      userInfo: '',
      query: '',
      fragment: '',
    );
    final lines = <String>[
      'Operation: POST profile_update.php',
      'Request: ${uri.toString()}',
      'HTTP status: ${statusCode?.toString() ?? 'no response'}',
      'Dio error type: $dioType',
      if ((contentType ?? '').isNotEmpty) 'Content-Type: $contentType',
    ];
    final apiError = _apiError(body);
    if (apiError.isNotEmpty) lines.add('API error: $apiError');
    final responseText = _safeBody(body);
    if (responseText.isNotEmpty) {
      lines.add('Server response:');
      lines.add(responseText);
    }
    if ((transportMessage ?? '').trim().isNotEmpty) {
      lines.add('Transport message: ${_safeText(transportMessage!, maxLength: 500)}');
    }
    return '$marker${lines.join('\n')}';
  }

  static String _apiError(dynamic body) {
    if (body is Map) {
      final value = body['error'] ?? body['code'];
      return _safeText(value?.toString() ?? '', maxLength: 160);
    }
    if (body is String) {
      final match = RegExp(
        r'"(?:error|code)"\s*:\s*"([^"]+)"',
        caseSensitive: false,
      ).firstMatch(body);
      return _safeText(match?.group(1) ?? '', maxLength: 160);
    }
    return '';
  }

  static String _safeBody(dynamic body) {
    if (body == null) return '';
    dynamic safeValue = body;
    if (body is Map) {
      const allowedKeys = <String>{
        'ok',
        'error',
        'code',
        'message',
        'detail',
        'details',
        'schema_ready',
        'required_migration',
      };
      safeValue = <String, dynamic>{};
      for (final entry in body.entries) {
        final key = entry.key.toString();
        if (allowedKeys.contains(key.toLowerCase())) {
          (safeValue as Map<String, dynamic>)[key] = _redactValue(entry.value);
        }
      }
    } else if (body is! String) {
      safeValue = body.toString();
    } else {
      safeValue = _safeText(body, maxLength: 1600);
    }

    if (safeValue is String) return _safeText(safeValue, maxLength: 1600);
    try {
      return _safeText(jsonEncode(safeValue), maxLength: 1600);
    } catch (_) {
      return _safeText(safeValue.toString(), maxLength: 1600);
    }
  }

  static dynamic _redactValue(dynamic value) {
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = entry.key.toString();
        if (_isSensitiveKey(key)) continue;
        result[key] = _redactValue(entry.value);
      }
      return result;
    }
    if (value is List) {
      return value.map(_redactValue).toList(growable: false);
    }
    if (value is String) return _safeText(value, maxLength: 700);
    return value;
  }

  static bool _isSensitiveKey(String key) {
    return RegExp(
      r'(csrf|token|password|authorization|cookie|session|secret)',
      caseSensitive: false,
    ).hasMatch(key);
  }

  static String _safeText(String value, {required int maxLength}) {
    var safe = value.replaceAll(
      RegExp(r'Bearer\s+[^\s,;]+', caseSensitive: false),
      'Bearer [REDACTED]',
    );
    safe = safe.replaceAllMapped(
      RegExp(
        r'((?:csrf(?:[_-]?token)?|access[_-]?token|refresh[_-]?token|password|authorization|cookie|session[_-]?id|secret)\s*[:=]\s*)(?:Bearer\s+)?[^\s&,;]+',
        caseSensitive: false,
      ),
      (match) => '${match.group(1) ?? ''}[REDACTED]',
    );
    if (safe.length > maxLength) {
      safe = '${safe.substring(0, maxLength)}… [truncated]';
    }
    return safe;
  }
}
