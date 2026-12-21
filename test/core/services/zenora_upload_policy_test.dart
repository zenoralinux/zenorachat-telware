import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_upload_policy.dart';

void main() {
  group('ZenoraUploadRetryPolicy', () {
    test('uses numeric Retry-After values', () {
      expect(
        ZenoraUploadRetryPolicy.retryDelay(0, retryAfter: '7'),
        const Duration(seconds: 7),
      );
    });

    test('parses HTTP-date Retry-After values', () {
      final now = DateTime.utc(2026, 12, 21, 12);
      final retryAt = now.add(const Duration(seconds: 9));
      expect(
        ZenoraUploadRetryPolicy.retryDelay(
          0,
          retryAfter: HttpDate.format(retryAt),
          now: now,
        ),
        const Duration(seconds: 9),
      );
    });

    test('uses bounded exponential fallback for missing or invalid headers', () {
      expect(
        ZenoraUploadRetryPolicy.retryDelay(0),
        const Duration(seconds: 1),
      );
      expect(
        ZenoraUploadRetryPolicy.retryDelay(2, retryAfter: 'invalid'),
        const Duration(seconds: 4),
      );
    });

    test('clamps server-provided delays to a safe range', () {
      expect(
        ZenoraUploadRetryPolicy.retryDelay(0, retryAfter: '0'),
        const Duration(seconds: 1),
      );
      expect(
        ZenoraUploadRetryPolicy.retryDelay(0, retryAfter: '999'),
        const Duration(seconds: 30),
      );
    });
  });

  test('scheduler never exceeds its concurrent upload limit', () async {
    final scheduler = ZenoraUploadScheduler(maxConcurrentUploads: 2);
    final release = Completer<void>();
    var active = 0;
    var peak = 0;

    Future<void> worker() {
      return scheduler.run(() async {
        active++;
        if (active > peak) peak = active;
        await release.future;
        active--;
      });
    }

    final tasks = <Future<void>>[worker(), worker(), worker(), worker()];
    await Future<void>.delayed(Duration.zero);
    expect(peak, 2);
    expect(scheduler.activeUploads, 2);
    expect(scheduler.waitingUploads, 2);

    release.complete();
    await Future.wait(tasks);
    expect(peak, 2);
    expect(scheduler.activeUploads, 0);
    expect(scheduler.waitingUploads, 0);
  });
}
