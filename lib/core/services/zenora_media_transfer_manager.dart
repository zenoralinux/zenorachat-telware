import 'dart:async';

import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';

typedef ZenoraMediaProgress = void Function(int received, int total);

class _ZenoraActiveTransfer {
  _ZenoraActiveTransfer({
    required this.operationKey,
    required this.accountScope,
    required this.url,
    required this.fileName,
    required this.cacheKey,
    required this.sizeBytes,
    required String owner,
  }) : token = CancelToken() {
    owners.add(owner);
  }

  final String operationKey;
  final String accountScope;
  final String url;
  final String fileName;
  final String cacheKey;
  final int sizeBytes;
  final CancelToken token;
  final Completer<String> completer = Completer<String>();
  final Set<String> owners = <String>{};
  final Set<ZenoraMediaProgress> listeners = <ZenoraMediaProgress>{};
  bool started = false;

  Future<String> get future => completer.future;
}

/// One transfer scheduler for automatic and explicit media downloads.
/// Policy cancellation removes only that policy owner's interest; a manual
/// download sharing the same file is allowed to finish.
class ZenoraMediaTransferManager {
  ZenoraMediaTransferManager._();

  static final ZenoraMediaTransferManager instance =
      ZenoraMediaTransferManager._();

  static const int _maxParallelDownloads = 3;
  static const int _largeFileBytes = 20 * 1024 * 1024;

  final Map<String, _ZenoraActiveTransfer> _active =
      <String, _ZenoraActiveTransfer>{};
  final List<_ZenoraActiveTransfer> _waiting =
      <_ZenoraActiveTransfer>[];
  int _running = 0;
  bool _runningLargeFile = false;

  bool isDownloading(String cacheKey) =>
      _active.values.any((transfer) => transfer.cacheKey == cacheKey);

  bool hasOwnerOtherThan(String cacheKey, String owner) =>
      _active.values.any(
        (transfer) =>
            transfer.cacheKey == cacheKey &&
            transfer.owners.any((value) => value != owner),
      );

  bool cancel(
    String cacheKey, {
    String owner = 'manual',
    String reason = 'User cancelled media transfer.',
  }) {
    final matches = _active.values
        .where((transfer) =>
            transfer.cacheKey == cacheKey && transfer.owners.contains(owner))
        .toList(growable: false);
    var cancelled = false;
    for (final transfer in matches) {
      transfer.owners.remove(owner);
      cancelled = true;
      if (transfer.owners.isEmpty) _cancelTransfer(transfer, reason);
    }
    return cancelled;
  }

  bool cancelOwner(
    String owner, {
    String? accountScope,
    String reason = 'Transfer owner detached.',
  }) {
    final matches = _active.values
        .where((transfer) =>
            transfer.owners.contains(owner) &&
            (accountScope == null || transfer.accountScope == accountScope))
        .toList(growable: false);
    var cancelled = false;
    for (final transfer in matches) {
      transfer.owners.remove(owner);
      cancelled = true;
      if (transfer.owners.isEmpty) _cancelTransfer(transfer, reason);
    }
    return cancelled;
  }

  void _cancelTransfer(_ZenoraActiveTransfer transfer, String reason) {
    if (transfer.started) {
      if (!transfer.token.isCancelled) transfer.token.cancel(reason);
      return;
    }
    _waiting.remove(transfer);
    if (identical(_active[transfer.operationKey], transfer)) {
      _active.remove(transfer.operationKey);
    }
    if (!transfer.completer.isCompleted) {
      transfer.completer.completeError(
        DioException(
          requestOptions: RequestOptions(path: transfer.url),
          type: DioExceptionType.cancel,
          message: reason,
        ),
      );
    }
    _pump();
  }

  Future<String> download({
    required String url,
    required String fileName,
    required String cacheKey,
    ZenoraMediaProgress? onProgress,
    String owner = 'manual',
    int sizeBytes = 0,
  }) async {
    final normalizedUrl = url.trim();
    if (normalizedUrl.isEmpty) {
      throw ArgumentError.value(url, 'url', 'A media URL is required.');
    }
    final accountScope =
        await ZenoraApiClient.instance.offlineCacheScope();
    final operationKey = zenoraScopedTransferKey(
      accountScope: accountScope,
      cacheKey: cacheKey,
      url: normalizedUrl,
    );
    final existing = _active[operationKey];
    if (existing != null) {
      existing.owners.add(owner);
      if (onProgress != null) existing.listeners.add(onProgress);
      return existing.future;
    }

    final transfer = _ZenoraActiveTransfer(
      operationKey: operationKey,
      accountScope: accountScope,
      url: normalizedUrl,
      fileName: fileName,
      cacheKey: cacheKey,
      sizeBytes: sizeBytes,
      owner: owner,
    );
    if (onProgress != null) transfer.listeners.add(onProgress);
    _active[operationKey] = transfer;
    _waiting.add(transfer);
    _pump();
    return transfer.future;
  }

  void _pump() {
    while (_running < _maxParallelDownloads && _waiting.isNotEmpty) {
      if (_runningLargeFile) return;
      final next = _waiting.first;
      final isLarge = next.sizeBytes > _largeFileBytes;
      // Files above 20 MiB run alone, like Telegram's large-file lane.
      if (isLarge && _running > 0) return;

      _waiting.removeAt(0);
      if (next.owners.isEmpty || next.token.isCancelled) {
        _cancelTransfer(next, 'Transfer has no active owner.');
        continue;
      }

      next.started = true;
      _running++;
      if (isLarge) _runningLargeFile = true;
      unawaited(_execute(next, isLarge: isLarge));
      if (isLarge) return;
    }
  }

  Future<void> _execute(
    _ZenoraActiveTransfer transfer, {
    required bool isLarge,
  }) async {
    try {
      final path = await ZenoraApiClient.instance.downloadProtectedMedia(
        url: transfer.url,
        fileName: transfer.fileName,
        cacheKey: transfer.cacheKey,
        cancelToken: transfer.token,
        onReceiveProgress: (received, total) {
          for (final listener
              in List<ZenoraMediaProgress>.from(transfer.listeners)) {
            try {
              listener(received, total);
            } catch (_) {}
          }
        },
      );
      await ZenoraDataStorageManager.instance.enforceGlobalCacheLimit(
        keepPath: path,
      );
      if (!transfer.completer.isCompleted) {
        transfer.completer.complete(path);
      }
    } catch (error, stackTrace) {
      if (!transfer.completer.isCompleted) {
        transfer.completer.completeError(error, stackTrace);
      }
    } finally {
      if (identical(_active[transfer.operationKey], transfer)) {
        _active.remove(transfer.operationKey);
      }
      transfer.listeners.clear();
      transfer.owners.clear();
      _running = (_running - 1).clamp(0, _maxParallelDownloads);
      if (isLarge) _runningLargeFile = false;
      _pump();
    }
  }
}
