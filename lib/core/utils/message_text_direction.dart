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

  // intl's LTR classifier also accepts some neutral-only strings (for
  // example digits and emoji). Require a Unicode letter before selecting LTR,
  // so neutral-only content keeps the ambient Directionality.
  final hasUnicodeLetter =
      RegExp(r'\p{L}', unicode: true).hasMatch(text);
  if (hasUnicodeLetter && Bidi.startsWithLtr(text)) {
    return TextDirection.ltr;
  }
  return fallbackDirection;
}
