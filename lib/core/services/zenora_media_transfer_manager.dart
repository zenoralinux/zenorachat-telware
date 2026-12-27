import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';

typedef ZenoraMediaProgress = void Function(int received, int total);

class _ZenoraActiveTransfer {
  _ZenoraActiveTransfer(this.token, this.cacheKey);
  final CancelToken token;
  final String cacheKey;
  final Set<ZenoraMediaProgress> listeners = <ZenoraMediaProgress>{};
  late final Future<String> future;
}

class ZenoraMediaTransferManager {
  ZenoraMediaTransferManager._();

  static final ZenoraMediaTransferManager instance = ZenoraMediaTransferManager._();

  final Map<String, _ZenoraActiveTransfer> _active = <String, _ZenoraActiveTransfer>{};

  bool isDownloading(String cacheKey) =>
      _active.values.any((transfer) => transfer.cacheKey == cacheKey);

  bool cancel(String cacheKey) {
    // Existing widgets pass their logical message key. Cancel every matching
    // scoped operation; account+URL keys prevent those operations sharing data.
    final matches = _active.values
        .where((transfer) => transfer.cacheKey == cacheKey)
        .toList(growable: false);
    var cancelled = false;
    for (final transfer in matches) {
      if (transfer.token.isCancelled) continue;
      transfer.token.cancel('User cancelled media transfer');
      cancelled = true;
    }
    return cancelled;
  }

  Future<String> download({
    required String url,
    required String fileName,
    required String cacheKey,
    ZenoraMediaProgress? onProgress,
  }) async {
    final accountScope =
        await ZenoraApiClient.instance.offlineCacheScope();
    final operationKey = zenoraScopedTransferKey(
      accountScope: accountScope,
      cacheKey: cacheKey,
      url: url,
    );
    final existing = _active[operationKey];
    if (existing != null) {
      if (onProgress != null) existing.listeners.add(onProgress);
      return existing.future;
    }

    final transfer = _ZenoraActiveTransfer(CancelToken(), cacheKey);
    if (onProgress != null) transfer.listeners.add(onProgress);
    _active[operationKey] = transfer;
    final downloadFuture = ZenoraApiClient.instance.downloadProtectedMedia(
      url: url,
      fileName: fileName,
      cacheKey: cacheKey,
      cancelToken: transfer.token,
      onReceiveProgress: (received, total) {
        for (final listener in List<ZenoraMediaProgress>.from(transfer.listeners)) {
          try { listener(received, total); } catch (_) {}
        }
      },
    );
    transfer.future = downloadFuture.then((path) async {
      await ZenoraDataStorageManager.instance.enforceGlobalCacheLimit(
        keepPath: path,
      );
      return path;
    }).whenComplete(() {
      if (identical(_active[operationKey], transfer)) _active.remove(operationKey);
      transfer.listeners.clear();
    });
    return transfer.future;
  }
}
