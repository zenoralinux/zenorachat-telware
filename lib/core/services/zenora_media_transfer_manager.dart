import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

typedef ZenoraMediaProgress = void Function(int received, int total);

class _ZenoraActiveTransfer {
  _ZenoraActiveTransfer(this.token);
  final CancelToken token;
  final Set<ZenoraMediaProgress> listeners = <ZenoraMediaProgress>{};
  late final Future<String> future;
  int receivedBytes = 0;
  int totalBytes = 0;
}

class ZenoraMediaTransferManager {
  ZenoraMediaTransferManager._();

  static final ZenoraMediaTransferManager instance = ZenoraMediaTransferManager._();

  final Map<String, _ZenoraActiveTransfer> _active = <String, _ZenoraActiveTransfer>{};
  final ValueNotifier<int> revisionNotifier = ValueNotifier<int>(0);

  bool isDownloading(String cacheKey) => _active.containsKey(cacheKey);

  double? progressFor(String cacheKey) {
    final transfer = _active[cacheKey];
    if (transfer == null || transfer.totalBytes <= 0) return null;
    return (transfer.receivedBytes / transfer.totalBytes)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  void _notifyChanged() => revisionNotifier.value++;

  bool cancel(String cacheKey) {
    final transfer = _active[cacheKey];
    if (transfer == null || transfer.token.isCancelled) return false;
    transfer.token.cancel('User cancelled media transfer');
    _notifyChanged();
    return true;
  }

  Future<String> download({
    required String url,
    required String fileName,
    required String cacheKey,
    ZenoraMediaProgress? onProgress,
  }) {
    final existing = _active[cacheKey];
    if (existing != null) {
      if (onProgress != null) existing.listeners.add(onProgress);
      return existing.future;
    }

    final transfer = _ZenoraActiveTransfer(CancelToken());
    if (onProgress != null) transfer.listeners.add(onProgress);
    _active[cacheKey] = transfer;
    _notifyChanged();
    transfer.future = ZenoraApiClient.instance.downloadProtectedMedia(
      url: url,
      fileName: fileName,
      cacheKey: cacheKey,
      cancelToken: transfer.token,
      onReceiveProgress: (received, total) {
        transfer.receivedBytes = received;
        transfer.totalBytes = total;
        _notifyChanged();
        for (final listener in List<ZenoraMediaProgress>.from(transfer.listeners)) {
          try { listener(received, total); } catch (_) {}
        }
      },
    ).whenComplete(() {
      if (identical(_active[cacheKey], transfer)) _active.remove(cacheKey);
      transfer.listeners.clear();
      _notifyChanged();
    });
    return transfer.future;
  }
}
