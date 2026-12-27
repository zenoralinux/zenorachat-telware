import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';

/// Account-scoped GIF library and Tenor search backed by the existing Zenora API.
/// Metadata pages are kept on disk so the picker can reopen without network.
class GifRepository {
  final ZenoraApiClient _client;

  GifRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  Future<File> _cacheFile(String key) async {
    final scope = await _client.offlineCacheScope();
    final support = await getApplicationSupportDirectory();
    final directory = Directory('${support.path}/zenora-offline/gifs');
    await directory.create(recursive: true);
    return File('${directory.path}/${key}_$scope.json');
  }

  Future<Map<String, dynamic>?> _readCache(String key) async {
    try {
      final file = await _cacheFile(key);
      if (!await file.exists() || await file.length() <= 0) return null;
      try { await file.setLastModified(DateTime.now()); } catch (_) {}
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    } catch (error) {
      debugPrint('GIF offline index read failed: $error');
      return null;
    }
  }

  Future<void> _writeCache(String key, Map<String, dynamic> payload) async {
    try {
      final file = await _cacheFile(key);
      final temporary = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
      );
      await temporary.writeAsString(jsonEncode(payload), flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
      await pruneZenoraDiskCache(
        directory: file.parent,
        maxBytes: 64 * 1024 * 1024,
        keepPath: file.path,
      );
      await ZenoraDataStorageManager.instance.enforceGlobalCacheLimit(keepPath: file.path);
    } catch (error) {
      debugPrint('GIF offline index write failed: $error');
    }
  }

  GifItem _resolve(GifItem item) {
    final publicUrl = _client.resolvePublicUrl(item.url);
    final protectedUrl = item.downloadUrl.trim().isNotEmpty
        ? item.downloadUrl
        : _client.mediaDownloadUrlFromPublicUrl(publicUrl);
    return item.copyWith(
      url: publicUrl,
      previewUrl: _client.resolvePublicUrl(item.previewUrl),
      downloadUrl: protectedUrl,
    );
  }

  List<GifItem> _parseSaved(Map<String, dynamic> payload) {
    final raw = payload['saved'];
    if (raw is! List) {
      throw const ZenoraApiException('GIF_LIBRARY_RESPONSE_INVALID', 502);
    }
    return raw
        .whereType<Map>()
        .map((item) => GifItem.fromSavedMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ))
        .where((item) => item.uploadId > 0 && item.url.isNotEmpty)
        .map(_resolve)
        .toList(growable: false);
  }

  Future<List<GifItem>> loadSavedGifs() async {
    Map<String, dynamic> payload;
    try {
      payload = await _client.fetchSavedGifs();
      if (payload['ok'] == true && payload['saved'] is List) {
        await _writeCache('saved-library', payload);
      }
    } catch (error) {
      final cached = await _readCache('saved-library');
      if (cached == null) rethrow;
      debugPrint('Using offline saved GIF library: $error');
      payload = cached;
    }
    return _parseSaved(payload);
  }

  Future<GifSearchPage> searchGifs({
    String query = '',
    String? cursor,
    int limit = 24,
  }) async {
    final normalizedQuery = query.trim();
    final normalizedCursor = (cursor ?? '').trim();
    final normalizedLimit = limit.clamp(1, 40).toInt();
    final key = zenoraOfflineSearchCacheKey(
      namespace: 'search',
      identity: '$normalizedQuery|$normalizedCursor|$normalizedLimit',
    );

    Map<String, dynamic> payload;
    try {
      payload = await _client.searchGifs(
        query: normalizedQuery,
        cursor: normalizedCursor,
        limit: normalizedLimit,
      );
      if (payload['ok'] == true && payload['gifs'] is List) {
        await _writeCache(key, payload);
      }
    } catch (error) {
      final cached = await _readCache(key);
      if (cached == null) rethrow;
      debugPrint('Using offline GIF search page: $error');
      payload = cached;
    }

    final raw = payload['gifs'];
    if (raw is! List) {
      throw const ZenoraApiException('GIF_SEARCH_RESPONSE_INVALID', 502);
    }
    final gifs = raw
        .whereType<Map>()
        .map((item) => GifItem.fromSearchMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ))
        .where((item) => item.tenorId.isNotEmpty && item.url.isNotEmpty)
        .toList(growable: false);
    return GifSearchPage(
      gifs: gifs.map(_resolve).toList(growable: false),
      next: (payload['next'] ?? '').toString(),
    );
  }

  Future<GifItem> importGif(String tenorId) async {
    final payload = await _client.importTenorGif(tenorId: tenorId);
    final imported = GifItem.fromImportedMap(payload);
    if (imported.uploadId <= 0 || imported.url.isEmpty) {
      throw const ZenoraApiException('GIF_IMPORT_RESPONSE_INVALID', 502);
    }
    return _resolve(imported);
  }

  Future<void> saveGif(int uploadId) async {
    await _client.saveGifToLibrary(uploadId);
    // Refresh the durable index after a confirmed server mutation.
    try {
      await loadSavedGifs();
    } catch (_) {}
  }

  Future<void> removeSavedGif(int uploadId) async {
    await _client.removeGifFromLibrary(uploadId);
    final cached = await _readCache('saved-library');
    if (cached == null || cached['saved'] is! List) return;
    cached['saved'] = (cached['saved'] as List).where((item) {
      if (item is! Map) return false;
      final rawId = item['upload_id'] ?? item['id'];
      return int.tryParse((rawId ?? '').toString()) != uploadId;
    }).toList(growable: false);
    await _writeCache('saved-library', cached);
  }
}
