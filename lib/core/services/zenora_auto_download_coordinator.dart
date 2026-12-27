import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';

class _PendingZenoraAutoDownload {
  _PendingZenoraAutoDownload({
    required this.identity,
    required this.accountScope,
    required this.url,
    required this.cacheKey,
    required this.fileName,
    required this.mediaType,
    required this.chatType,
    required this.sizeBytes,
    this.onDownloaded,
    this.failures = 0,
    DateTime? nextAttemptAt,
    this.lastBlockedReason,
  }) : nextAttemptAt =
            nextAttemptAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  final String identity;
  final String accountScope;
  final String url;
  final String cacheKey;
  final String fileName;
  final String mediaType;
  final String chatType;
  int sizeBytes;
  void Function(String path)? onDownloaded;
  int failures;
  DateTime nextAttemptAt;
  String? lastBlockedReason;
  bool policyCancelled = false;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'identity': identity,
        'accountScope': accountScope,
        'url': url,
        'cacheKey': cacheKey,
        'fileName': fileName,
        'mediaType': mediaType,
        'chatType': chatType,
        'sizeBytes': sizeBytes,
        'failures': failures,
        'nextAttemptAt': nextAttemptAt.millisecondsSinceEpoch,
        'lastBlockedReason': lastBlockedReason,
      };
}

class _ZenoraAutoDownloadLifecycleObserver extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ZenoraAutoDownloadCoordinator.refreshPending();
    }
  }
}

/// Persistent account-scoped automatic media queue. Every automatic transfer
/// uses the same scheduler as manual downloads, while manual requests remain
/// independent of the automatic-download policy.
class ZenoraAutoDownloadCoordinator {
  ZenoraAutoDownloadCoordinator._();

  static const EventChannel _connectivityEvents =
      EventChannel('zenora/data_storage/connectivity');
  static const String _queueBoxName = 'zenora-auto-download-queue';
  static const int _maxParallelDownloads = 3;

  static final Map<String, _PendingZenoraAutoDownload> _pending =
      <String, _PendingZenoraAutoDownload>{};
  static final Set<String> _inFlight = <String>{};
  static final _ZenoraAutoDownloadLifecycleObserver _lifecycleObserver =
      _ZenoraAutoDownloadLifecycleObserver();

  static StreamSubscription<dynamic>? _networkSubscription;
  static StreamSubscription<void>? _settingsSubscription;
  static Timer? _retryTimer;
  static Timer? _networkReconnectTimer;
  static Box<Map>? _queueBox;
  static Future<void>? _initializing;
  static Future<void> _queueWriteTail = Future<void>.value();
  static bool _initialized = false;
  static bool _watching = false;
  static bool _draining = false;
  static bool _drainRequested = false;

  static String _owner(_PendingZenoraAutoDownload item) =>
      'auto-download:' + item.identity;

  static Future<void> initialize() async {
    if (_initialized) return;
    final ongoing = _initializing;
    if (ongoing != null) return ongoing;
    final future = _initializeInternal();
    _initializing = future;
    try {
      await future;
    } finally {
      _initializing = null;
    }
  }

  static Future<void> _initializeInternal() async {
    try {
      if (Hive.isBoxOpen(_queueBoxName)) {
        _queueBox = Hive.box<Map>(_queueBoxName);
      } else {
        _queueBox = await Hive.openBox<Map>(_queueBoxName);
      }
      await _restorePersistedQueue();
    } catch (error) {
      // Preview contexts and widget tests may not have initialized Hive. The
      // in-memory queue still works there; normal app startup opens Hive first.
      debugPrint('Zenora auto-download persistence unavailable: $error');
    }
    _ensureWatching();
    _initialized = true;
    unawaited(_drain());
  }

  static void _ensureWatching() {
    if (_watching) return;
    _watching = true;
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    _settingsSubscription =
        ZenoraDataStorageManager.instance.settingsChanges.listen((_) {
      _onPolicyChanged();
    });
    _listenForNetworkChanges();
  }

  static void _listenForNetworkChanges() {
    _networkSubscription?.cancel();
    _networkSubscription =
        _connectivityEvents.receiveBroadcastStream().listen(
      (dynamic event) {
        final manager = ZenoraDataStorageManager.instance;
        if (event is Map) {
          manager.updateNetworkState(
            event.map((key, value) => MapEntry(key.toString(), value)),
          );
        } else {
          manager.invalidateNetworkStateCache();
        }
        _onPolicyChanged();
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Zenora auto-download network listener: $error');
        ZenoraDataStorageManager.instance.invalidateNetworkStateCache();
        _networkReconnectTimer?.cancel();
        _networkReconnectTimer = Timer(
          const Duration(seconds: 5),
          _listenForNetworkChanges,
        );
      },
      onDone: () {
        _networkSubscription = null;
        _networkReconnectTimer?.cancel();
        _networkReconnectTimer = Timer(
          const Duration(seconds: 5),
          _listenForNetworkChanges,
        );
      },
    );
  }

  static void _onPolicyChanged() {
    for (final item in List<_PendingZenoraAutoDownload>.from(_pending.values)) {
      if (_inFlight.contains(item.identity)) {
        unawaited(_revalidateDuringTransfer(item));
      }
    }
    unawaited(_drain());
  }

  static Future<Box<Map>?> _openQueueBox() async {
    if (_queueBox != null && _queueBox!.isOpen) return _queueBox;
    try {
      if (Hive.isBoxOpen(_queueBoxName)) {
        _queueBox = Hive.box<Map>(_queueBoxName);
      } else {
        _queueBox = await Hive.openBox<Map>(_queueBoxName);
      }
      return _queueBox;
    } catch (error) {
      debugPrint('Zenora auto-download queue store unavailable: $error');
      return null;
    }
  }

  static Future<void> _restorePersistedQueue() async {
    final box = await _openQueueBox();
    if (box == null) return;
    for (final raw in box.values) {
      if (raw is! Map) continue;
      final value = raw.map(
        (key, item) => MapEntry(key.toString(), item),
      );
      final identity = (value['identity'] ?? '').toString();
      final accountScope = (value['accountScope'] ?? '').toString();
      final url = (value['url'] ?? '').toString();
      final cacheKey = (value['cacheKey'] ?? '').toString();
      if (identity.isEmpty ||
          accountScope.isEmpty ||
          url.isEmpty ||
          cacheKey.isEmpty) {
        continue;
      }
      final nextMillis =
          int.tryParse((value['nextAttemptAt'] ?? 0).toString()) ?? 0;
      _pending[identity] = _PendingZenoraAutoDownload(
        identity: identity,
        accountScope: accountScope,
        url: url,
        cacheKey: cacheKey,
        fileName: (value['fileName'] ?? 'media').toString(),
        mediaType: (value['mediaType'] ?? 'photos').toString(),
        chatType: (value['chatType'] ?? 'unknown').toString(),
        sizeBytes: int.tryParse((value['sizeBytes'] ?? 0).toString()) ?? 0,
        failures: int.tryParse((value['failures'] ?? 0).toString()) ?? 0,
        nextAttemptAt: DateTime.fromMillisecondsSinceEpoch(nextMillis),
        lastBlockedReason: value['lastBlockedReason']?.toString(),
      );
    }
  }

  static Future<void> _persistQueue() {
    final previous = _queueWriteTail;
    final gate = Completer<void>();
    _queueWriteTail = gate.future;
    return () async {
      try {
        await previous;
        final box = await _openQueueBox();
        if (box == null) return;
        await box.clear();
        for (final item in _pending.values) {
          await box.put(item.identity, item.toMap());
        }
      } catch (error) {
        debugPrint('Zenora automatic-download queue persistence failed: $error');
      } finally {
        if (!gate.isCompleted) gate.complete();
      }
    }();
  }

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
    await initialize();
    final normalizedUrl = url.trim();
    if (normalizedUrl.isEmpty) return;

    final client = ZenoraApiClient.instance;
    final scope = await client.offlineCacheScope();
    final identity = zenoraScopedTransferKey(
      accountScope: scope,
      cacheKey: cacheKey,
      url: normalizedUrl,
    );

    final suppliedPath = (existingPath ?? '').trim();
    if (suppliedPath.isNotEmpty) {
      final file = File(suppliedPath);
      if (await file.exists() && await file.length() > 0) {
        _pending.remove(identity);
        await _persistQueue();
        onDownloaded(suppliedPath);
        return;
      }
    }

    // Disk state is authoritative. If Storage Usage evicted the file, the
    // previous request is eligible to be scheduled again.
    try {
      final cached = await client.cachedProtectedMediaPath(
        url: normalizedUrl,
        cacheKey: cacheKey,
        fileName: fileName,
      );
      if (cached != null) {
        _pending.remove(identity);
        await _persistQueue();
        onDownloaded(cached);
        return;
      }
    } catch (error) {
      debugPrint('Zenora auto-download cache lookup failed: $error');
    }

    final existing = _pending[identity];
    if (existing != null) {
      existing.onDownloaded = onDownloaded;
      if (sizeBytes > existing.sizeBytes) existing.sizeBytes = sizeBytes;
      existing.lastBlockedReason = null;
    } else {
      _pending[identity] = _PendingZenoraAutoDownload(
        identity: identity,
        accountScope: scope,
        url: normalizedUrl,
        cacheKey: cacheKey,
        fileName: fileName,
        mediaType: mediaType,
        chatType: chatType,
        sizeBytes: sizeBytes,
        onDownloaded: onDownloaded,
      );
    }
    await _persistQueue();
    unawaited(_drain());
  }

  static Future<void> refreshPending() async {
    await initialize();
    ZenoraDataStorageManager.instance.invalidateNetworkStateCache();
    unawaited(_drain());
  }

  /// Retain the previous account's requests on disk but stop their network
  /// ownership before the API session is cleared.
  static Future<void> pauseForAccountChange() async {
    await initialize();
    final scope = await ZenoraApiClient.instance.offlineCacheScope();
    for (final item in List<_PendingZenoraAutoDownload>.from(_pending.values)) {
      if (item.accountScope != scope || !_inFlight.contains(item.identity)) {
        continue;
      }
      item.lastBlockedReason = 'account_paused';
      item.policyCancelled = true;
      ZenoraMediaTransferManager.instance.cancel(
        item.cacheKey,
        owner: _owner(item),
        reason: 'Account session changed.',
      );
    }
    await _persistQueue();
  }

  static Future<void> _drain() async {
    if (!_initialized) return;
    if (_draining) {
      _drainRequested = true;
      return;
    }
    _draining = true;
    try {
      final manager = ZenoraDataStorageManager.instance;
      await manager.getNetworkState();
      final currentScope = await ZenoraApiClient.instance.offlineCacheScope();

      while (_inFlight.length < _maxParallelDownloads) {
        final now = DateTime.now();
        final eligible = <_PendingZenoraAutoDownload>[];
        var policyStateChanged = false;
        for (final item
            in List<_PendingZenoraAutoDownload>.from(_pending.values)) {
          if (eligible.length + _inFlight.length >= _maxParallelDownloads) break;
          if (item.accountScope != currentScope ||
              _inFlight.contains(item.identity) ||
              item.nextAttemptAt.isAfter(now)) {
            continue;
          }
          final reason = await manager.autoDownloadBlockReason(
            mediaType: item.mediaType,
            chatType: item.chatType,
            sizeBytes: item.sizeBytes,
          );
          if (item.lastBlockedReason != reason) {
            item.lastBlockedReason = reason;
            policyStateChanged = true;
            debugPrint(
              'Zenora auto-download queued ${item.mediaType} '
              '${item.cacheKey}: ${reason ?? 'eligible'}',
            );
          }
          if (reason == null) eligible.add(item);
        }
        // Persist policy-blocked states too. They survive process death and
        // make it possible to distinguish "not scheduled" from "waiting".
        if (policyStateChanged) await _persistQueue();
        if (eligible.isEmpty) break;
        await _persistQueue();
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
        !identical(_pending[item.identity], item)) {
      return;
    }
    _inFlight.add(item.identity);
    item.policyCancelled = false;
    final manager = ZenoraDataStorageManager.instance;
    final owner = _owner(item);
    try {
      final currentScope = await ZenoraApiClient.instance.offlineCacheScope();
      if (currentScope != item.accountScope) {
        item.lastBlockedReason = 'account_paused';
        return;
      }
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
        final file = File(cached);
        final actualSize = await file.exists() ? await file.length() : 0;
        final finalReason = await manager.autoDownloadBlockReason(
          mediaType: item.mediaType,
          chatType: item.chatType,
          sizeBytes: actualSize,
        );
        if (finalReason != null) {
          item.lastBlockedReason = finalReason;
          return;
        }
        await manager.saveDownloadedMediaIfEnabled(
          cached,
          mediaType: item.mediaType,
          chatType: item.chatType,
          sizeBytes: actualSize,
        );
        _complete(item, cached);
        return;
      }

      // Re-read both account and policy after the asynchronous disk-cache
      // lookup. A settings/network change during that lookup must not allow a
      // newly-started transfer to slip past the cancellation listener.
      final scopeBeforeTransfer =
          await ZenoraApiClient.instance.offlineCacheScope();
      if (scopeBeforeTransfer != item.accountScope) {
        item.lastBlockedReason = 'account_paused';
        item.policyCancelled = true;
        return;
      }
      final preflightReason = await manager.autoDownloadBlockReason(
        mediaType: item.mediaType,
        chatType: item.chatType,
        sizeBytes: item.sizeBytes,
      );
      item.lastBlockedReason = preflightReason;
      if (preflightReason != null) return;
      item.policyCancelled = false;

      final downloaded = await ZenoraMediaTransferManager.instance.download(
        url: item.url,
        fileName: item.fileName,
        cacheKey: item.cacheKey,
        owner: owner,
        sizeBytes: item.sizeBytes,
        onProgress: (received, total) {
          final observedSize = total > 0 ? total : received;
          if (observedSize > 0) item.sizeBytes = observedSize;
          unawaited(_revalidateDuringTransfer(item));
        },
      );

      final scopeAfterTransfer =
          await ZenoraApiClient.instance.offlineCacheScope();
      if (scopeAfterTransfer != item.accountScope) {
        item.lastBlockedReason = 'account_paused';
        return;
      }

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
      if (finalReason != null) {
        item.lastBlockedReason = finalReason;
        final hasManualOwner =
            ZenoraMediaTransferManager.instance.hasOwnerOtherThan(
          item.cacheKey,
          owner,
        );
        // If policy changed after the final bytes arrived, discard a
        // file owned only by the automatic queue. A concurrent explicit
        // request is user intent and must retain the shared cached file.
        if (!hasManualOwner) {
          try {
            await file.delete();
          } catch (_) {}
        }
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
      final cancelled =
          error is DioException && error.type == DioExceptionType.cancel;
      if (item.policyCancelled ||
          item.lastBlockedReason != null ||
          cancelled) {
        item.failures = 0;
        item.nextAttemptAt = DateTime.fromMillisecondsSinceEpoch(0);
      } else {
        item.failures += 1;
        final exponent = item.failures.clamp(1, 6).toInt();
        final seconds = (1 << exponent).clamp(2, 60).toInt();
        item.nextAttemptAt = DateTime.now().add(Duration(seconds: seconds));
        debugPrint(
          'Zenora auto-download failed (' + item.mediaType + '): ' +
              error.toString() + '\n' + stackTrace.toString(),
        );
      }
      await _persistQueue();
    } finally {
      _inFlight.remove(item.identity);
      await _persistQueue();
    }
  }

  static Future<void> _revalidateDuringTransfer(
    _PendingZenoraAutoDownload item,
  ) async {
    if (!_inFlight.contains(item.identity)) return;
    try {
      final scope = await ZenoraApiClient.instance.offlineCacheScope();
      final reason = scope != item.accountScope
          ? 'account_paused'
          : await ZenoraDataStorageManager.instance.autoDownloadBlockReason(
              mediaType: item.mediaType,
              chatType: item.chatType,
              sizeBytes: item.sizeBytes,
            );
      item.lastBlockedReason = reason;
      if (reason != null && !item.policyCancelled) {
        item.policyCancelled = true;
        ZenoraMediaTransferManager.instance.cancel(
          item.cacheKey,
          owner: _owner(item),
          reason: 'Automatic-download policy changed: ' + reason,
        );
        await _persistQueue();
      }
    } catch (error) {
      debugPrint('Zenora auto-download policy recheck failed: $error');
    }
  }

  static void _complete(
    _PendingZenoraAutoDownload item,
    String path,
  ) {
    _pending.remove(item.identity);
    final callback = item.onDownloaded;
    if (callback != null) {
      try {
        callback(path);
      } catch (error, stackTrace) {
        debugPrint('Zenora auto-download completion callback failed: '
            '$error\n$stackTrace');
      }
    }
    unawaited(_persistQueue());
  }

  static void _armRetryTimer() {
    _retryTimer?.cancel();
    DateTime? nextRetry;
    final now = DateTime.now();
    for (final item in _pending.values) {
      if (item.failures > 0) {
        if (nextRetry == null || item.nextAttemptAt.isBefore(nextRetry)) {
          nextRetry = item.nextAttemptAt;
        }
        continue;
      }

      // Connectivity callbacks are the primary wake-up signal. This bounded
      // fallback handles OEMs/VPN clients that fail to emit an EventChannel
      // update after switching networks, so a valid pending item cannot sleep
      // forever on a stale "unknown" network snapshot.
      if ((item.lastBlockedReason ?? '').startsWith('network_unavailable:')) {
        final fallbackRetry = now.add(const Duration(seconds: 20));
        if (nextRetry == null || fallbackRetry.isBefore(nextRetry)) {
          nextRetry = fallbackRetry;
        }
      }
    }
    if (nextRetry == null) return;
    final delay = nextRetry.difference(DateTime.now());
    _retryTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () {
        ZenoraDataStorageManager.instance.invalidateNetworkStateCache();
        unawaited(_drain());
      },
    );
  }

  /// Stops listeners and detaches automatic owners while retaining the queue.
  static Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    _retryTimer?.cancel();
    _networkReconnectTimer?.cancel();
    await _networkSubscription?.cancel();
    await _settingsSubscription?.cancel();
    _networkSubscription = null;
    _settingsSubscription = null;
    for (final item in _pending.values) {
      if (_inFlight.contains(item.identity)) {
        item.policyCancelled = true;
        item.lastBlockedReason = 'service_disposed';
        ZenoraMediaTransferManager.instance.cancel(
          item.cacheKey,
          owner: _owner(item),
          reason: 'Automatic-download service disposed.',
        );
      }
    }
    await _persistQueue();
    _watching = false;
    _initialized = false;
    _draining = false;
    _drainRequested = false;
  }
}
