import 'dart:async';
import 'dart:io';

import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';

/// Runs automatic media downloads only after the account's network/chat/media
/// policy approves them. Manual download controls intentionally bypass it.
class ZenoraAutoDownloadCoordinator {
  ZenoraAutoDownloadCoordinator._();

  static final Set<String> _inFlight = <String>{};
  static final Set<String> _completed = <String>{};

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
    if (_completed.contains(identity) || _inFlight.contains(identity)) return;
    _inFlight.add(identity);
    try {
      final manager = ZenoraDataStorageManager.instance;
      final allowed = await manager.shouldAutoDownload(
        mediaType: mediaType,
        chatType: chatType,
        sizeBytes: sizeBytes,
      );
      if (!allowed) return;

      final cached = await client.cachedProtectedMediaPath(
        url: normalizedUrl,
        cacheKey: cacheKey,
        fileName: fileName,
      );
      if (cached != null) {
        await ZenoraDataStorageManager.instance.saveDownloadedMediaIfEnabled(
          cached,
          mediaType: mediaType,
          chatType: chatType,
          sizeBytes: sizeBytes,
        );
        _completed.add(identity);
        onDownloaded(cached);
        return;
      }

      final downloaded = await ZenoraMediaTransferManager.instance.download(
        url: normalizedUrl,
        fileName: fileName,
        cacheKey: cacheKey,
        onProgress: (received, total) {
          // Re-evaluate the policy during long transfers. This stops an
          // automatic download after switching to a network that disallows it.
          unawaited(manager.shouldAutoDownload(
            mediaType: mediaType,
            chatType: chatType,
            sizeBytes: sizeBytes,
          ).then((stillAllowed) {
            if (!stillAllowed) {
              ZenoraMediaTransferManager.instance.cancel(cacheKey);
            }
          }));
        },
      );
      final file = File(downloaded);
      if (!await file.exists() || await file.length() <= 0) return;
      await ZenoraDataStorageManager.instance.saveDownloadedMediaIfEnabled(
        downloaded,
        mediaType: mediaType,
        chatType: chatType,
        sizeBytes: sizeBytes,
      );
      _completed.add(identity);
      onDownloaded(downloaded);
    } catch (_) {
      // A later rebuild/network change is allowed to retry an automatic miss.
    } finally {
      _inFlight.remove(identity);
    }
  }

}
