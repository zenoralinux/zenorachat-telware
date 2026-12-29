import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/emoji_picker_widget.dart';

void main() {
  group('Emoji picker composer icon parity', () {
    test('closed composer icon follows the selected panel', () {
      expect(
        EmojiPickerTab.emoji.composerIcon,
        Icons.emoji_emotions_outlined,
      );
      expect(
        EmojiPickerTab.gif.composerIcon,
        Icons.gif_box_outlined,
      );
      expect(
        EmojiPickerTab.stickers.composerIcon,
        Icons.sticky_note_2_outlined,
      );
    });

    test('each panel exposes the matching accessible label', () {
      expect(EmojiPickerTab.emoji.composerLabel, 'Emoji');
      expect(EmojiPickerTab.gif.composerLabel, 'GIF');
      expect(EmojiPickerTab.stickers.composerLabel, 'Stickers');
    });
  });
}
