import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Accept only server pack tokens supported by message_send.php.
bool isSendableZenoraStickerToken(String value) {
  final token = value.trim().replaceAll('\\', '/');
  final lowerToken = token.toLowerCase();
  final allowedMatch = RegExp(r'^[A-Za-z0-9._/-]+').matchAsPrefix(token);
  return token.isNotEmpty &&
      !token.startsWith('/') &&
      !token.contains('..') &&
      token.split('/').length >= 2 &&
      token.split('/').every((part) => part.isNotEmpty && part != '.' && part != '..') &&
      allowedMatch?.group(0) == token &&
      (lowerToken.endsWith('.webp') || lowerToken.endsWith('.webm'));
}

class StickerItem {
  final String name;
  final String displayName;
  final String url;
  final String packSlug;
  final String packTitle;

  const StickerItem({
    required this.name,
    required this.displayName,
    required this.url,
    required this.packSlug,
    required this.packTitle,
  });

  factory StickerItem.fromMap(Map<String, dynamic> map) {
    return StickerItem(
      name: (map['name'] ?? '').toString().trim(),
      displayName: (map['display_name'] ?? '').toString().trim(),
      url: ZenoraApiClient.instance.resolvePublicUrl(map['url']),
      packSlug: (map['pack_slug'] ?? '').toString().trim(),
      packTitle: (map['pack_title'] ?? '').toString().trim(),
    );
  }

  bool get isSendable => isSendableZenoraStickerToken(name);
  bool get isAnimatedVideo => name.toLowerCase().endsWith('.webm');
}

class StickerPack {
  final String slug;
  final String title;
  final List<StickerItem> stickers;

  const StickerPack({
    required this.slug,
    required this.title,
    required this.stickers,
  });

  factory StickerPack.fromMap(Map<String, dynamic> map) {
    final slug = (map['slug'] ?? '').toString().trim();
    final title = (map['title'] ?? slug).toString().trim();
    final rawStickers = map['stickers'];
    final stickers = rawStickers is List
        ? rawStickers.whereType<Map>().map((item) {
            return StickerItem.fromMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            );
          }).where((item) => item.name.isNotEmpty && item.url.isNotEmpty).toList()
        : <StickerItem>[];
    return StickerPack(
      slug: slug,
      title: title.isEmpty ? slug : title,
      stickers: stickers,
    );
  }

  List<StickerItem> get sendableStickers =>
      stickers.where((sticker) => sticker.isSendable).toList(growable: false);

  StickerItem? get previewSticker {
    for (final sticker in stickers) {
      if (sticker.isSendable) return sticker;
    }
    return stickers.isEmpty ? null : stickers.first;
  }
}

class StickerPreferences {
  final List<String> favorites;
  final List<String> recent;
  final List<String> enabledPacks;

  const StickerPreferences({
    this.favorites = const <String>[],
    this.recent = const <String>[],
    this.enabledPacks = const <String>[],
  });

  factory StickerPreferences.fromMap(Map<String, dynamic> map) {
    List<String> readList(dynamic value, int limit) {
      if (value is! List) return const <String>[];
      final result = <String>[];
      for (final item in value) {
        if (item is! String) continue;
        final normalized = item.trim();
        if (normalized.isEmpty || result.contains(normalized)) continue;
        result.add(normalized);
        if (result.length >= limit) break;
      }
      return result;
    }

    return StickerPreferences(
      favorites: readList(map['favorites'], 100),
      recent: readList(map['recent'], 40),
      enabledPacks: readList(map['enabled_packs'], 200),
    );
  }

  StickerPreferences copyWith({
    List<String>? favorites,
    List<String>? recent,
    List<String>? enabledPacks,
  }) {
    return StickerPreferences(
      favorites: favorites ?? this.favorites,
      recent: recent ?? this.recent,
      enabledPacks: enabledPacks ?? this.enabledPacks,
    );
  }
}

class StickerCatalog {
  final List<StickerPack> packs;
  final List<StickerItem> stickers;
  final StickerPreferences preferences;

  const StickerCatalog({
    required this.packs,
    required this.stickers,
    required this.preferences,
  });

  factory StickerCatalog.fromMap(Map<String, dynamic> map) {
    final rawPacks = map['packs'];
    final rawStickers = map['stickers'];
    final packs = rawPacks is List
        ? rawPacks.whereType<Map>().map((item) {
            return StickerPack.fromMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            );
          }).where((pack) => pack.slug.isNotEmpty).toList()
        : <StickerPack>[];
    final stickers = rawStickers is List
        ? rawStickers.whereType<Map>().map((item) {
            return StickerItem.fromMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            );
          }).where((item) => item.name.isNotEmpty && item.url.isNotEmpty).toList()
        : <StickerItem>[];
    final rawPreferences = map['preferences'];
    final preferences = rawPreferences is Map
        ? StickerPreferences.fromMap(
            rawPreferences.map((key, value) => MapEntry(key.toString(), value)),
          )
        : const StickerPreferences();
    return StickerCatalog(
      packs: packs,
      stickers: stickers,
      preferences: preferences,
    );
  }

  StickerPack? findPackForSticker(String rawToken) {
    final token = rawToken.trim().replaceAll('\\', '/');
    if (token.isEmpty) return null;
    final packSlug = token.split('/').first;
    for (final pack in packs) {
      if (pack.slug == packSlug) return pack;
    }
    for (final pack in packs) {
      if (pack.stickers.any((sticker) => sticker.name == token)) return pack;
    }
    return null;
  }

  List<StickerPack> get installedPacks {
    final enabled = preferences.enabledPacks.toSet();
    return packs.where((pack) =>
        enabled.contains(pack.slug) && pack.sendableStickers.isNotEmpty).toList();
  }
}
,
    caseSensitive: false,
  ).hasMatch(token);
}

class StickerItem {
  final String name;
  final String displayName;
  final String url;
  final String packSlug;
  final String packTitle;

  const StickerItem({
    required this.name,
    required this.displayName,
    required this.url,
    required this.packSlug,
    required this.packTitle,
  });

  factory StickerItem.fromMap(Map<String, dynamic> map) {
    return StickerItem(
      name: (map['name'] ?? '').toString().trim(),
      displayName: (map['display_name'] ?? '').toString().trim(),
      url: ZenoraApiClient.instance.resolvePublicUrl(map['url']),
      packSlug: (map['pack_slug'] ?? '').toString().trim(),
      packTitle: (map['pack_title'] ?? '').toString().trim(),
    );
  }

  bool get isSendable => isSendableZenoraStickerToken(name);
  bool get isAnimatedVideo => name.toLowerCase().endsWith('.webm');
}

class StickerPack {
  final String slug;
  final String title;
  final List<StickerItem> stickers;

  const StickerPack({
    required this.slug,
    required this.title,
    required this.stickers,
  });

  factory StickerPack.fromMap(Map<String, dynamic> map) {
    final slug = (map['slug'] ?? '').toString().trim();
    final title = (map['title'] ?? slug).toString().trim();
    final rawStickers = map['stickers'];
    final stickers = rawStickers is List
        ? rawStickers.whereType<Map>().map((item) {
            return StickerItem.fromMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            );
          }).where((item) => item.name.isNotEmpty && item.url.isNotEmpty).toList()
        : <StickerItem>[];
    return StickerPack(
      slug: slug,
      title: title.isEmpty ? slug : title,
      stickers: stickers,
    );
  }

  List<StickerItem> get sendableStickers =>
      stickers.where((sticker) => sticker.isSendable).toList(growable: false);

  StickerItem? get previewSticker {
    for (final sticker in stickers) {
      if (sticker.isSendable) return sticker;
    }
    return stickers.isEmpty ? null : stickers.first;
  }
}

class StickerPreferences {
  final List<String> favorites;
  final List<String> recent;
  final List<String> enabledPacks;

  const StickerPreferences({
    this.favorites = const <String>[],
    this.recent = const <String>[],
    this.enabledPacks = const <String>[],
  });

  factory StickerPreferences.fromMap(Map<String, dynamic> map) {
    List<String> readList(dynamic value, int limit) {
      if (value is! List) return const <String>[];
      final result = <String>[];
      for (final item in value) {
        if (item is! String) continue;
        final normalized = item.trim();
        if (normalized.isEmpty || result.contains(normalized)) continue;
        result.add(normalized);
        if (result.length >= limit) break;
      }
      return result;
    }

    return StickerPreferences(
      favorites: readList(map['favorites'], 100),
      recent: readList(map['recent'], 40),
      enabledPacks: readList(map['enabled_packs'], 200),
    );
  }

  StickerPreferences copyWith({
    List<String>? favorites,
    List<String>? recent,
    List<String>? enabledPacks,
  }) {
    return StickerPreferences(
      favorites: favorites ?? this.favorites,
      recent: recent ?? this.recent,
      enabledPacks: enabledPacks ?? this.enabledPacks,
    );
  }
}

class StickerCatalog {
  final List<StickerPack> packs;
  final List<StickerItem> stickers;
  final StickerPreferences preferences;

  const StickerCatalog({
    required this.packs,
    required this.stickers,
    required this.preferences,
  });

  factory StickerCatalog.fromMap(Map<String, dynamic> map) {
    final rawPacks = map['packs'];
    final rawStickers = map['stickers'];
    final packs = rawPacks is List
        ? rawPacks.whereType<Map>().map((item) {
            return StickerPack.fromMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            );
          }).where((pack) => pack.slug.isNotEmpty).toList()
        : <StickerPack>[];
    final stickers = rawStickers is List
        ? rawStickers.whereType<Map>().map((item) {
            return StickerItem.fromMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            );
          }).where((item) => item.name.isNotEmpty && item.url.isNotEmpty).toList()
        : <StickerItem>[];
    final rawPreferences = map['preferences'];
    final preferences = rawPreferences is Map
        ? StickerPreferences.fromMap(
            rawPreferences.map((key, value) => MapEntry(key.toString(), value)),
          )
        : const StickerPreferences();
    return StickerCatalog(
      packs: packs,
      stickers: stickers,
      preferences: preferences,
    );
  }

  StickerPack? findPackForSticker(String rawToken) {
    final token = rawToken.trim().replaceAll('\\', '/');
    if (token.isEmpty) return null;
    final packSlug = token.split('/').first;
    for (final pack in packs) {
      if (pack.slug == packSlug) return pack;
    }
    for (final pack in packs) {
      if (pack.stickers.any((sticker) => sticker.name == token)) return pack;
    }
    return null;
  }

  List<StickerPack> get installedPacks {
    final enabled = preferences.enabledPacks.toSet();
    return packs.where((pack) =>
        enabled.contains(pack.slug) && pack.sendableStickers.isNotEmpty).toList();
  }
}
