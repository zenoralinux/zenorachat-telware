import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';

/// Account-scoped GIF library and Tenor search backed by the existing Zenora API.
///
/// Saved GIF metadata is cached locally. The picker can paint the last successful
/// library immediately and then refresh it without blanking the visible grid.
class GifRepository {
  final ZenoraApiClient _client;

  GifRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  static const String _cacheBoxName = 'zenora-media-library-cache';

  static String _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  String get _cacheKey =>
      'saved-gifs:${_stableHash(_client.sessionToken.trim().isEmpty ? 'guest' : _client.sessionToken.trim())}';

  Future<Box<String>> _cacheBox() async {
    if (!Hive.isBoxOpen(_cacheBoxName)) {
      await Hive.openBox<String>(_cacheBoxName);
    }
    return Hive.box<String>(_cacheBoxName);
  }

  GifItem _resolve(GifItem item) {
    final publicUrl = _client.resolvePublicUrl(item.url);
    final protectedUrl = item.downloadUrl.trim().isNotEmpty
        ? item.downloadUrl
        : _client.mediaDownloadUrlFromPublicUrl(publicUrl);
    return item.copyWith(
      url: publicUrl,
      previewUrl: item.previewUrl.trim().isNotEmpty
          ? _client.resolvePublicUrl(item.previewUrl)
          : '',
      downloadUrl: protectedUrl,
    );
  }

  List<GifItem> _parseSavedItems(List<dynamic> raw) {
    return raw
        .whereType<Map>()
        .map((item) => GifItem.fromSavedMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ))
        .where((item) => item.uploadId > 0 && item.url.isNotEmpty)
        .map(_resolve)
        .toList(growable: false);
  }

  /// Returns null when no successful local snapshot exists for this account.
  Future<List<GifItem>?> loadCachedSavedGifs() async {
    try {
      final box = await _cacheBox();
      final encoded = box.get(_cacheKey);
      if (encoded == null || encoded.isEmpty) return null;
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return null;
      return _parseSavedItems(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<List<GifItem>> loadSavedGifs() async {
    final payload = await _client.fetchSavedGifs();
    final raw = payload['saved'];
    if (raw is! List) {
      throw const ZenoraApiException('GIF_LIBRARY_RESPONSE_INVALID', 502);
    }
    final items = _parseSavedItems(raw);
    try {
      final box = await _cacheBox();
      await box.put(_cacheKey, jsonEncode(raw));
    } catch (_) {
      // Local storage is an enhancement; it must not block the online library.
    }
    return items;
  }

  Future<GifSearchPage> searchGifs({
    String query = '',
    String? cursor,
    int limit = 24,
  }) async {
    final payload = await _client.searchGifs(
      query: query,
      cursor: cursor,
      limit: limit,
    );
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
    // Force a fresh server snapshot on the next library open.
    try {
      final box = await _cacheBox();
      await box.delete(_cacheKey);
    } catch (_) {}
  }

  Future<void> removeSavedGif(int uploadId) async {
    await _client.removeGifFromLibrary(uploadId);
    // Reflect a confirmed removal in the cached snapshot so offline reopen
    // cannot resurrect the item the user just removed.
    try {
      final box = await _cacheBox();
      final encoded = box.get(_cacheKey);
      if (encoded == null || encoded.isEmpty) return;
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return;
      final remaining = decoded.where((item) {
        if (item is! Map) return false;
        final rawId = item['upload_id'] ?? item['id'] ?? 0;
        final id = rawId is num ? rawId.toInt() : int.tryParse(rawId.toString()) ?? 0;
        return id != uploadId;
      }).toList(growable: false);
      await box.put(_cacheKey, jsonEncode(remaining));
    } catch (_) {}
  }
}
