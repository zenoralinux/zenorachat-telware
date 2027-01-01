import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

void main() {
  group('Zenora sticker token validation', () {
    test('accepts server pack tokens supported by message_send.php', () {
      expect(isSendableZenoraStickerToken('animals/cat.webp'), isTrue);
      expect(isSendableZenoraStickerToken('looping/hello.webm'), isTrue);
    });

    test('rejects local paths, traversal and unsupported formats', () {
      expect(isSendableZenoraStickerToken('/uploads/stickers/cat.webp'), isFalse);
      expect(isSendableZenoraStickerToken('../animals/cat.webp'), isFalse);
      expect(isSendableZenoraStickerToken('animals/../cat.webp'), isFalse);
      expect(isSendableZenoraStickerToken('animals/cat.tgs'), isFalse);
      expect(isSendableZenoraStickerToken('animals/cat.json'), isFalse);
      expect(isSendableZenoraStickerToken('cat.webp'), isFalse);
    });
  });

  group('StickerCatalog', () {
    test('installed packs exclude packs that the account has not added', () {
      final catalog = StickerCatalog.fromMap({
        'packs': [
          {
            'slug': 'animals',
            'title': 'Animals',
            'stickers': [
              {
                'name': 'animals/cat.webp',
                'display_name': 'Cat',
                'url': 'https://example.test/animals/cat.webp',
                'pack_slug': 'animals',
                'pack_title': 'Animals',
              },
            ],
          },
          {
            'slug': 'birds',
            'title': 'Birds',
            'stickers': [
              {
                'name': 'birds/owl.webp',
                'display_name': 'Owl',
                'url': 'https://example.test/birds/owl.webp',
                'pack_slug': 'birds',
                'pack_title': 'Birds',
              },
            ],
          },
        ],
        'preferences': {'enabled_packs': ['animals']},
      });

      expect(
        catalog.installedPacks.map((pack) => pack.slug).toList(),
        ['animals'],
      );
      expect(catalog.installedPacks.single.previewSticker?.name,
          'animals/cat.webp');
    });

    test('preview sticker prefers a sendable sticker in the pack', () {
      final pack = StickerPack.fromMap({
        'slug': 'animals',
        'title': 'Animals',
        'stickers': [
          {
            'name': 'animals/unsupported.tgs',
            'display_name': 'Unsupported',
            'url': 'https://example.test/animals/unsupported.tgs',
            'pack_slug': 'animals',
            'pack_title': 'Animals',
          },
          {
            'name': 'animals/cat.webp',
            'display_name': 'Cat',
            'url': 'https://example.test/animals/cat.webp',
            'pack_slug': 'animals',
            'pack_title': 'Animals',
          },
        ],
      });

      expect(pack.previewSticker?.name, 'animals/cat.webp');
    });
    test('parses packs and account preferences returned by Zenora Web', () {
      final catalog = StickerCatalog.fromMap({
        'packs': [
          {
            'slug': 'animals',
            'title': 'Animals',
            'stickers': [
              {
                'name': 'animals/cat.webp',
                'display_name': 'Cat',
                'url': 'https://example.test/uploads/stickers/animals/cat.webp',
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
            'pack_slug': 'animals',
            'pack_title': 'Animals',
          },
        ],
        'preferences': {
          'favorites': ['animals/cat.webp'],
          'recent': ['animals/cat.webp'],
          'enabled_packs': ['animals'],
        },
      });

      expect(catalog.packs.single.slug, 'animals');
      expect(catalog.packs.single.sendableStickers.single.name, 'animals/cat.webp');
      expect(catalog.preferences.favorites, ['animals/cat.webp']);
      expect(catalog.preferences.recent, ['animals/cat.webp']);
      expect(catalog.preferences.enabledPacks, ['animals']);
      expect(catalog.installedPacks.single.title, 'Animals');
      expect(catalog.findPackForSticker('animals/cat.webp')?.title, 'Animals');
    });
  });
}
