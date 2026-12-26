import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

/// Native repository for the same sticker endpoints used by Zenora Web.
///
/// The catalog is persisted independently of widget state so a fresh process
/// can open the picker offline. Pending preference changes are retained until
/// the authenticated API accepts them.
class StickerRepository {
  final ZenoraApiClient? _client;

  StickerRepository({ZenoraApiClient? client}) : _client = client;

  // Resolve the authenticated singleton lazily. Reading a complete local
  // catalog must work before dotenv/Hive/network services are initialized.
  ZenoraApiClient get _apiClient => _client ?? ZenoraApiClient.instance;

  String _resolveMediaUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '';
    final parsed = Uri.tryParse(value);
    if (parsed != null && parsed.hasScheme) return value;
    return _apiClient.resolvePublicUrl(value);
  }

  static const int _cacheVersion = 1;

  Future<File> _catalogCacheFile() async {
    final directory = Directory(
      '${(await getApplicationSupportDirectory()).path}/zenora-stickers',
    );
    await directory.create(recursive: true);
    return File('${directory.path}/catalog-v$_cacheVersion.json');
  }

  StickerItem _resolveSticker(StickerItem sticker) {
    return StickerItem(
      name: sticker.name,
      displayName: sticker.displayName,
      url: _resolveMediaUrl(sticker.url),
      previewUrl: _resolveMediaUrl(sticker.previewUrl),
      packSlug: sticker.packSlug,
      packTitle: sticker.packTitle,
    );
  }

  StickerCatalog _resolveCatalog(StickerCatalog catalog) {
    return StickerCatalog(
      stickers: catalog.stickers.map(_resolveSticker).toList(growable: false),
      packs: catalog.packs.map((pack) {
        return StickerPack(
          slug: pack.slug,
          title: pack.title,
          stickers: pack.stickers.map(_resolveSticker).toList(growable: false),
        );
      }).toList(growable: false),
      preferences: catalog.preferences,
    );
  }

  StickerCatalog _withPreferences(
    StickerCatalog catalog,
    StickerPreferences preferences,
  ) {
    return StickerCatalog(
      packs: catalog.packs,
      stickers: catalog.stickers,
      preferences: preferences,
    );
  }

  Map<String, dynamic> _preferencesToMap(StickerPreferences preferences) => {
        'favorites': preferences.favorites,
        'recent': preferences.recent,
        'enabled_packs': preferences.enabledPacks,
      };

  Map<String, dynamic> _stickerToMap(StickerItem sticker) => {
        'name': sticker.name,
        'display_name': sticker.displayName,
        'url': sticker.url,
        'preview_url': sticker.previewUrl,
        'pack_slug': sticker.packSlug,
        'pack_title': sticker.packTitle,
      };

  Map<String, dynamic> _catalogToMap(StickerCatalog catalog) => {
        'packs': catalog.packs
            .map((pack) => {
                  'slug': pack.slug,
                  'title': pack.title,
                  'stickers': pack.stickers.map(_stickerToMap).toList(),
                })
            .toList(),
        'stickers': catalog.stickers.map(_stickerToMap).toList(),
        'preferences': _preferencesToMap(catalog.preferences),
      };

  Future<void> _writeCatalog(
    StickerCatalog catalog, {
    required bool pendingPreferences,
  }) async {
    final file = await _catalogCacheFile();
    final temporary = File('${file.path}.tmp');
    final payload = <String, dynamic>{
      'version': _cacheVersion,
      'saved_at': DateTime.now().toUtc().toIso8601String(),
      'pending_preferences': pendingPreferences,
      'catalog': _catalogToMap(catalog),
    };
    try {
      await temporary.writeAsString(jsonEncode(payload), flush: true);
      // Rename within the same directory so readers see either the previous
      // complete catalog or the new complete catalog, never a partial file.
      await temporary.rename(file.path);
    } catch (error) {
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (_) {}
      debugPrint('Sticker catalog cache write failed: $error');
      rethrow;
    }
  }

  Future<_StickerCatalogSnapshot?> _readSnapshot() async {
    try {
      final file = await _catalogCacheFile();
      if (!await file.exists() || await file.length() <= 0) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final version = int.tryParse((decoded['version'] ?? '').toString());
      final rawCatalog = decoded['catalog'];
      if (version != _cacheVersion || rawCatalog is! Map) return null;
      final normalized = rawCatalog.map(
        (key, value) => MapEntry(key.toString(), value),
      );
      final parsed = StickerCatalog.fromMap(normalized);
      if (parsed.packs.isEmpty && parsed.stickers.isEmpty) return null;
      return _StickerCatalogSnapshot(
        catalog: _resolveCatalog(parsed),
        pendingPreferences: decoded['pending_preferences'] == true,
      );
    } catch (error) {
      debugPrint('Sticker catalog cache read failed: $error');
      return null;
    }
  }

  /// Returns the last valid catalog immediately without contacting the API.
  /// The picker uses this before starting its background refresh.
  Future<StickerCatalog?> loadCachedCatalog() async {
    return (await _readSnapshot())?.catalog;
  }

  Future<StickerCatalog> loadCatalog() async {
    try {
      final payload = await _apiClient.fetchStickerCatalog();
      final parsed = _resolveCatalog(StickerCatalog.fromMap(payload));
      final cached = await _readSnapshot();
      var preferences = parsed.preferences;
      var pendingPreferences = false;

      // If the user changed pack/favorite settings offline, replay that
      // preference snapshot after the catalog request proves connectivity.
      if (cached?.pendingPreferences == true) {
        try {
          final synced = await _apiClient.saveStickerPreferences(
            favorites: cached!.catalog.preferences.favorites,
            enabledPacks: cached.catalog.preferences.enabledPacks,
          );
          final raw = synced['preferences'];
          if (raw is Map) {
            preferences = StickerPreferences.fromMap(
              raw.map((key, value) => MapEntry(key.toString(), value)),
            );
          } else {
            preferences = cached.catalog.preferences;
            pendingPreferences = true;
          }
        } catch (error) {
          debugPrint('Pending sticker preferences will be retried: $error');
          preferences = cached!.catalog.preferences;
          pendingPreferences = true;
        }
      }

      final result = _withPreferences(parsed, preferences);
      await _writeCatalog(
        result,
        pendingPreferences: pendingPreferences,
      );
      return result;
    } catch (error) {
      final cached = await loadCachedCatalog();
      if (cached != null) {
        debugPrint('Using offline sticker catalog: $error');
        return cached;
      }
      rethrow;
    }
  }

  Future<StickerPreferences> savePreferences(
    StickerPreferences preferences,
  ) async {
    try {
      final payload = await _apiClient.saveStickerPreferences(
        favorites: preferences.favorites,
        enabledPacks: preferences.enabledPacks,
      );
      final raw = payload['preferences'];
      if (raw is! Map) {
        throw const ZenoraApiException(
          'STICKER_PREFERENCES_RESPONSE_INVALID',
          502,
        );
      }
      final saved = StickerPreferences.fromMap(
        raw.map((key, value) => MapEntry(key.toString(), value)),
      );
      final snapshot = await _readSnapshot();
      if (snapshot != null) {
        await _writeCatalog(
          _withPreferences(snapshot.catalog, saved),
          pendingPreferences: false,
        );
      }
      return saved;
    } catch (error) {
      final snapshot = await _readSnapshot();
      if (snapshot == null) rethrow;

      // Keep local controls usable offline; loadCatalog() retries this exact
      // preference snapshot the next time the server becomes reachable.
      await _writeCatalog(
        _withPreferences(snapshot.catalog, preferences),
        pendingPreferences: true,
      );
      debugPrint('Sticker preferences queued for offline sync: $error');
      return preferences;
    }
  }

  Future<Map<String, dynamic>> sendSticker({
    required int roomId,
    required String stickerName,
    int replyToId = 0,
  }) {
    return _apiClient.sendStickerMessage(
      roomId: roomId,
      stickerName: stickerName,
      replyToId: replyToId,
    );
  }
}

class _StickerCatalogSnapshot {
  const _StickerCatalogSnapshot({
    required this.catalog,
    required this.pendingPreferences,
  });

  final StickerCatalog catalog;
  final bool pendingPreferences;
}
