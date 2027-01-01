import 'dart:convert';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/media_picker/media_preview_cache.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

/// Native repository for the same sticker endpoints used by Zenora Web.
class StickerRepository {
  final ZenoraApiClient _client;

  StickerRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  Future<StickerCatalog?> loadCachedCatalog() async {
    try {
      final file = await MediaPreviewCache.instance.accountFile('sticker_catalog_v1.json');
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return _resolveCatalog(StickerCatalog.fromMap(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      ));
    } catch (_) {
      return null;
    }
  }

  Future<StickerCatalog> loadCatalog() async {
    final payload = await _client.fetchStickerCatalog();
    final parsed = StickerCatalog.fromMap(payload);
    try {
      final file = await MediaPreviewCache.instance.accountFile('sticker_catalog_v1.json');
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (_) {}
    return _resolveCatalog(parsed);
  }

  StickerCatalog _resolveCatalog(StickerCatalog parsed) {

    // Keep JSON model parsing pure and testable. Resolve PHP-relative media
    // URLs only after the authenticated API client/environment is initialized.
    StickerItem resolveSticker(StickerItem sticker) {
      return StickerItem(
        name: sticker.name,
        displayName: sticker.displayName,
        url: _client.resolvePublicUrl(sticker.url),
        previewUrl: sticker.previewUrl.isEmpty
            ? ''
            : _client.resolvePublicUrl(sticker.previewUrl),
        packSlug: sticker.packSlug,
        mime: sticker.mime,
        width: sticker.width,
        height: sticker.height,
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
    try {
      final file = await MediaPreviewCache.instance.accountFile(
        'sticker_catalog_v1.json',
      );
      if (await file.exists()) {
        final cached = jsonDecode(await file.readAsString());
        if (cached is Map) {
          final updated = Map<String, dynamic>.from(
            cached.map((key, value) => MapEntry(key.toString(), value)),
          );
          updated['preferences'] = raw;
          await file.writeAsString(jsonEncode(updated), flush: true);
        }
      }
    } catch (_) {
      // A server save must still succeed when the optional local cache is unavailable.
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
