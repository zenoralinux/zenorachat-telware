import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/core/services/zenora_upload_manager.dart';

void main() {
  late Directory hiveDirectory;
  late Box<Map> box;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('zenora-upload-manager-');
    Hive.init(hiveDirectory.path);
    box = await Hive.openBox<Map>('zenora-upload-transfers-test');
  });

  tearDownAll(() async {
    await box.close();
    await Hive.close();
    if (await hiveDirectory.exists()) {
      await hiveDirectory.delete(recursive: true);
    }
  });

  setUp(() async {
    await box.clear();
  });

  ZenoraMediaUploadManager createManager({int workers = 2}) =>
      ZenoraMediaUploadManager.withBox(box, maxConcurrentUploads: workers);

  Future<int> runSimple(
    ZenoraMediaUploadManager manager, {
    required String id,
    required Future<int> Function(ZenoraUploadTransferHooks hooks) operation,
    bool Function(int value)? success,
    bool Function(int value)? retryable,
    Future<void> Function(String token)? cleanup,
  }) {
    return manager.execute<int>(
      operationId: id,
      clientMessageId: 'client-$id',
      roomId: 42,
      mediaKind: 'photo',
      filePath: '/tmp/$id.jpg',
      fileName: '$id.jpg',
      totalBytes: 100,
      operation: operation,
      isSuccess: success ?? (value) => value == 1,
      isRetryable: retryable ?? (_) => false,
      errorMessage: (value) => value == 0 ? 'TEMPORARY_FAILURE' : null,
      cleanupStaleSession: cleanup,
      maxAttempts: 3,
    );
  }

  test('persists byte-accurate progress and completed state', () async {
    final manager = createManager();
    final result = await runSimple(
      manager,
      id: 'photo-progress-01',
      operation: (hooks) async {
        await hooks.onSessionCreated('session-progress-01');
        hooks.onProgress(37, 100);
        hooks.onProgress(100, 100);
        hooks.onFinalizing();
        return 1;
      },
    );

    expect(result, 1);
    final record = manager.recordFor('photo-progress-01');
    expect(record, isNotNull);
    expect(record!.state, ZenoraUploadState.completed);
    expect(record.uploadedBytes, 100);
    expect(record.totalBytes, 100);
    expect(record.progress, 1);
    expect(record.uploadToken, isNull);
    expect(record.attempts, 1);

    final persisted = box.get('photo-progress-01');
    expect(persisted, isNotNull);
    expect(persisted!['state'], ZenoraUploadState.completed.name);
    expect(persisted['uploadedBytes'], 100);
  });

  test('retries transient results and reuses the same operation identity', () async {
    final manager = createManager();
    var attempts = 0;
    final result = await runSimple(
      manager,
      id: 'photo-retry-01',
      retryable: (value) => value == 0,
      operation: (hooks) async {
        attempts++;
        await hooks.onSessionCreated('session-retry-$attempts');
        hooks.onProgress(attempts == 1 ? 25 : 100, 100);
        return attempts == 1 ? 0 : 1;
      },
    );

    expect(result, 1);
    expect(attempts, 2);
    expect(manager.recordFor('photo-retry-01')!.state,
        ZenoraUploadState.completed);
    expect(manager.recordFor('photo-retry-01')!.attempts, 2);
  });

  test('recovers interrupted sessions and cleans the old server token', () async {
    final now = DateTime.now().toUtc();
    await box.put(
      'interrupted-video-01',
      ZenoraUploadTransferRecord(
        operationId: 'interrupted-video-01',
        clientMessageId: 'client-interrupted-video-01',
        roomId: 42,
        mediaKind: 'video',
        filePath: '/tmp/interrupted.mp4',
        fileName: 'interrupted.mp4',
        totalBytes: 500,
        uploadedBytes: 240,
        state: ZenoraUploadState.uploading,
        attempts: 1,
        createdAt: now,
        updatedAt: now,
        uploadToken: 'stale-server-session-token',
      ).toMap(),
    );

    final manager = createManager();
    await manager.initialize();
    expect(manager.recordFor('interrupted-video-01')!.state,
        ZenoraUploadState.interrupted);

    var cleanedToken = '';
    final result = await runSimple(
      manager,
      id: 'interrupted-video-01',
      cleanup: (token) async {
        cleanedToken = token;
      },
      operation: (hooks) async {
        await hooks.onSessionCreated('fresh-server-session-token');
        hooks.onProgress(100, 100);
        return 1;
      },
    );

    expect(result, 1);
    expect(cleanedToken, 'stale-server-session-token');
    expect(manager.recordFor('interrupted-video-01')!.state,
        ZenoraUploadState.completed);
    expect(manager.recordFor('interrupted-video-01')!.uploadToken, isNull);
  });

  test('cancel stops an active operation and persists cancelled state', () async {
    final manager = createManager();
    final started = Completer<void>();
    final future = runSimple(
      manager,
      id: 'photo-cancel-01',
      operation: (hooks) async {
        await hooks.onSessionCreated('session-cancel-01');
        started.complete();
        final cancelError = await hooks.cancelToken.whenCancel;
        throw cancelError;
      },
    );

    await started.future;
    await manager.cancel('photo-cancel-01');
    await expectLater(future, throwsA(isA<ZenoraUploadCancelledException>()));

    expect(manager.recordFor('photo-cancel-01')!.state,
        ZenoraUploadState.cancelled);
    expect(manager.recordFor('photo-cancel-01')!.uploadToken, isNull);
  });

  test('worker queue respects configured concurrency', () async {
    final manager = createManager(workers: 1);
    var active = 0;
    var maximumActive = 0;

    Future<int> operation(String id) => runSimple(
          manager,
          id: id,
          operation: (hooks) async {
            active++;
            if (active > maximumActive) maximumActive = active;
            await Future<void>.delayed(const Duration(milliseconds: 25));
            active--;
            return 1;
          },
        );

    final results = await Future.wait(<Future<int>>[
      operation('queued-photo-01'),
      operation('queued-photo-02'),
      operation('queued-photo-03'),
    ]);

    expect(results, <int>[1, 1, 1]);
    expect(maximumActive, 1);
  });

  test('claims automatic recovery once for restart-interrupted uploads', () async {
    final now = DateTime.now().toUtc();
    await box.put(
      'restart-recovery-01',
      ZenoraUploadTransferRecord(
        operationId: 'restart-recovery-01',
        clientMessageId: 'client-restart-recovery-01',
        roomId: 42,
        mediaKind: 'photo',
        filePath: '/tmp/restart-recovery.jpg',
        fileName: 'restart-recovery.jpg',
        totalBytes: 100,
        uploadedBytes: 40,
        state: ZenoraUploadState.interrupted,
        attempts: 1,
        createdAt: now,
        updatedAt: now,
        error: 'APP_RESTARTED',
      ).toMap(),
    );

    final manager = createManager();
    await manager.initialize();

    expect(manager.claimAutomaticRecovery('restart-recovery-01'), isTrue);
    expect(manager.claimAutomaticRecovery('restart-recovery-01'), isFalse);
    expect(manager.claimAutomaticRecovery('missing-transfer'), isFalse);
  });

  test('does not automatically recover failed or user-cancelled uploads', () async {
    final now = DateTime.now().toUtc();
    for (final entry in <(String, ZenoraUploadState, String)>[
      ('failed-manual-01', ZenoraUploadState.failed, 'HTTP_500'),
      ('cancelled-manual-01', ZenoraUploadState.cancelled, 'CANCELLED'),
    ]) {
      await box.put(
        entry.$1,
        ZenoraUploadTransferRecord(
          operationId: entry.$1,
          clientMessageId: 'client-${entry.$1}',
          roomId: 42,
          mediaKind: 'video',
          filePath: '/tmp/${entry.$1}.mp4',
          fileName: '${entry.$1}.mp4',
          totalBytes: 100,
          uploadedBytes: 40,
          state: entry.$2,
          attempts: 1,
          createdAt: now,
          updatedAt: now,
          error: entry.$3,
        ).toMap(),
      );
    }

    final manager = createManager();
    await manager.initialize();

    expect(manager.claimAutomaticRecovery('failed-manual-01'), isFalse);
    expect(manager.claimAutomaticRecovery('cancelled-manual-01'), isFalse);
  });

  test('same in-flight operation ID is not executed twice', () async {
    final manager = createManager();
    final gate = Completer<void>();
    var operationCount = 0;

    Future<int> operation() => runSimple(
          manager,
          id: 'photo-dedupe-01',
          operation: (hooks) async {
            operationCount++;
            await gate.future;
            return 1;
          },
        );

    final first = operation();
    final second = operation();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    gate.complete();

    expect(await first, 1);
    expect(await second, 1);
    expect(operationCount, 1);
  });
}
