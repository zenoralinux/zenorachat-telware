import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform(this.supportPath);

  final String supportPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory supportDirectory;
  late PathProviderPlatform previousPlatform;

  setUp(() async {
    previousPlatform = PathProviderPlatform.instance;
    supportDirectory = await Directory.systemTemp.createTemp('zenora-sticker-catalog-');
    PathProviderPlatform.instance = _TestPathProviderPlatform(supportDirectory.path);
  });

  tearDown(() async {
    PathProviderPlatform.instance = previousPlatform;
    if (await supportDirectory.exists()) {
      await supportDirectory.delete(recursive: true);
    }
  });

  test('loads the last complete sticker catalog without making an API request', () async {
    final cacheDirectory = Directory('${supportDirectory.path}/zenora-stickers');
    await cacheDirectory.create(recursive: true);
    final cacheFile = File('${cacheDirectory.path}/catalog-v1.json');
    await cacheFile.writeAsString(jsonEncode({
      'version': 1,
      'saved_at': '2026-12-26T12:00:00Z',
      'pending_preferences': false,
      'catalog': {
        'packs': [
          {
            'slug': 'animals',
            'title': 'Animals',
            'stickers': [
              {
                'name': 'animals/cat.webp',
                'display_name': 'Cat',
                'url': 'https://example.test/uploads/stickers/animals/cat.webp',
                'preview_url': 'https://example.test/uploads/stickers/animals/cat.webp.preview.webp',
                'pack_slug': 'animals',
                'pack_title': 'Animals',
              },
            ],
          },
        ],
        'stickers': [
          {
            'name': 'animals/cat.webp',
            'display_name': 'Cat',
            'url': 'https://example.test/uploads/stickers/animals/cat.webp',
            'preview_url': 'https://example.test/uploads/stickers/animals/cat.webp.preview.webp',
            'pack_slug': 'animals',
            'pack_title': 'Animals',
          },
        ],
        'preferences': {
          'favorites': ['animals/cat.webp'],
          'recent': ['animals/cat.webp'],
          'enabled_packs': ['animals'],
        },
      },
    }), flush: true);

    final catalog = await StickerRepository().loadCachedCatalog();

    expect(catalog, isNotNull);
    expect(catalog!.packs.single.slug, 'animals');
    expect(catalog.packs.single.previewSticker?.previewUrl,
        'https://example.test/uploads/stickers/animals/cat.webp.preview.webp');
    expect(catalog.preferences.favorites, ['animals/cat.webp']);
    expect(catalog.installedPacks.single.slug, 'animals');
  });
}
