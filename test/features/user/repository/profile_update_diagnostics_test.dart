import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/user/repository/profile_update_diagnostics.dart';

void main() {
  group('ZenoraProfileUpdateDiagnostics', () {
    test('includes HTTP details but strips query parameters and secrets', () {
      final options = RequestOptions(
        baseUrl: 'https://example.test/api/',
        path: 'profile_update.php',
        queryParameters: const <String, dynamic>{'csrf': 'private-csrf-token'},
      );
      final response = Response<dynamic>(
        requestOptions: options,
        statusCode: 500,
        headers: Headers.fromMap(const <String, List<String>>{
          'content-type': <String>['application/json'],
        }),
        data: <String, dynamic>{
          'ok': false,
          'error': 'PROFILE_PHOTO_SYNC_FAILED',
          'message': 'Gallery sync failed',
          'csrf_token': 'do-not-show-this',
        },
      );

      final report = ZenoraProfileUpdateDiagnostics.fromResponse(response);

      expect(report, contains('HTTP status: 500'));
      expect(report, contains('PROFILE_PHOTO_SYNC_FAILED'));
      expect(report, contains('Gallery sync failed'));
      expect(report, isNot(contains('private-csrf-token')));
      expect(report, isNot(contains('do-not-show-this')));
      expect(report, isNot(contains('?csrf=')));
    });

    test('shows transport errors without requiring a response body', () {
      final error = DioException(
        requestOptions: RequestOptions(
          baseUrl: 'https://example.test/api/',
          path: 'profile_update.php',
        ),
        type: DioExceptionType.connectionTimeout,
        message: 'Connection timed out',
      );

      final report = ZenoraProfileUpdateDiagnostics.fromDio(error);

      expect(report, contains('HTTP status: no response'));
      expect(report, contains('Dio error type: connectionTimeout'));
      expect(report, contains('Transport message: Connection timed out'));
    });

    test('redacts token-like values from plain-text PHP output', () {
      final error = DioException(
        requestOptions: RequestOptions(
          baseUrl: 'https://example.test/api/',
          path: 'profile_update.php',
        ),
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: RequestOptions(
            baseUrl: 'https://example.test/api/',
            path: 'profile_update.php',
          ),
          statusCode: 500,
          data: 'PHP fatal: csrf=private-value Authorization: Bearer abc123',
        ),
      );

      final report = ZenoraProfileUpdateDiagnostics.fromDio(error);

      expect(report, contains('PHP fatal'));
      expect(report, contains('csrf=[REDACTED]'));
      expect(report, contains('Authorization: [REDACTED]'));
      expect(report, isNot(contains('private-value')));
      expect(report, isNot(contains('abc123')));
    });
  });
}
