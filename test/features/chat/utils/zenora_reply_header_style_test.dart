import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_reply_header_style.dart';

void main() {
  group('Zenora reply header tint', () {
    test('blends a subtle accent tint over the active surface', () {
      const accent = Color(0xFF7C3AED);
      const surface = Color(0xFF20242B);
      expect(
        zenoraReplyHeaderBackgroundColor(accent, surfaceColor: surface),
        Color.alphaBlend(accent.withOpacity(0.12), surface),
      );
    });

    test('supports the chat theme surface used by the reply composer', () {
      const accent = Color(0xFF398FE4);
      expect(
        zenoraReplyHeaderBackgroundColor(accent, surfaceColor: Palette.trinary),
        Color.alphaBlend(accent.withOpacity(0.12), Palette.trinary),
      );
    });
  });
}
