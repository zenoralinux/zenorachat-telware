import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_outbox_retry_policy.dart';

void main() {
  group('ZenoraOutboxRetryPolicy', () {
    test('retries network, throttling, authentication and server failures', () {
      expect(ZenoraOutboxRetryPolicy.shouldRetry(null), isTrue);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(401), isTrue);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(408), isTrue);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(425), isTrue);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(429), isTrue);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(500), isTrue);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(503), isTrue);
    });

    test('does not retry permanent client errors', () {
      expect(ZenoraOutboxRetryPolicy.shouldRetry(400), isFalse);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(403), isFalse);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(404), isFalse);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(413), isFalse);
      expect(ZenoraOutboxRetryPolicy.shouldRetry(422), isFalse);
    });

    test('uses exponential backoff and honors rate-limit delay', () {
      expect(
        ZenoraOutboxRetryPolicy.delayForAttempt(attempt: 1),
        const Duration(seconds: 1),
      );
      expect(
        ZenoraOutboxRetryPolicy.delayForAttempt(attempt: 2),
        const Duration(seconds: 2),
      );
      expect(
        ZenoraOutboxRetryPolicy.delayForAttempt(attempt: 3),
        const Duration(seconds: 4),
      );
      expect(
        ZenoraOutboxRetryPolicy.delayForAttempt(attempt: 12),
        const Duration(seconds: 256),
      );
      expect(
        ZenoraOutboxRetryPolicy.delayForAttempt(attempt: 10, statusCode: 429),
        const Duration(seconds: 30),
      );
    });
  });
}
