import 'dart:math' as math;

/// Retry policy for message operations that can be replayed with the same
/// clientMessageId. Permanent validation/permission failures are never retried.
class ZenoraOutboxRetryPolicy {
  const ZenoraOutboxRetryPolicy._();

  static bool shouldRetry(int? statusCode) {
    if (statusCode == null) return true;
    return statusCode == 401 ||
        statusCode == 408 ||
        statusCode == 425 ||
        statusCode == 429 ||
        (statusCode >= 500 && statusCode <= 599);
  }

  static Duration delayForAttempt({
    required int attempt,
    int? statusCode,
  }) {
    if (statusCode == 429) return const Duration(seconds: 30);
    if (statusCode == 401) return const Duration(seconds: 5);
    final safeAttempt = attempt.clamp(1, 9);
    final seconds = math.pow(2, safeAttempt - 1).toInt().clamp(1, 300).toInt();
    return Duration(seconds: seconds);
  }
}
