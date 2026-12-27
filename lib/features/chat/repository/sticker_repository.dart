import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

/// Native repository for the same sticker endpoints used by Zenora Web.
/// The raw server catalogue and preferences are cached per authenticated account.
class StickerRepository {
  final ZenoraApiClient _client;

  StickerRepository({ZenoraApiClient? client})
      : _client = client ?? ZenoraApiClient.instance;

  Future<File> _catalogCacheFile() async {
    final scope = await _client.offlineCacheScope();
    final support = await getApplicationSupportDirectory();
    final directory = Directory('${support.path}/zenora-offline');
    await directory.create(recursive: true);
    return File('${directory.path}/sticker-catalog-$scope.json');
  }

  Future<Map<String, dynamic>?> _readCatalogCache() async {
    try {
      final file = await _catalogCacheFile();
      if (!await file.exists() || await file.length() <= 0) return null;
      try { await file.setLastModified(DateTime.now()); } catch (_) {}
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final payload = decoded.map((key, value) => MapEntry(key.toString(), value));
      if (payload['ok'] != true ||
          payload['packs'] is! List ||
          payload['preferences'] is! Map) {
        return null;
      }
      return payload;
    } catch (error) {
      debugPrint('Sticker catalogue disk cache read failed: $error');
      return null;
    }
  }

  Future<void> _writeCatalogCache(Map<String, dynamic> payload) async {
    try {
      final file = await _catalogCacheFile();
      final temporary = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
      );
      await temporary.writeAsString(jsonEncode(payload), flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
      await pruneZenoraDiskCache(
        directory: file.parent,
        maxBytes: 16 * 1024 * 1024,
        keepPath: file.path,
      );
      await ZenoraDataStorageManager.instance.enforceGlobalCacheLimit(keepPath: file.path);
    } catch (error) {
      debugPrint('Sticker catalogue disk cache write failed: $error');
    }
  }

  Future<StickerCatalog> loadCatalog() async {
    Map<String, dynamic> payload;
    try {
      payload = await _client.fetchStickerCatalog();
      if (payload['ok'] == true &&
          payload['packs'] is List &&
          payload['preferences'] is Map) {
        await _writeCatalogCache(payload);
      }
    } catch (error) {
      final cached = await _readCatalogCache();
      if (cached == null) rethrow;
      debugPrint('Using offline sticker catalogue: $error');
      payload = cached;
    }
    final parsed = StickerCatalog.fromMap(payload);

    // Keep JSON model parsing pure and testable. Resolve PHP-relative media
    // URLs only after the authenticated API client/environment is initialized.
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
    final normalized = raw.map((key, value) => MapEntry(key.toString(), value));
    final cached = await _readCatalogCache();
    if (cached != null) {
      cached['preferences'] = normalized;
      await _writeCatalogCache(cached);
    }
    return StickerPreferences.fromMap(normalized);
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
