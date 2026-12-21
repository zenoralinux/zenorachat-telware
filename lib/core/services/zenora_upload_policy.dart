import 'dart:async';
import 'dart:collection';
import 'dart:io';

/// Shared client-side policy for the server's four active upload-session slots.
///
/// Keeping one slot free gives recovery room for a session created by a
/// previous app process or another client using the same account.
class ZenoraUploadScheduler {
  ZenoraUploadScheduler({this.maxConcurrentUploads = 3})
      : assert(maxConcurrentUploads > 0);

  final int maxConcurrentUploads;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  int _activeUploads = 0;

  int get activeUploads => _activeUploads;
  int get waitingUploads => _waiters.length;

  Future<T> run<T>(Future<T> Function() task) async {
    await acquire();
    try {
      return await task();
    } finally {
      release();
    }
  }

  Future<void> acquire() async {
    if (_activeUploads < maxConcurrentUploads) {
      _activeUploads++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.addLast(waiter);
    await waiter.future;
  }

  void release() {
    if (_activeUploads <= 0) {
      throw StateError('No Zenora upload slot is currently held.');
    }
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
      return;
    }
    _activeUploads--;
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
      }
    }

    final fallbackSeconds = 1 << retryIndex.clamp(0, 4).toInt();
    final seconds = (requestedSeconds ?? fallbackSeconds).clamp(1, 30).toInt();
    return Duration(seconds: seconds);
  }
}
