import 'package:flutter/foundation.dart';

@immutable
class ZenoraReactionAssetSet {
  const ZenoraReactionAssetSet({
    this.appear,
    this.activate,
    this.around,
    this.effect = ZenoraReactionAssetCatalog.telegramEffectAsset,
  });

  final String? appear;
  final String? activate;
  final String? around;
  final String? effect;

  bool get hasEmojiAnimation =>
      appear != null || activate != null || around != null;
}

class ZenoraReactionAssetCatalog {
  ZenoraReactionAssetCatalog._();

  static const String telegramEffectAsset =
      'assets/json/telegram_custom_emoji_reaction.json';

  static const Map<String, String> _animatedEmojiAssets = <String, String>{
    '❤': 'assets/tgs/reactions/heart.tgs',
    '🔥': 'assets/tgs/reactions/fire.tgs',
    '👍': 'assets/tgs/reactions/thumbs-up.tgs',
    '👎': 'assets/tgs/reactions/thumbs-down.tgs',
    '😂': 'assets/tgs/reactions/laugh.tgs',
    '😍': 'assets/tgs/reactions/love-eyes.tgs',
    '😭': 'assets/tgs/reactions/sobbing.tgs',
    '🥰': 'assets/tgs/reactions/smiling-hearts.tgs',
    '🤔': 'assets/tgs/reactions/thinking.tgs',
    '👏': 'assets/tgs/reactions/clap.tgs',
    '💯': 'assets/tgs/reactions/hundred.tgs',
    '🎉': 'assets/tgs/reactions/party.tgs',
    '😢': 'assets/tgs/reactions/cry.tgs',
    '😡': 'assets/tgs/reactions/angry.tgs',
    '🙏': 'assets/tgs/reactions/pray.tgs',
  };

  /// Removes presentation-only variation selectors but keeps ZWJ and
  /// skin-tone sequences intact.
  static String normalizeEmoji(String emoji) => emoji
      .trim()
      .replaceAll('\uFE0E', '')
      .replaceAll('\uFE0F', '');

  static String? animationFor(String emoji) =>
      _animatedEmojiAssets[normalizeEmoji(emoji)];

  static ZenoraReactionAssetSet forEmoji(String emoji) {
    final animation = animationFor(emoji);
    return ZenoraReactionAssetSet(
      appear: animation,
      activate: animation,
      around: animation,
      effect: telegramEffectAsset,
    );
  }

  static bool supportsAnimatedEmoji(String emoji) =>
      animationFor(emoji) != null;

  static List<String> get supportedEmojis =>
      List<String>.unmodifiable(_animatedEmojiAssets.keys);
}
