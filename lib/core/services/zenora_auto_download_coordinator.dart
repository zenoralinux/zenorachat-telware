import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';

class _PendingZenoraAutoDownload {
  _PendingZenoraAutoDownload({
    required this.identity,
    required this.url,
    required this.cacheKey,
    required this.fileName,
    required this.mediaType,
    required this.chatType,
    required this.sizeBytes,
    required this.onDownloaded,
  }) : nextAttemptAt = DateTime.fromMillisecondsSinceEpoch(0);

  final String identity;
  final String url;
  final String cacheKey;
  final String fileName;
  final String mediaType;
  final String chatType;
  int sizeBytes;
  void Function(String path) onDownloaded;
  int failures = 0;
  DateTime nextAttemptAt;
  String? lastBlockedReason;
}

class _ZenoraAutoDownloadLifecycleObserver extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ZenoraAutoDownloadCoordinator.refreshPending();
    }
  }
}

/// Account-scoped automatic media download queue.
///
/// Requests are retained while a network or user policy blocks them. Network
/// changes, app resume and Data/Storage setting changes re-evaluate the queue.
/// Explicit/manual downloads intentionally continue to bypass this policy.
class ZenoraAutoDownloadCoordinator {
  ZenoraAutoDownloadCoordinator._();

  static const EventChannel _connectivityEvents =
      EventChannel('zenora/data_storage/connectivity');
  static const int _maxParallelDownloads = 3;

  static final Set<String> _inFlight = <String>{};
  static final Set<String> _completed = <String>{};
  static final Map<String, _PendingZenoraAutoDownload> _pending =
      <String, _PendingZenoraAutoDownload>{};
  static final _ZenoraAutoDownloadLifecycleObserver _lifecycleObserver =
      _ZenoraAutoDownloadLifecycleObserver();

  static StreamSubscription<dynamic>? _networkSubscription;
  static StreamSubscription<void>? _settingsSubscription;
  static Timer? _retryTimer;
  static bool _watching = false;
  static bool _draining = false;
  static bool _drainRequested = false;

  static void _ensureWatching() {
    if (_watching) return;
    _watching = true;

    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    _settingsSubscription =
        ZenoraDataStorageManager.instance.settingsChanges.listen((_) {
      unawaited(_drain());
    });

    _networkSubscription = _connectivityEvents.receiveBroadcastStream().listen(
      (dynamic event) {
        final manager = ZenoraDataStorageManager.instance;
        if (event is Map) {
          manager.updateNetworkState(
            event.map((key, value) => MapEntry(key.toString(), value)),
          );
        } else {
          manager.invalidateNetworkStateCache();
        }

        for (final item in _pending.values) {
          if (_inFlight.contains(item.identity)) {
            unawaited(_revalidateDuringTransfer(item));
          }
        }
        unawaited(_drain());
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Zenora auto-download network listener: $error');
        ZenoraDataStorageManager.instance.invalidateNetworkStateCache();
      },
    );
  }

  /// Queues a media item. A policy denial is not terminal: the item remains
  /// pending until connectivity or settings permit it.
  static Future<void> schedule({
    required String url,
    required String cacheKey,
    required String fileName,
    required String mediaType,
    required String chatType,
    required int sizeBytes,
    required void Function(String path) onDownloaded,
    String? existingPath,
  }) async {
    _ensureWatching();

    final normalizedUrl = url.trim();
    if (normalizedUrl.isEmpty) return;

    final path = (existingPath ?? '').trim();
    if (path.isNotEmpty && await File(path).exists()) return;

    final client = ZenoraApiClient.instance;
    final scope = await client.offlineCacheScope();
    final identity = zenoraScopedTransferKey(
      accountScope: scope,
      cacheKey: cacheKey,
      url: normalizedUrl,
    );
    if (_completed.contains(identity)) return;

    final existing = _pending[identity];
    if (existing != null) {
      // Refresh the callback captured by the latest message-tile build.
      existing.onDownloaded = onDownloaded;
      if (sizeBytes > existing.sizeBytes) existing.sizeBytes = sizeBytes;
    } else {
      _pending[identity] = _PendingZenoraAutoDownload(
        identity: identity,
        url: normalizedUrl,
        cacheKey: cacheKey,
        fileName: fileName,
        mediaType: mediaType,
        chatType: chatType,
        sizeBytes: sizeBytes,
        onDownloaded: onDownloaded,
      );
    }
    unawaited(_drain());
  }

  /// Called after app resume. Also useful to re-evaluate retained items after
  /// the native connectivity stream temporarily becomes unavailable.
  static void refreshPending() {
    ZenoraDataStorageManager.instance.invalidateNetworkStateCache();
    unawaited(_drain());
  }

  static Future<void> _drain() async {
    if (_draining) {
      _drainRequested = true;
      return;
    }

    _draining = true;
    try {
      final manager = ZenoraDataStorageManager.instance;
      await manager.getNetworkState();

      while (true) {
        final now = DateTime.now();
        final eligible = <_PendingZenoraAutoDownload>[];

        for (final item in List<_PendingZenoraAutoDownload>.from(
          _pending.values,
        )) {
          if (eligible.length >= _maxParallelDownloads) break;
          if (_inFlight.contains(item.identity) ||
              item.nextAttemptAt.isAfter(now)) {
            continue;
          }

          final reason = await manager.autoDownloadBlockReason(
            mediaType: item.mediaType,
            chatType: item.chatType,
            sizeBytes: item.sizeBytes,
          );
          item.lastBlockedReason = reason;
          if (reason == null) eligible.add(item);
        }

        if (eligible.isEmpty) break;
        await Future.wait<void>(eligible.map(_attempt));
      }
    } catch (error, stackTrace) {
      debugPrint('Zenora auto-download queue failed: $error\n$stackTrace');
    } finally {
      _draining = false;
      _armRetryTimer();
      if (_drainRequested) {
        _drainRequested = false;
        unawaited(_drain());
      }
    }
  }

  static Future<void> _attempt(_PendingZenoraAutoDownload item) async {
    if (_inFlight.contains(item.identity) ||
        !_pending.containsKey(item.identity)) {
      return;
    }

    _inFlight.add(item.identity);
    final manager = ZenoraDataStorageManager.instance;
    try {
      final reason = await manager.autoDownloadBlockReason(
        mediaType: item.mediaType,
        chatType: item.chatType,
        sizeBytes: item.sizeBytes,
      );
      item.lastBlockedReason = reason;
      if (reason != null) return;

      final client = ZenoraApiClient.instance;
      final cached = await client.cachedProtectedMediaPath(
        url: item.url,
        cacheKey: item.cacheKey,
        fileName: item.fileName,
      );
      if (cached != null) {
        final cachedFile = File(cached);
        final actualSize =
            await cachedFile.exists() ? await cachedFile.length() : item.sizeBytes;
        await manager.saveDownloadedMediaIfEnabled(
          cached,
          mediaType: item.mediaType,
          chatType: item.chatType,
          sizeBytes: actualSize,
        );
        _complete(item, cached);
        return;
      }

      final downloaded = await ZenoraMediaTransferManager.instance.download(
        url: item.url,
        fileName: item.fileName,
        cacheKey: item.cacheKey,
        onProgress: (received, total) {
          // The server's Content-Length is authoritative when available.
          // Otherwise use cumulative received bytes so unknown-size files are
          // still checked against the configured cap during transfer.
          final observedSize = total > 0 ? total : received;
          if (observedSize > 0) item.sizeBytes = observedSize;
          unawaited(_revalidateDuringTransfer(item));
        },
      );

      final file = File(downloaded);
      if (!await file.exists()) {
        throw StateError('The downloaded media file does not exist.');
      }
      final actualSize = await file.length();
      if (actualSize <= 0) {
        throw StateError('The downloaded media file is empty.');
      }

      final finalReason = await manager.autoDownloadBlockReason(
        mediaType: item.mediaType,
        chatType: item.chatType,
        sizeBytes: actualSize,
      );
      if (finalReason != null && finalReason.startsWith('size_limit:')) {
        item.sizeBytes = actualSize;
        item.lastBlockedReason = finalReason;
        try {
          await file.delete();
        } catch (_) {}
        return;
      }

      await manager.saveDownloadedMediaIfEnabled(
        downloaded,
        mediaType: item.mediaType,
        chatType: item.chatType,
        sizeBytes: actualSize,
      );
      _complete(item, downloaded);
    } catch (error, stackTrace) {
      item.failures += 1;
      final exponent = item.failures.clamp(1, 6).toInt();
      final seconds = (1 << exponent).clamp(2, 60).toInt();
      item.nextAttemptAt = DateTime.now().add(Duration(seconds: seconds));
      debugPrint(
        'Zenora auto-download failed (${item.mediaType}, '
        '${item.lastBlockedReason ?? 'transfer_error'}): $error\n$stackTrace',
      );
    } finally {
      _inFlight.remove(item.identity);
    }
  }

  static Future<void> _revalidateDuringTransfer(
    _PendingZenoraAutoDownload item,
  ) async {
    if (!_inFlight.contains(item.identity)) return;
    try {
      final reason =
          await ZenoraDataStorageManager.instance.autoDownloadBlockReason(
        mediaType: item.mediaType,
        chatType: item.chatType,
        sizeBytes: item.sizeBytes,
      );
      item.lastBlockedReason = reason;
      if (reason != null) {
        ZenoraMediaTransferManager.instance.cancel(item.cacheKey);
      }
    } catch (error) {
      debugPrint('Zenora auto-download policy recheck failed: $error');
    }
  }

  static void _complete(
    _PendingZenoraAutoDownload item,
    String path,
  ) {
    _completed.add(item.identity);
    _pending.remove(item.identity);
    try {
      item.onDownloaded(path);
    } catch (error, stackTrace) {
      debugPrint('Zenora auto-download completion callback failed: '
          '$error\n$stackTrace');
    }
  }

  static void _armRetryTimer() {
    _retryTimer?.cancel();
    DateTime? nextRetry;
    for (final item in _pending.values) {
      if (item.failures == 0) continue;
      if (nextRetry == null || item.nextAttemptAt.isBefore(nextRetry)) {
        nextRetry = item.nextAttemptAt;
      }
    }
    if (nextRetry == null) return;

    final delay = nextRetry.difference(DateTime.now());
    _retryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () => unawaited(_drain()),
    );
  }
}

  /// Releases native and app-lifecycle listeners when the service is torn
  /// down in tests or during an explicit application shutdown.
  static Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    _retryTimer?.cancel();
    await _networkSubscription?.cancel();
    await _settingsSubscription?.cancel();
    _networkSubscription = null;
    _settingsSubscription = null;

    for (final item in _pending.values) {
      if (_inFlight.contains(item.identity)) {
        ZenoraMediaTransferManager.instance.cancel(item.cacheKey);
      }
    }
    _inFlight.clear();
    _pending.clear();
    _completed.clear();
    _watching = false;
    _draining = false;
    _drainRequested = false;
  }
}
