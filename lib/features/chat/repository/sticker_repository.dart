import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';

/// Native repository for the same sticker endpoints used by Zenora Web.
class StickerRepository {
  final ZenoraApiClient _client;

  StickerRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  Future<StickerCatalog> loadCatalog() async {
    final payload = await _client.fetchStickerCatalog();
    final parsed = StickerCatalog.fromMap(payload);

    // Keep JSON model parsing pure and testable. Resolve PHP-relative media
    // URLs only after the authenticated API client/environment is initialized.
    StickerItem resolveSticker(StickerItem sticker) {
      return StickerItem(
        name: sticker.name,
        displayName: sticker.displayName,
        url: _client.resolvePublicUrl(sticker.url),
        previewUrl: sticker.previewUrl.trim().isNotEmpty
            ? _client.resolvePublicUrl(sticker.previewUrl)
            : stickerPreviewUrlFromMediaUrl(
                _client.resolvePublicUrl(sticker.url),
              ),
        packSlug: sticker.packSlug,
        packTitle: sticker.packTitle,
      );
    }

    return StickerCatalog(
      stickers: parsed.stickers.map(resolveSticker).toList(growable: false),
      packs: parsed.packs.map((pack) {
        return StickerPack(
          slug: pack.slug,
          title: pack.title,
          stickers: pack.stickers.map(resolveSticker).toList(growable: false),
        );
      }).toList(growable: false),
      preferences: parsed.preferences,
    );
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
