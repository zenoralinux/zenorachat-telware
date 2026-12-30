import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_asset_catalog.dart';

void main() {
  group('Zenora reaction animation assets', () {
    test('normalizes presentation variation selectors', () {
      expect(
        ZenoraReactionAssetCatalog.animationFor('❤️'),
        'assets/tgs/reactions/heart.tgs',
      );
      expect(
        ZenoraReactionAssetCatalog.animationFor('❤'),
        'assets/tgs/reactions/heart.tgs',
      );
    });

    test('resolves all bundled reaction TGS assets', () {
      for (final emoji in ZenoraReactionAssetCatalog.supportedEmojis) {
        expect(
          ZenoraReactionAssetCatalog.centerAnimationFor(emoji),
          startsWith('assets/tgs/reactions/'),
          reason: 'Missing local center animation for $emoji',
        );
        expect(
          ZenoraReactionAssetCatalog.activationAnimationFor(emoji),
          isNotNull,
        );
      }
      expect(ZenoraReactionAssetCatalog.supportedEmojis, hasLength(15));
    });

    test('keeps main, around and effect animation roles separate', () {
      final assets = ZenoraReactionAssetCatalog.forEmoji('🔥');
      expect(assets.center, 'assets/tgs/reactions/fire.tgs');
      expect(assets.activate, 'assets/tgs/reactions/fire.tgs');
      expect(assets.appear, isNull);
      expect(assets.around, isNull);
      expect(assets.effect, 'assets/json/telegram_custom_emoji_reaction.json');
      expect(assets.around, isNot(assets.center));
    });

    test('all default picker emojis have an animated visual fallback', () {
      final allEmojis = defaultEmojiSet
          .expand((category) => category.emoji)
          .map((emoji) => emoji.emoji)
          .toList(growable: false);
      expect(allEmojis.length, greaterThan(1000));
      for (final emoji in allEmojis) {
        expect(
          ZenoraReactionAssetCatalog.canAnimateEmoji(emoji),
          isTrue,
          reason: 'Picker emoji has no animation path: $emoji',
        );
      }
    });

    test('allowed non-bundled emojis remain animated', () {
      expect(ZenoraReactionAssetCatalog.centerAnimationFor('😮'), isNull);
      expect(ZenoraReactionAssetCatalog.canAnimateEmoji('😮'), isTrue);
      expect(ZenoraReactionAssetCatalog.canAnimateEmoji('🪿'), isTrue);
      expect(ZenoraReactionAssetCatalog.canAnimateEmoji(' '), isFalse);
    });
  });
}
