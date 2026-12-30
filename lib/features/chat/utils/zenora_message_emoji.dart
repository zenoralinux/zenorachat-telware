import 'package:flutter/material.dart';

/// True only when the complete trimmed message is one Unicode emoji grapheme.
/// This avoids turning text such as "❤️ hello" or "🔥🔥" into standalone emoji.
bool isSingleEmojiMessageText(String value) {
  final text = value.trim();
  if (text.isEmpty || text.characters.length != 1) return false;

  const emojiBases = <int>[
    0x00A9, 0x00AE, 0x203C, 0x2049, 0x2122, 0x2139,
    0x3030, 0x303D, 0x3297, 0x3299,
  ];
  for (final rune in text.runes) {
    if ((rune >= 0x1F000 && rune <= 0x1FAFF) ||
        (rune >= 0x2600 && rune <= 0x27BF) ||
        (rune >= 0x2300 && rune <= 0x23FF) ||
        (rune >= 0x2B00 && rune <= 0x2BFF) ||
        emojiBases.contains(rune) ||
        rune == 0x20E3) {
      return true;
    }
  }
  return false;
}
