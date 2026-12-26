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

Future<void> _writeCatalog(
  Directory supportDirectory, {
  required String accountScope,
  required String url,
  required String previewUrl,
}) async {
  final cacheDirectory = Directory('${supportDirectory.path}/zenora-stickers');
  await cacheDirectory.create(recursive: true);
  final cacheFile = File(
    '${cacheDirectory.path}/catalog-v2-$accountScope.json',
  );
  await cacheFile.writeAsString(jsonEncode({
    'version': 2,
    'account_scope': accountScope,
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
              'url': url,
              'preview_url': previewUrl,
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
          'url': url,
          'preview_url': previewUrl,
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory supportDirectory;
  late PathProviderPlatform previousPlatform;

  setUp(() async {
    previousPlatform = PathProviderPlatform.instance;
    supportDirectory =
        await Directory.systemTemp.createTemp('zenora-sticker-catalog-');
    PathProviderPlatform.instance =
        _TestPathProviderPlatform(supportDirectory.path);
  });

  tearDown(() async {
    PathProviderPlatform.instance = previousPlatform;
    if (await supportDirectory.exists()) {
      await supportDirectory.delete(recursive: true);
    }
  });

  test('loads the last complete account catalogue without an API request', () async {
    await _writeCatalog(
      supportDirectory,
      accountScope: 'unit-test-user',
      url: 'https://example.test/uploads/stickers/animals/cat.webp',
      previewUrl:
          'https://example.test/uploads/stickers/animals/cat.webp.preview.webp',
    );

    final catalog = await StickerRepository(
      accountIdProvider: () => 'unit-test-user',
    ).loadCachedCatalog();

    expect(catalog, isNotNull);
    expect(catalog!.packs.single.slug, 'animals');
    expect(
      catalog.packs.single.previewSticker?.previewUrl,
      'https://example.test/uploads/stickers/animals/cat.webp.preview.webp',
    );
    expect(catalog.preferences.favorites, ['animals/cat.webp']);
    expect(catalog.preferences.recent, ['animals/cat.webp']);
    expect(catalog.installedPacks.single.slug, 'animals');
  });

  test('resolves cached relative media URLs without dotenv or API initialization', () async {
    await _writeCatalog(
      supportDirectory,
      accountScope: 'relative-user',
      url: 'uploads/stickers/animals/cat.webp',
      previewUrl: 'uploads/stickers/animals/cat.webp.preview.webp',
    );

    final catalog = await StickerRepository(
      accountIdProvider: () => 'relative-user',
    ).loadCachedCatalog();

    expect(
      catalog?.stickers.single.url,
      'https://miladalizadw.ir/telegram/uploads/stickers/animals/cat.webp',
    );
    expect(
      catalog?.stickers.single.previewUrl,
      'https://miladalizadw.ir/telegram/uploads/stickers/animals/cat.webp.preview.webp',
    );
  });

  test('does not expose one account catalogue to another account', () async {
    await _writeCatalog(
      supportDirectory,
      accountScope: 'account-a',
      url: 'https://example.test/uploads/stickers/animals/cat.webp',
      previewUrl: '',
    );

    final accountA = await StickerRepository(
      accountIdProvider: () => 'account-a',
    ).loadCachedCatalog();
    final accountB = await StickerRepository(
      accountIdProvider: () => 'account-b',
    ).loadCachedCatalog();

    expect(accountA, isNotNull);
    expect(accountB, isNull);
  });

  test('migrates the shared v1 pack catalogue without copying unscoped preferences', () async {
    final cacheDirectory = Directory('${supportDirectory.path}/zenora-stickers');
    await cacheDirectory.create(recursive: true);
    final legacyFile = File('${cacheDirectory.path}/catalog-v1.json');
    await legacyFile.writeAsString(jsonEncode({
      'version': 1,
      'saved_at': '2026-12-25T12:00:00Z',
      'pending_preferences': true,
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

    final catalog = await StickerRepository(
      accountIdProvider: () => 'account-b',
    ).loadCachedCatalog();

    expect(catalog, isNotNull);
    expect(catalog!.packs.single.slug, 'animals');
    expect(catalog.stickers.single.name, 'animals/cat.webp');
    expect(catalog.preferences.favorites, isEmpty);
    expect(catalog.preferences.recent, isEmpty);
    expect(catalog.preferences.enabledPacks, isEmpty);

    final migratedFile = File(
      '${cacheDirectory.path}/catalog-v2-account-b.json',
    );
    expect(await migratedFile.exists(), isTrue);
    final migratedPayload =
        jsonDecode(await migratedFile.readAsString()) as Map;
    expect(migratedPayload['account_scope'], 'account-b');
    expect(migratedPayload['pending_preferences'], isFalse);
  });

}