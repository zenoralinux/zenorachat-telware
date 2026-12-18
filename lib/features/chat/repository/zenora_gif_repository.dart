import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

class ZenoraGif {
  final int uploadId;
  final String url;
  final String name;
  final String mime;
  final int sizeBytes;

  const ZenoraGif({
    required this.uploadId,
    required this.url,
    required this.name,
    required this.mime,
    required this.sizeBytes,
  });

  factory ZenoraGif.fromMap(Map<String, dynamic> map, ZenoraApiClient client) {
    return ZenoraGif(
      uploadId: int.tryParse((map['upload_id'] ?? '').toString()) ?? 0,
      url: client.resolvePublicUrl(map['url']),
      name: (map['name'] ?? 'gif.mp4').toString(),
      mime: (map['mime'] ?? 'video/mp4').toString(),
      sizeBytes: int.tryParse((map['size_bytes'] ?? 0).toString()) ?? 0,
    );
  }

  bool get isVideo => mime.toLowerCase().startsWith('video/') ||
      name.toLowerCase().endsWith('.mp4') ||
      name.toLowerCase().endsWith('.webm');
}

class ZenoraGifRepository {
  final ZenoraApiClient _client;
  ZenoraGifRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  Future<List<ZenoraGif>> loadSaved() async {
    final payload = await _client.fetchSavedGifs();
    return (payload['saved'] as List)
        .whereType<Map>()
        .map((item) => ZenoraGif.fromMap(
          item.map((key, value) => MapEntry(key.toString(), value)), _client))
        .where((gif) => gif.uploadId > 0 && gif.url.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> save(int uploadId) => _client.saveGif(uploadId);
  Future<void> remove(int uploadId) => _client.removeSavedGif(uploadId);
  Future<Map<String, dynamic>> search(String query, {String position = ''}) =>
      _client.searchGifs(query: query, position: position);
  Future<Map<String, dynamic>> importTenor(String id) =>
      _client.importTenorGif(id);
}
