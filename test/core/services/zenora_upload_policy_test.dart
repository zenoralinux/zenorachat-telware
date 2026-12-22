import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_upload_policy.dart';

void main() {
  group('ZenoraUploadLimitPolicy', () {
    test('uses the API absolute maximum only as a local safety ceiling', () {
      expect(
        ZenoraUploadLimitPolicy.maxSingleFileBytes,
        1024 * 1024 * 1024,
      );
      expect(
        ZenoraUploadLimitPolicy.maxAlbumBytes,
        1024 * 1024 * 1024,
      );
    });

    test('shows the administrator file limit returned by the API', () {
      expect(
        ZenoraUploadLimitPolicy.messageForApiError({
          'error': 'TOO_LARGE',
          'max_bytes': 20 * 1024 * 1024,
        }),
        'This file exceeds the administrator-set upload limit of 20 MB.',
      );
    });

    test('shows the administrator album limit returned by the API', () {
      expect(
        ZenoraUploadLimitPolicy.messageForApiError({
          'error': 'ALBUM_TOO_LARGE',
          'max_bytes': 75 * 1024 * 1024,
        }),
        'The selected album exceeds the administrator-set album limit of 75 MB.',
      );
    });

    test('handles limit errors without a max_bytes field', () {
      expect(
        ZenoraUploadLimitPolicy.messageForApiError({'error': 'TOO_LARGE'}),
        'This file exceeds the upload limit set by the administrator.',
      );
    });

    test('does not classify unrelated upload errors as size limits', () {
      expect(
        ZenoraUploadLimitPolicy.messageForApiError({
          'error': 'UPLOAD_SESSIONS_LIMIT',
        }),
        isNull,
      );
    });
  });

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


  test('default limits are owned by the local Telware scheduler', () {
    final scheduler = ZenoraUploadScheduler();
    expect(
      scheduler.maxConcurrentUploads,
      ZenoraUploadScheduler.defaultMaxConcurrentUploads,
    );
    expect(
      scheduler.maxReservedBytes,
      ZenoraUploadScheduler.defaultMaxReservedBytes,
    );
    expect(scheduler.maxConcurrentUploads, 3);
    expect(scheduler.maxReservedBytes, 768 * 1024 * 1024);
  });

  test('scheduler respects its local reserved byte budget', () async {
    final scheduler = ZenoraUploadScheduler(
      maxConcurrentUploads: 3,
      maxReservedBytes: 800,
    );
    final releaseFirst = Completer<void>();
    final firstStarted = Completer<void>();
    final releaseSecond = Completer<void>();
    final secondStarted = Completer<void>();

    final first = scheduler.run(() async {
      firstStarted.complete();
      await releaseFirst.future;
    }, reservedBytes: 600);
    await firstStarted.future;

    final second = scheduler.run(() async {
      secondStarted.complete();
      await releaseSecond.future;
    }, reservedBytes: 600);

    await Future<void>.delayed(Duration.zero);
    expect(scheduler.activeUploads, 1);
    expect(scheduler.waitingUploads, 1);
    expect(scheduler.reservedBytes, 600);
    expect(secondStarted.isCompleted, isFalse);

    releaseFirst.complete();
    await first;
    await secondStarted.future;
    expect(scheduler.activeUploads, 1);
    expect(scheduler.reservedBytes, 600);

    releaseSecond.complete();
    await second;
    expect(scheduler.activeUploads, 0);
    expect(scheduler.waitingUploads, 0);
    expect(scheduler.reservedBytes, 0);
  });

  test('a single oversized reservation is allowed only when it runs alone', () async {
    final scheduler = ZenoraUploadScheduler(
      maxConcurrentUploads: 2,
      maxReservedBytes: 800,
    );
    final releaseLarge = Completer<void>();
    final largeStarted = Completer<void>();
    final releaseSmall = Completer<void>();
    final smallStarted = Completer<void>();

    final large = scheduler.run(() async {
      largeStarted.complete();
      await releaseLarge.future;
    }, reservedBytes: 900);
    await largeStarted.future;

    final small = scheduler.run(() async {
      smallStarted.complete();
      await releaseSmall.future;
    }, reservedBytes: 100);

    await Future<void>.delayed(Duration.zero);
    expect(scheduler.activeUploads, 1);
    expect(scheduler.reservedBytes, 900);
    expect(smallStarted.isCompleted, isFalse);

    releaseLarge.complete();
    await large;
    await smallStarted.future;
    expect(scheduler.reservedBytes, 100);

    releaseSmall.complete();
    await small;
    expect(scheduler.reservedBytes, 0);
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
