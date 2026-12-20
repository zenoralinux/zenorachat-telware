import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:hive/hive.dart';

enum ZenoraUploadState {
  queued,
  preparing,
  uploading,
  finalizing,
  completed,
  failed,
  cancelled,
  interrupted,
}

class ZenoraUploadTransferRecord {
  const ZenoraUploadTransferRecord({
    required this.operationId,
    required this.roomId,
    required this.mediaKind,
    required this.filePath,
    required this.fileName,
    required this.totalBytes,
    required this.uploadedBytes,
    required this.state,
    required this.attempts,
    required this.createdAt,
    required this.updatedAt,
    this.clientMessageId = '',
    this.uploadToken,
    this.error,
  });

  final String operationId;
  final String clientMessageId;
  final int roomId;
  final String mediaKind;
  final String filePath;
  final String fileName;
  final int totalBytes;
  final int uploadedBytes;
  final ZenoraUploadState state;
  final int attempts;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? uploadToken;
  final String? error;

  double get progress => totalBytes <= 0
      ? 0
      : (uploadedBytes / totalBytes).clamp(0, 1).toDouble();

  bool get isTerminal => const {
        ZenoraUploadState.completed,
        ZenoraUploadState.failed,
        ZenoraUploadState.cancelled,
      }.contains(state);

  Map<String, dynamic> toMap() => <String, dynamic>{
        'operationId': operationId,
        'clientMessageId': clientMessageId,
        'roomId': roomId,
        'mediaKind': mediaKind,
        'filePath': filePath,
        'fileName': fileName,
        'totalBytes': totalBytes,
        'uploadedBytes': uploadedBytes,
        'state': state.name,
        'attempts': attempts,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'uploadToken': uploadToken,
        'error': error,
      };

  factory ZenoraUploadTransferRecord.fromMap(Map<dynamic, dynamic> map) {
    final stateName = (map['state'] ?? '').toString();
    final state = ZenoraUploadState.values.firstWhere(
      (value) => value.name == stateName,
      orElse: () => ZenoraUploadState.interrupted,
    );
    DateTime readDate(dynamic value) =>
        DateTime.tryParse((value ?? '').toString())?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return ZenoraUploadTransferRecord(
      operationId: (map['operationId'] ?? '').toString(),
      clientMessageId: (map['clientMessageId'] ?? '').toString(),
      roomId: (map['roomId'] as num?)?.toInt() ?? 0,
      mediaKind: (map['mediaKind'] ?? '').toString(),
      filePath: (map['filePath'] ?? '').toString(),
      fileName: (map['fileName'] ?? '').toString(),
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      uploadedBytes: (map['uploadedBytes'] as num?)?.toInt() ?? 0,
      state: state,
      attempts: (map['attempts'] as num?)?.toInt() ?? 0,
      createdAt: readDate(map['createdAt']),
      updatedAt: readDate(map['updatedAt']),
      uploadToken: (map['uploadToken'] ?? '').toString().isEmpty
          ? null
          : map['uploadToken'].toString(),
      error: (map['error'] ?? '').toString().isEmpty
          ? null
          : map['error'].toString(),
    );
  }

  ZenoraUploadTransferRecord copyWith({
    int? uploadedBytes,
    int? totalBytes,
    ZenoraUploadState? state,
    int? attempts,
    String? uploadToken,
    String? error,
    bool clearUploadToken = false,
    bool clearError = false,
    DateTime? updatedAt,
  }) {
    return ZenoraUploadTransferRecord(
      operationId: operationId,
      clientMessageId: clientMessageId,
      roomId: roomId,
      mediaKind: mediaKind,
      filePath: filePath,
      fileName: fileName,
      totalBytes: totalBytes ?? this.totalBytes,
      uploadedBytes: uploadedBytes ?? this.uploadedBytes,
      state: state ?? this.state,
      attempts: attempts ?? this.attempts,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now().toUtc(),
      uploadToken: clearUploadToken ? null : (uploadToken ?? this.uploadToken),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class ZenoraUploadTransferHooks {
  const ZenoraUploadTransferHooks({
    required this.cancelToken,
    required this.onProgress,
    required this.onSessionCreated,
    required this.onFinalizing,
  });

  final CancelToken cancelToken;
  final void Function(int sentBytes, int totalBytes) onProgress;
  final Future<void> Function(String token) onSessionCreated;
  final void Function() onFinalizing;
}

class ZenoraUploadCancelledException implements Exception {
  const ZenoraUploadCancelledException(this.operationId);

  final String operationId;

  @override
  String toString() => 'Upload cancelled: $operationId';
}

typedef ZenoraUploadOperation<T> =
    Future<T> Function(ZenoraUploadTransferHooks hooks);

typedef ZenoraUploadResultCheck<T> = bool Function(T result);
typedef ZenoraUploadResultError<T> = String? Function(T result);

class ZenoraMediaUploadManager {
  ZenoraMediaUploadManager._(
    this._box, {
    this.maxConcurrentUploads = 2,
  });

  ZenoraMediaUploadManager.withBox(
    this._box, {
    int maxConcurrentUploads = 2,
  }) : maxConcurrentUploads = maxConcurrentUploads.clamp(1, 4).toInt();

  // Lazy initialization ensures main() opens the Hive box before first access.
  static final ZenoraMediaUploadManager instance =
      ZenoraMediaUploadManager._(Hive.box<Map>('zenora-upload-transfers'));

  final Box<Map> _box;
  final int maxConcurrentUploads;
  final Queue<_ZenoraQueuedTransfer> _queue = Queue<_ZenoraQueuedTransfer>();
  final Map<String, ZenoraUploadTransferRecord> _records =
      <String, ZenoraUploadTransferRecord>{};
  final Set<String> _automaticRecoveryClaims = <String>{};
  final Map<String, Future<dynamic>> _inFlight = <String, Future<dynamic>>{};
  final Map<String, CancelToken> _cancelTokens = <String, CancelToken>{};
  final StreamController<ZenoraUploadTransferRecord> _events =
      StreamController<ZenoraUploadTransferRecord>.broadcast(sync: true);

  Future<void> _persistTail = Future<void>.value();
  bool _initialized = false;
  bool _disposed = false;
  int _activeCount = 0;

  Stream<ZenoraUploadTransferRecord> get events => _events.stream;

  List<ZenoraUploadTransferRecord> get records {
    final values = _records.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List<ZenoraUploadTransferRecord>.unmodifiable(values);
  }

  ZenoraUploadTransferRecord? recordFor(String operationId) =>
      _records[operationId];

  /// Claims one automatic retry for a transfer interrupted by process restart.
  /// User-cancelled and ordinary failed transfers remain manual-retry only.
  bool claimAutomaticRecovery(String operationId) {
    final id = operationId.trim();
    if (id.isEmpty) return false;
    final record = _records[id];
    if (record == null ||
        record.state != ZenoraUploadState.interrupted ||
        record.error != 'APP_RESTARTED') {
      return false;
    }
    return _automaticRecoveryClaims.add(id);
  }

  Future<void> initialize() async {
    if (_initialized) return;
    if (_disposed) throw StateError('Zenora upload manager has been disposed.');

    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      try {
        var record = ZenoraUploadTransferRecord.fromMap(raw);
        if (record.operationId.isEmpty) continue;
        if ({
          ZenoraUploadState.queued,
          ZenoraUploadState.preparing,
          ZenoraUploadState.uploading,
          ZenoraUploadState.finalizing,
        }.contains(record.state)) {
          record = record.copyWith(
            state: ZenoraUploadState.interrupted,
            error: 'APP_RESTARTED',
            updatedAt: DateTime.now().toUtc(),
          );
          await _persist(record);
        } else {
          _records[record.operationId] = record;
          _emit(record);
        }
      } catch (_) {
        // Ignore an invalid legacy row without making startup fail.
      }
    }
    _initialized = true;
  }

  /// Queues a media send, persists each state transition and limits concurrent
  /// transfers. Reusing an operation ID shares the in-flight Future; after a
  /// restart, calling execute again safely retries with the same message key.
  Future<T> execute<T>({
    required String operationId,
    required String clientMessageId,
    required int roomId,
    required String mediaKind,
    required String filePath,
    required String fileName,
    required int totalBytes,
    required ZenoraUploadOperation<T> operation,
    required ZenoraUploadResultCheck<T> isSuccess,
    required ZenoraUploadResultCheck<T> isRetryable,
    ZenoraUploadResultError<T>? errorMessage,
    Future<void> Function(String token)? cleanupStaleSession,
    int maxAttempts = 3,
  }) async {
    await initialize();
    if (operationId.trim().isEmpty ||
        clientMessageId.trim().isEmpty ||
        roomId <= 0 ||
        filePath.trim().isEmpty ||
        totalBytes <= 0) {
      throw ArgumentError('Invalid Zenora upload operation metadata.');
    }

    final existing = _inFlight[operationId];
    if (existing != null) return (await existing) as T;

    final now = DateTime.now().toUtc();
    final previous = _records[operationId];
    final record = ZenoraUploadTransferRecord(
      operationId: operationId,
      clientMessageId: clientMessageId,
      roomId: roomId,
      mediaKind: mediaKind,
      filePath: filePath,
      fileName: fileName,
      totalBytes: totalBytes,
      uploadedBytes: 0,
      state: ZenoraUploadState.queued,
      attempts: previous?.attempts ?? 0,
      createdAt: previous?.createdAt ?? now,
      updatedAt: now,
      uploadToken: previous?.uploadToken,
    );

    final completer = Completer<T>();
    final cancelToken = CancelToken();
    _inFlight[operationId] = completer.future;
    _cancelTokens[operationId] = cancelToken;

    try {
      await _persist(record);
      _queue.add(_ZenoraQueuedTransfer(
        operationId: operationId,
        cancelToken: cancelToken,
        run: () async {
          try {
            final result = await _executeQueued<T>(
              initialRecord: record,
              cancelToken: cancelToken,
              operation: operation,
              isSuccess: isSuccess,
              isRetryable: isRetryable,
              errorMessage: errorMessage,
              cleanupStaleSession: cleanupStaleSession,
              maxAttempts: maxAttempts.clamp(1, 5).toInt(),
            );
            if (!completer.isCompleted) completer.complete(result);
          } catch (error, stackTrace) {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          }
        },
      ));
      _pump();
    } catch (error, stackTrace) {
      _inFlight.remove(operationId);
      _cancelTokens.remove(operationId);
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    }

    try {
      return await completer.future;
    } finally {
      _inFlight.remove(operationId);
      _cancelTokens.remove(operationId);
    }
  }

  Future<T> _executeQueued<T>({
    required ZenoraUploadTransferRecord initialRecord,
    required CancelToken cancelToken,
    required ZenoraUploadOperation<T> operation,
    required ZenoraUploadResultCheck<T> isSuccess,
    required ZenoraUploadResultCheck<T> isRetryable,
    required ZenoraUploadResultError<T>? errorMessage,
    required Future<void> Function(String token)? cleanupStaleSession,
    required int maxAttempts,
  }) async {
    var record = _records[initialRecord.operationId] ?? initialRecord;
    if (cancelToken.isCancelled) {
      await _markCancelled(record);
      throw ZenoraUploadCancelledException(record.operationId);
    }

    final staleToken = (record.uploadToken ?? '').trim();
    if (staleToken.isNotEmpty && cleanupStaleSession != null) {
      try {
        await cleanupStaleSession(staleToken);
      } catch (_) {
        // A stale temporary session must not block a fresh idempotent retry.
      }
    }

    record = record.copyWith(
      state: ZenoraUploadState.preparing,
      uploadedBytes: 0,
      attempts: 0,
      clearUploadToken: true,
      clearError: true,
    );
    await _persist(record);

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (cancelToken.isCancelled) {
        await _markCancelled(record);
        throw ZenoraUploadCancelledException(record.operationId);
      }

      record = record.copyWith(
        state: ZenoraUploadState.preparing,
        attempts: attempt,
        uploadedBytes: 0,
        clearUploadToken: true,
        clearError: true,
      );
      await _persist(record);

      final hooks = ZenoraUploadTransferHooks(
        cancelToken: cancelToken,
        onProgress: (sent, total) {
          _handleProgress(record, sent, total);
        },
        onSessionCreated: (token) async {
          record = record.copyWith(
            state: ZenoraUploadState.uploading,
            uploadToken: token,
            clearError: true,
          );
          await _persist(record);
        },
        onFinalizing: () {
          record = record.copyWith(
            state: ZenoraUploadState.finalizing,
            uploadedBytes: record.totalBytes,
          );
          unawaited(_persist(record));
        },
      );

      try {
        final result = await operation(hooks);
        if (isSuccess(result)) {
          record = record.copyWith(
            state: ZenoraUploadState.completed,
            uploadedBytes: record.totalBytes,
            clearUploadToken: true,
            clearError: true,
          );
          await _persist(record);
          return result;
        }

        final failure = errorMessage?.call(result) ?? 'UPLOAD_FAILED';
        if (attempt < maxAttempts && isRetryable(result) && !cancelToken.isCancelled) {
          record = record.copyWith(
            state: ZenoraUploadState.queued,
            uploadedBytes: 0,
            clearUploadToken: true,
            error: failure,
          );
          await _persist(record);
          await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
          continue;
        }

        if (cancelToken.isCancelled) {
          await _markCancelled(record);
          throw ZenoraUploadCancelledException(record.operationId);
        }

        record = record.copyWith(
          state: ZenoraUploadState.failed,
          clearUploadToken: true,
          error: failure,
        );
        await _persist(record);
        return result;
      } on ZenoraUploadCancelledException {
        rethrow;
      } catch (error) {
        if (cancelToken.isCancelled || _isCancelledError(error)) {
          await _markCancelled(record);
          throw ZenoraUploadCancelledException(record.operationId);
        }
        final retryableError = _isTransientException(error);
        if (attempt < maxAttempts && retryableError) {
          record = record.copyWith(
            state: ZenoraUploadState.queued,
            uploadedBytes: 0,
            clearUploadToken: true,
            error: error.toString(),
          );
          await _persist(record);
          await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
          continue;
        }
        record = record.copyWith(
          state: ZenoraUploadState.failed,
          clearUploadToken: true,
          error: error.toString(),
        );
        await _persist(record);
        rethrow;
      }
    }

    record = record.copyWith(
      state: ZenoraUploadState.failed,
      clearUploadToken: true,
      error: 'UPLOAD_RETRY_LIMIT_REACHED',
    );
    await _persist(record);
    throw StateError('Zenora upload retry limit reached.');
  }

  void _handleProgress(
    ZenoraUploadTransferRecord current,
    int sentBytes,
    int totalBytes,
  ) {
    final previous = _records[current.operationId] ?? current;
    final safeTotal = totalBytes > 0 ? totalBytes : previous.totalBytes;
    final safeSent = sentBytes.clamp(0, safeTotal).toInt();
    final next = previous.copyWith(
      state: previous.state == ZenoraUploadState.finalizing
          ? ZenoraUploadState.finalizing
          : ZenoraUploadState.uploading,
      totalBytes: safeTotal,
      uploadedBytes: safeSent,
      clearError: true,
    );
    _records[next.operationId] = next;
    _emit(next);

    final oldPercent = previous.totalBytes <= 0
        ? -1
        : ((previous.uploadedBytes * 100) ~/ previous.totalBytes);
    final newPercent = safeTotal <= 0 ? -1 : ((safeSent * 100) ~/ safeTotal);
    if (oldPercent != newPercent || safeSent == safeTotal) {
      _enqueuePersist(next);
    }
  }

  Future<void> cancel(String operationId) async {
    await initialize();
    final id = operationId.trim();
    if (id.isEmpty) return;
    _cancelTokens[id]?.cancel('Cancelled by the user.');
    final current = _records[id];
    if (current != null && !_inFlight.containsKey(id)) {
      await _persist(current.copyWith(
        state: ZenoraUploadState.cancelled,
        clearUploadToken: true,
        error: 'CANCELLED',
      ));
    }
  }

  Future<void> flush() async {
    await _persistTail;
  }

  Future<void> _markCancelled(ZenoraUploadTransferRecord record) async {
    await _persist(record.copyWith(
      state: ZenoraUploadState.cancelled,
      clearUploadToken: true,
      error: 'CANCELLED',
    ));
  }

  bool _isCancelledError(Object error) =>
      error is DioException && error.type == DioExceptionType.cancel;

  bool _isTransientException(Object error) {
    if (error is! DioException) return false;
    final status = error.response?.statusCode;
    return status == null ||
        status == 408 ||
        status == 425 ||
        status == 429 ||
        (status >= 500 && status <= 599);
  }

  Future<void> _persist(ZenoraUploadTransferRecord record) async {
    _records[record.operationId] = record;
    _emit(record);
    _enqueuePersist(record);
    await _persistTail;
  }

  void _enqueuePersist(ZenoraUploadTransferRecord record) {
    _persistTail = _persistTail
        .catchError((_) {})
        .then((_) async {
          await _box.put(record.operationId, record.toMap());
        });
  }

  void _emit(ZenoraUploadTransferRecord record) {
    if (!_disposed && !_events.isClosed) _events.add(record);
  }

  void _pump() {
    while (!_disposed &&
        _activeCount < maxConcurrentUploads &&
        _queue.isNotEmpty) {
      final item = _queue.removeFirst();
      _activeCount++;
      unawaited(_runQueueItem(item));
    }
  }

  Future<void> _runQueueItem(_ZenoraQueuedTransfer item) async {
    try {
      await item.run();
    } finally {
      _activeCount = (_activeCount - 1).clamp(0, maxConcurrentUploads).toInt();
      _pump();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final token in _cancelTokens.values) {
      token.cancel('Upload manager disposed.');
    }
    await flush();
    await _events.close();
  }
}

class _ZenoraQueuedTransfer {
  const _ZenoraQueuedTransfer({
    required this.operationId,
    required this.cancelToken,
    required this.run,
  });

  final String operationId;
  final CancelToken cancelToken;
  final Future<void> Function() run;
}
