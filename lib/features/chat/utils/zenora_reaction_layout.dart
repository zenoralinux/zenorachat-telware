/// Shared geometry for Telegram-parity reaction chips in message bubbles.
///
/// Values are logical pixels (dp). Keep this as the single source of truth
/// for sizing and spacing so the pill and its avatar stack cannot drift apart.
class ZenoraReactionLayout {
  ZenoraReactionLayout._();

  static const double capsuleHeight = 26;
  static const double emojiSlotSize = 20;
  static const double avatarSize = 20;
  static const double avatarOverlap = 4;
  static const double avatarAdvance = avatarSize - avatarOverlap;
  static const int maxVisibleAvatars = 3;

  static const double leadingInset = 8;
  static const double avatarTrailingInset = 3;
  static const double counterTrailingInset = 8;
  static const double emptyTrailingInset = 3;

  static const double emojiToAvatarSpacing = 4;
  static const double emojiToCounterSpacing = 2;
  static const double reactionSpacing = 4;
  static const double lineSpacing = 4;

  static double avatarOffset(int index) {
    if (index <= 0) return 0;
    final visibleIndex = index >= maxVisibleAvatars
        ? maxVisibleAvatars - 1
        : index;
    return visibleIndex * avatarAdvance;
  }

  static double avatarStackWidth(int count) {
    if (count <= 0) return 0;
    final visibleCount =
        count > maxVisibleAvatars ? maxVisibleAvatars : count;
    return avatarSize + ((visibleCount - 1) * avatarAdvance);
  }

  static double trailingInset({
    required bool hasAvatars,
    required bool hasCounter,
  }) {
    if (hasAvatars) return avatarTrailingInset;
    if (hasCounter) return counterTrailingInset;
    return emptyTrailingInset;
  }
}
