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

    test('resolves common reactions to local TGS assets', () {
      for (final emoji in <String>[
        '🔥', '👍', '👎', '😂', '😍', '😭', '🥰',
        '🤔', '👏', '💯', '🎉', '😢', '😡', '🙏',
      ]) {
        expect(
          ZenoraReactionAssetCatalog.animationFor(emoji),
          startsWith('assets/tgs/reactions/'),
          reason: 'Missing local animation for $emoji',
        );
      }
      expect(ZenoraReactionAssetCatalog.supportedEmojis, hasLength(15));
    });

    test('keeps Telegram reaction effect separate from emoji animation', () {
      final assets = ZenoraReactionAssetCatalog.forEmoji('🔥');
      expect(assets.activate, 'assets/tgs/reactions/fire.tgs');
      expect(assets.appear, assets.activate);
      expect(assets.around, assets.activate);
      expect(assets.effect, 'assets/json/telegram_custom_emoji_reaction.json');
    });

    test('unknown emojis retain effect fallback without a fake TGS path', () {
      final assets = ZenoraReactionAssetCatalog.forEmoji('🪿');
      expect(assets.activate, isNull);
      expect(assets.effect, isNotNull);
    });
  });
}
