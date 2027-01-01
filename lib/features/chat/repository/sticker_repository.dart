import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

/// Native repository for the same sticker endpoints used by Zenora Web.
///
/// The account-scoped catalog is persisted locally so a previous successful
/// catalog remains available while the API is temporarily unreachable.
class StickerRepository {
  final ZenoraApiClient _client;

  StickerRepository({ZenoraApiClient? client})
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
      'stickers:${_stableHash(_client.sessionToken.trim().isEmpty ? 'guest' : _client.sessionToken.trim())}';

  Future<Box<String>> _cacheBox() async {
    if (!Hive.isBoxOpen(_cacheBoxName)) {
      await Hive.openBox<String>(_cacheBoxName);
    }
    return Hive.box<String>(_cacheBoxName);
  }

  StickerCatalog _resolveCatalog(Map<String, dynamic> payload) {
    final parsed = StickerCatalog.fromMap(payload);

    // Keep JSON model parsing pure and resolve PHP-relative URLs only after
    // the authenticated client/environment is initialized.
    StickerItem resolveSticker(StickerItem sticker) {
      return StickerItem(
        name: sticker.name,
        displayName: sticker.displayName,
        url: _client.resolvePublicUrl(sticker.url),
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

  /// Returns the last successful catalog without making a network request.
  Future<StickerCatalog?> loadCachedCatalog() async {
    try {
      final box = await _cacheBox();
      final raw = box.get(_cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return _resolveCatalog(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  /// Fetches the authoritative catalog and refreshes the account-local copy.
  Future<StickerCatalog> refreshCatalog() async {
    final payload = await _client.fetchStickerCatalog();
    try {
      final box = await _cacheBox();
      await box.put(_cacheKey, jsonEncode(payload));
    } catch (_) {
      // A storage failure must not block a successful online catalog load.
    }
    return _resolveCatalog(payload);
  }

  /// Backward-compatible online entry point used by older picker call sites.
  Future<StickerCatalog> loadCatalog() => refreshCatalog();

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
    final saved = StickerPreferences.fromMap(
      raw.map((key, value) => MapEntry(key.toString(), value)),
    );

    // Keep cached catalog metadata but replace only its account-specific
    // preferences, so an offline reopen reflects the last confirmed change.
    try {
      final box = await _cacheBox();
      final existing = box.get(_cacheKey);
      if (existing != null && existing.isNotEmpty) {
        final decoded = jsonDecode(existing);
        if (decoded is Map) {
          final updated = Map<String, dynamic>.from(decoded);
          updated['preferences'] = <String, dynamic>{
            'favorites': saved.favorites,
            'recent': saved.recent,
            'enabled_packs': saved.enabledPacks,
          };
          await box.put(_cacheKey, jsonEncode(updated));
        }
      }
    } catch (_) {}
    return saved;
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
