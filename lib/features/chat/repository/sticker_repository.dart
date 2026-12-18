import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

/// Native repository for the same sticker endpoints used by Zenora Web.
class StickerRepository {
  final ZenoraApiClient _client;

  StickerRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  Future<StickerCatalog> loadCatalog() async {
    final payload = await _client.fetchStickerCatalog();
    return StickerCatalog.fromMap(payload);
  }

  Future<StickerPreferences> savePreferences(
    StickerPreferences preferences,
  ) async {
    final payload = await _client.saveStickerPreferences(
      favorites: preferences.favorites,
      enabledPacks: preferences.enabledPacks,
    );
    final raw = payload['preferences'];
    if (raw is! Map) {
      throw const ZenoraApiException('STICKER_PREFERENCES_RESPONSE_INVALID', 502);
    }
    return StickerPreferences.fromMap(
      raw.map((key, value) => MapEntry(key.toString(), value)),
    );
  }

  Future<Map<String, dynamic>> sendSticker({
    required int roomId,
    required String stickerName,
    int replyToId = 0,
  }) {
    return _client.sendStickerMessage(
      roomId: roomId,
      stickerName: stickerName,
      replyToId: replyToId,
    );
  }
}
