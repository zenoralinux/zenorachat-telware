import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

/// Native repository for the same sticker endpoints used by Zenora Web.
///
/// The local catalogue is account-scoped and persisted independently of
/// widget state. Offline preference mutations are serialized and replayed
/// only for the account that created them.
class StickerRepository {
  final ZenoraApiClient? _client;
  final String _accountScope;

  static final Map<String, Future<void>> _mutationTails =
      <String, Future<void>>{};

  StickerRepository({
    ZenoraApiClient? client,
    String Function()? accountIdProvider,
  })  : _client = client,
        _accountScope = _resolveAccountScope(accountIdProvider);

  static String _resolveAccountScope(String Function()? accountIdProvider) {
    String raw = '';
    try {
      raw = accountIdProvider?.call() ?? '';
    } catch (_) {}
    if (raw.trim().isEmpty) {
      try {
        if (Hive.isBoxOpen('auth-user')) {
          raw = Hive.box<UserModel>('auth-user').get('user')?.id.toString() ?? '';
        }
      } catch (_) {}
    }
    final normalized = raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (normalized.isEmpty) return 'guest';
    return normalized.length > 64 ? normalized.substring(0, 64) : normalized;
  }

  // Resolve the authenticated singleton lazily. Reading a complete local
  // catalogue must not depend on dotenv having initialized the API client.
  ZenoraApiClient get _apiClient => _client ?? ZenoraApiClient.instance;

  String _resolveMediaUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '';
    final parsed = Uri.tryParse(value);
    if (parsed != null && parsed.hasScheme) return value;

    String baseUrl;
    try {
      baseUrl = _apiClient.webBaseUrl;
    } catch (_) {
      // The app's production default is also used by the API client. This
      // fallback keeps old relative catalogue paths usable before dotenv.
      baseUrl = 'https://miladalizadw.ir/telegram/';
    }
    if (!baseUrl.endsWith('/')) baseUrl = '$baseUrl/';
    final base = Uri.parse(baseUrl);
    if (value.startsWith('/')) return base.origin + value;
    return base.resolve(value.replaceFirst(RegExp(r'^\./'), '')).toString();
  }

  static const int _cacheVersion = 2;

  Future<File> _catalogCacheFile() async {
    final directory = Directory(
      '${(await getApplicationSupportDirectory()).path}/zenora-stickers',
    );
    await directory.create(recursive: true);
    return File(
      '${directory.path}/catalog-v$_cacheVersion-$_accountScope.json',
    );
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

  Future<T> _serializeMutation<T>(Future<T> Function() action) async {
    final previous = _mutationTails[_accountScope] ?? Future<void>.value();
    final release = Completer<void>();
    final pending = release.future;
    _mutationTails[_accountScope] = pending;
    try {
      await previous;
      return await action();
    } finally {
      if (!release.isCompleted) release.complete();
      if (identical(_mutationTails[_accountScope], pending)) {
        _mutationTails.remove(_accountScope);
      }
    }
  }

  Future<void> _writeCatalog(
    StickerCatalog catalog, {
    required bool pendingPreferences,
  }) async {
    final file = await _catalogCacheFile();
    final temporary = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final payload = <String, dynamic>{
      'version': _cacheVersion,
      'account_scope': _accountScope,
      'saved_at': DateTime.now().toUtc().toIso8601String(),
      'pending_preferences': pendingPreferences,
      'catalog': _catalogToMap(catalog),
    };
    try {
      await temporary.writeAsString(jsonEncode(payload), flush: true);
      // A unique temporary file avoids collisions between concurrent readers
      // and writers. Rename stays on the same filesystem and commits atomically.
      await temporary.rename(file.path);
    } catch (error) {
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (_) {}
      debugPrint('Sticker catalog cache write failed: $error');
      rethrow;
    }
  }

  Future<_StickerCatalogSnapshot?> _migrateLegacyCatalog() async {
    // The v1 file was global and may contain another account's offline
    // preferences. Reuse only the shared public pack catalogue; never migrate
    // favorites, Recent or installed-pack flags from an unscoped snapshot.
    if (_accountScope == 'guest') return null;
    try {
      final supportDirectory = await getApplicationSupportDirectory();
      final directory = Directory(
        supportDirectory.path + '/zenora-stickers',
      );
      final legacyFile = File(directory.path + '/catalog-v1.json');
      if (!await legacyFile.exists() || await legacyFile.length() <= 0) {
        return null;
      }
      final decoded = jsonDecode(await legacyFile.readAsString());
      if (decoded is! Map ||
          int.tryParse((decoded['version'] ?? '').toString()) != 1 ||
          decoded['catalog'] is! Map) {
        return null;
      }
      final rawCatalog = (decoded['catalog'] as Map).map(
        (key, value) => MapEntry(key.toString(), value),
      );
      final legacyCatalog = StickerCatalog.fromMap(rawCatalog);
      if (legacyCatalog.packs.isEmpty && legacyCatalog.stickers.isEmpty) {
        return null;
      }
      final migrated = _resolveCatalog(
        _withPreferences(
          legacyCatalog,
          const StickerPreferences(),
        ),
      );
      await _writeCatalog(
        migrated,
        pendingPreferences: false,
      );
      debugPrint(
        'Migrated the shared sticker catalogue to account scope $_accountScope without legacy preferences.',
      );
      return _StickerCatalogSnapshot(
        catalog: migrated,
        pendingPreferences: false,
      );
    } catch (error) {
      debugPrint('Legacy sticker catalogue migration skipped: $error');
      return null;
    }
  }

  Future<_StickerCatalogSnapshot?> _readSnapshot() async {
    try {
      final file = await _catalogCacheFile();
      if (!await file.exists() || await file.length() <= 0) {
        return _migrateLegacyCatalog();
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return _migrateLegacyCatalog();
      final version = int.tryParse((decoded['version'] ?? '').toString());
      if (version != _cacheVersion ||
          decoded['account_scope'] != _accountScope) {
        return _migrateLegacyCatalog();
      }
      final rawCatalog = decoded['catalog'];
      if (rawCatalog is! Map) return _migrateLegacyCatalog();
      final normalized = rawCatalog.map(
        (key, value) => MapEntry(key.toString(), value),
      );
      final parsed = StickerCatalog.fromMap(normalized);
      if (parsed.packs.isEmpty && parsed.stickers.isEmpty) {
        return _migrateLegacyCatalog();
      }
      return _StickerCatalogSnapshot(
        catalog: _resolveCatalog(parsed),
        pendingPreferences: decoded['pending_preferences'] == true,
      );
    } catch (error) {
      debugPrint('Sticker catalogue cache read failed: $error');
      return _migrateLegacyCatalog();
    }
  }
  /// Returns the last valid account-scoped catalogue without contacting the API.
  Future<StickerCatalog?> loadCachedCatalog() async {
    return (await _readSnapshot())?.catalog;
  }

  Future<StickerCatalog> loadCatalog() async {
    try {
      final payload = await _apiClient.fetchStickerCatalog();
      return await _serializeMutation(() async {
        final parsed = _resolveCatalog(StickerCatalog.fromMap(payload));
        final cached = await _readSnapshot();
        var preferences = parsed.preferences.copyWith(
          recent: cached?.catalog.preferences.recent ??
              parsed.preferences.recent,
        );
        var pendingPreferences = false;

        // Only this account's pending settings can be replayed. Keep Recent
        // locally because it is not part of the server preference endpoint.
        if (cached?.pendingPreferences == true) {
          try {
            final synced = await _apiClient.saveStickerPreferences(
              favorites: cached!.catalog.preferences.favorites,
              enabledPacks: cached.catalog.preferences.enabledPacks,
            );
            final raw = synced['preferences'];
            if (raw is Map) {
              final serverPreferences = StickerPreferences.fromMap(
                raw.map((key, value) => MapEntry(key.toString(), value)),
              );
              preferences = serverPreferences.copyWith(
                recent: cached.catalog.preferences.recent,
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
      });
    } catch (error) {
      final cached = await loadCachedCatalog();
      if (cached != null) {
        debugPrint('Using offline sticker catalogue: $error');
        return cached;
      }
      rethrow;
    }
  }

  Future<StickerPreferences> _savePreferences(StickerPreferences preferences) async {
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
      final rawSaved = StickerPreferences.fromMap(
        raw.map((key, value) => MapEntry(key.toString(), value)),
      );
      final snapshot = await _readSnapshot();
      final saved = rawSaved.copyWith(
        recent: snapshot?.catalog.preferences.recent ?? preferences.recent,
      );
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

      // Preserve the local preference snapshot and retry it after connectivity
      // returns. The snapshot file is isolated by authenticated account ID.
      await _writeCatalog(
        _withPreferences(snapshot.catalog, preferences),
        pendingPreferences: true,
      );
      debugPrint('Sticker preferences queued for offline sync: $error');
      return preferences;
    }
  }

  Future<StickerPreferences> savePreferences(
    StickerPreferences preferences,
  ) {
    return _serializeMutation(() => _savePreferences(preferences));
  }

  Future<StickerPreferences> setFavorite(
    String stickerName, {
    required bool favorite,
  }) {
    return _serializeMutation(() async {
      final snapshot = await _readSnapshot();
      if (snapshot == null) {
        throw const ZenoraApiException('STICKER_CATALOG_NOT_CACHED', 409);
      }
      final favorites = List<String>.from(
        snapshot.catalog.preferences.favorites,
      );
      if (favorite) {
        favorites.remove(stickerName);
        favorites.insert(0, stickerName);
        if (favorites.length > 100) favorites.removeLast();
      } else {
        favorites.remove(stickerName);
      }
      final current = snapshot.catalog.preferences;
      return _savePreferences(current.copyWith(favorites: favorites));
    });
  }

  Future<StickerPreferences> setPackEnabled(
    String packSlug, {
    required bool enabled,
  }) {
    return _serializeMutation(() async {
      final snapshot = await _readSnapshot();
      if (snapshot == null) {
        throw const ZenoraApiException('STICKER_CATALOG_NOT_CACHED', 409);
      }
      final packs = List<String>.from(
        snapshot.catalog.preferences.enabledPacks,
      );
      if (enabled) {
        if (!packs.contains(packSlug)) packs.add(packSlug);
      } else {
        packs.remove(packSlug);
      }
      final current = snapshot.catalog.preferences;
      return _savePreferences(current.copyWith(enabledPacks: packs));
    });
  }

  /// Recent stickers are device-local UI state; updating them must not make an
  /// API request or mark the server preference snapshot as pending.
  Future<StickerPreferences> recordRecentSticker(String stickerName) {
    return _serializeMutation(() async {
      final normalized = stickerName.trim();
      final snapshot = await _readSnapshot();
      if (snapshot == null || normalized.isEmpty) {
        return snapshot?.catalog.preferences ?? const StickerPreferences();
      }
      final recent = <String>[
        normalized,
        ...snapshot.catalog.preferences.recent.where(
          (item) => item != normalized,
        ),
      ].take(40).toList(growable: false);
      final preferences =
          snapshot.catalog.preferences.copyWith(recent: recent);
      await _writeCatalog(
        _withPreferences(snapshot.catalog, preferences),
        pendingPreferences: snapshot.pendingPreferences,
      );
      return preferences;
    });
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