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
      expect(
        catalog.packs.single.sendableStickers.single.previewUrl,
        'https://example.test/uploads/stickers/animals/cat.webp.preview.webp',
      );
      expect(catalog.preferences.favorites, ['animals/cat.webp']);
      expect(catalog.preferences.recent, ['animals/cat.webp']);
      expect(catalog.preferences.enabledPacks, ['animals']);
      expect(catalog.installedPacks.single.title, 'Animals');
      expect(catalog.findPackForSticker('animals/cat.webp')?.title, 'Animals');
    });
  });
}
