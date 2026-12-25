import 'package:flutter/gestures.dart';

/// Shared direction policy for competing full-screen Back and message Reply
/// horizontal recognizers.
///
/// LTR: Back moves right and Reply moves left.
/// RTL: Back moves left and Reply moves right.
///
/// Both recognizers use this same axis and direction decision before asking
/// the gesture arena to accept their drag. The opposite recognizer rejects
/// the pointer early, allowing the intended owner to win without cancelling
/// vertical scrolling.
class ZenoraHorizontalGesturePolicy {
  const ZenoraHorizontalGesturePolicy._();

  static const double touchSlop = 18.0;

  static bool isHorizontalIntent(Offset delta) {
    return delta.dx.abs() >= touchSlop &&
        delta.dx.abs() > delta.dy.abs();
  }

  static bool isBackDirection(
    Offset delta, {
    required bool isRtl,
  }) {
    return isRtl ? delta.dx < 0 : delta.dx > 0;
  }

  static bool isReplyDirection(
    Offset delta, {
    required bool isRtl,
  }) {
    return isRtl ? delta.dx > 0 : delta.dx < 0;
  }
}
