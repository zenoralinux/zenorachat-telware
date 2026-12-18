import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';

/// Account-scoped GIF library and Tenor search backed by the existing Zenora API.
class GifRepository {
  final ZenoraApiClient _client;

  GifRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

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

  Future<List<GifItem>> loadSavedGifs() async {
    final payload = await _client.fetchSavedGifs();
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
    return GifSearchPage(gifs: gifs.map(_resolve).toList(growable: false), next: (payload['next'] ?? '').toString());
  }

  Future<GifItem> importGif(String tenorId) async {
    final payload = await _client.importTenorGif(tenorId: tenorId);
    final imported = GifItem.fromImportedMap(payload);
    if (imported.uploadId <= 0 || imported.url.isEmpty) {
      throw const ZenoraApiException('GIF_IMPORT_RESPONSE_INVALID', 502);
    }
    return _resolve(imported);
  }

  Future<void> saveGif(int uploadId) => _client.saveGifToLibrary(uploadId);

  Future<void> removeSavedGif(int uploadId) =>
      _client.removeGifFromLibrary(uploadId);
}
