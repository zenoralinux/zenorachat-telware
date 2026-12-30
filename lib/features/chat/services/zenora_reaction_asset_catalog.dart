import 'package:flutter/foundation.dart';

/// Animation roles are kept separate to mirror Telegram's reaction document
/// contract. When the repository only has one source TGS for an emoji,
/// [center] and [activate] intentionally share that source; the around/effect
/// layer is never substituted with the center animation.
@immutable
class ZenoraReactionAssetSet {
  const ZenoraReactionAssetSet({
    this.center,
    this.activate,
    this.appear,
    this.around,
    this.effect,
  });

  final String? center;
  final String? activate;
  final String? appear;
  final String? around;
  final String? effect;

  bool get hasEmojiAnimation => center != null || activate != null;
}

class ZenoraReactionAssetCatalog {
  ZenoraReactionAssetCatalog._();

  static const String telegramEffectAsset =
      'assets/json/telegram_custom_emoji_reaction.json';

  static const Map<String, String> _centerAssets = <String, String>{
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

  static String? centerAnimationFor(String emoji) =>
      _centerAssets[normalizeEmoji(emoji)];

  /// The current local asset set contains one dedicated animation per
  /// supported emoji. It is used for activation and for the final center
  /// appearance until separate Telegram role-specific sources are bundled.
  static String? activationAnimationFor(String emoji) =>
      centerAnimationFor(emoji);

  /// Backward-compatible alias for existing callers and tests.
  static String? animationFor(String emoji) => centerAnimationFor(emoji);

  static ZenoraReactionAssetSet forEmoji(String emoji) {
    final center = centerAnimationFor(emoji);
    return ZenoraReactionAssetSet(
      center: center,
      activate: activationAnimationFor(emoji),
      // Do not reuse the center animation as a fake around animation.
      appear: null,
      around: null,
      effect: telegramEffectAsset,
    );
  }

  /// Every non-empty Unicode emoji can be animated in the UI: dedicated TGS
  /// files are used where available and a lightweight native pulse is used
  /// for the rest of the full emoji catalogue.
  static bool canAnimateEmoji(String emoji) => normalizeEmoji(emoji).isNotEmpty;

  static bool supportsAnimatedEmoji(String emoji) =>
      centerAnimationFor(emoji) != null;

  static List<String> get supportedEmojis =>
      List<String>.unmodifiable(_centerAssets.keys);
}
