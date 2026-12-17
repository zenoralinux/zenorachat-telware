import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show Bidi;

/// Resolves the base direction from the first strong Unicode character.
///
/// Neutral-only paragraphs (numbers, punctuation and emoji) inherit the
/// surrounding app direction. Text content direction is intentionally
/// independent from chat bubble placement.
TextDirection resolveMessageTextDirection(
  String text,
  TextDirection fallbackDirection,
) {
  if (Bidi.startsWithRtl(text)) return TextDirection.rtl;
  if (Bidi.startsWithLtr(text)) return TextDirection.ltr;
  return fallbackDirection;
}
