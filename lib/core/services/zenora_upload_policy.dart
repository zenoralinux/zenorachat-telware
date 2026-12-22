import 'dart:async';
import 'dart:collection';
import 'dart:io';

class _ZenoraUploadWaiter {
  _ZenoraUploadWaiter(this.reservedBytes);

  final int reservedBytes;
  final Completer<void> completer = Completer<void>();
}

/// App-local queue policy. Server-side limits are independent emergency
/// guardrails for shared staging storage and are not mirrored here.
class ZenoraUploadScheduler {
  static const int defaultMaxConcurrentUploads = 3;
  static const int defaultMaxReservedBytes = 768 * 1024 * 1024;

  ZenoraUploadScheduler({
    this.maxConcurrentUploads = defaultMaxConcurrentUploads,
    this.maxReservedBytes = defaultMaxReservedBytes,
  })  : assert(maxConcurrentUploads > 0),
        assert(maxReservedBytes > 0);

  final int maxConcurrentUploads;
  final int maxReservedBytes;
  final Queue<_ZenoraUploadWaiter> _waiters =
      Queue<_ZenoraUploadWaiter>();
  int _activeUploads = 0;
  int _reservedBytes = 0;

  int get activeUploads => _activeUploads;
  int get waitingUploads => _waiters.length;
  int get reservedBytes => _reservedBytes;

  bool _canAcquire(int requestedBytes) {
    if (_activeUploads >= maxConcurrentUploads) return false;
    // A single large file may exceed the local budget, but it runs alone.
    if (_activeUploads == 0) return true;
    return _reservedBytes + requestedBytes <= maxReservedBytes;
  }

  void _grant(int reservedBytes) {
    _activeUploads++;
    _reservedBytes += reservedBytes;
  }

  Future<T> run<T>(
    Future<T> Function() task, {
    int reservedBytes = 0,
  }) async {
    await acquire(reservedBytes: reservedBytes);
    try {
      return await task();
    } finally {
      release(reservedBytes: reservedBytes);
    }
  }

  Future<void> acquire({int reservedBytes = 0}) async {
    final weight = reservedBytes < 0 ? 0 : reservedBytes;
    if (_waiters.isEmpty && _canAcquire(weight)) {
      _grant(weight);
      return;
    }
    final waiter = _ZenoraUploadWaiter(weight);
    _waiters.addLast(waiter);
    await waiter.completer.future;
  }

  void release({int reservedBytes = 0}) {
    if (_activeUploads <= 0) {
      throw StateError('No Zenora upload slot is currently held.');
    }
    final weight = reservedBytes < 0 ? 0 : reservedBytes;
    if (weight > _reservedBytes) {
      throw StateError('Zenora upload reservation accounting became invalid.');
    }
    _activeUploads--;
    _reservedBytes -= weight;

    while (_waiters.isNotEmpty) {
      final next = _waiters.first;
      if (!_canAcquire(next.reservedBytes)) break;
      _waiters.removeFirst();
      _grant(next.reservedBytes);
      next.completer.complete();
    }
  }
}

/// Bounded Retry-After handling for HTTP 429 responses.
class ZenoraUploadRetryPolicy {
  const ZenoraUploadRetryPolicy._();

  static Duration retryDelay(
    int retryIndex, {
    String? retryAfter,
    DateTime? now,
  }) {
    final raw = (retryAfter ?? '').trim();
    int? requestedSeconds = int.tryParse(raw);
    if (requestedSeconds == null && raw.isNotEmpty) {
      try {
        final retryAt = HttpDate.parse(raw).toUtc();
        requestedSeconds = retryAt
            .difference((now ?? DateTime.now()).toUtc())
            .inSeconds;
      } on FormatException {
        // Fall back to exponential backoff for malformed headers.
      } on HttpException {
        // HttpDate.parse reports malformed HTTP dates as HttpException.
      }
    }

    final fallbackSeconds = 1 << retryIndex.clamp(0, 4).toInt();
    final seconds = (requestedSeconds ?? fallbackSeconds).clamp(1, 30).toInt();
    return Duration(seconds: seconds);
  }
}


/// Local safety ceilings match the API's absolute 1 GiB application maximum.
/// They are not the administrator's active limits: the authenticated API
/// validates each file/album before it accepts the first upload chunk.
class ZenoraUploadLimitPolicy {
  const ZenoraUploadLimitPolicy._();

  static const int maxSingleFileBytes = 1024 * 1024 * 1024;
  static const int maxAlbumBytes = 1024 * 1024 * 1024;

  /// Turns the API's authoritative 413 payload into an actionable UI message.
  /// A null result means the response is unrelated to upload-size policy.
  static String? messageForApiError(Map<String, dynamic> payload) {
    final code = (payload['error'] ?? payload['code'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    final rawBytes = payload['max_bytes'];
    final maxBytes = rawBytes is int
        ? rawBytes
        : int.tryParse((rawBytes ?? '').toString());
    final limit = maxBytes != null && maxBytes > 0
        ? formatLimitBytes(maxBytes)
        : null;

    switch (code) {
      case 'TOO_LARGE':
        return limit == null
            ? 'This file exceeds the upload limit set by the administrator.'
            : 'This file exceeds the administrator-set upload limit of $limit.';
      case 'ALBUM_TOO_LARGE':
        return limit == null
            ? 'The selected album exceeds the upload limit set by the administrator.'
            : 'The selected album exceeds the administrator-set album limit of $limit.';
      case 'REQUEST_TOO_LARGE':
        return 'The upload request exceeds the server request-size limit. Please reduce the selected media or contact the administrator.';
      default:
        return null;
    }
  }

  static String formatLimitBytes(int bytes) {
    final mib = bytes / (1024 * 1024);
    return mib % 1 == 0
        ? '${mib.toStringAsFixed(0)} MB'
        : '${mib.toStringAsFixed(1)} MB';
  }
}
