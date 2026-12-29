import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/composer_panel_policy.dart';

void main() {
  group('composerPickerKeyboardIcon', () {
    test('uses the icon associated with the selected picker tab', () {
      expect(composerPickerKeyboardIcon(ComposerPickerTab.emoji), Icons.emoji_emotions_outlined);
      expect(composerPickerKeyboardIcon(ComposerPickerTab.stickers), Icons.sticky_note_2_outlined);
      expect(composerPickerKeyboardIcon(ComposerPickerTab.gif), Icons.gif_box_outlined);
    });
  });

  group('composerPickerTransitionAsset', () {
    test('maps each picker tab to its keyboard-opening animation', () {
      expect(composerPickerTransitionAsset(ComposerPickerTab.emoji, openingPicker: true), 'assets/json/smile_to_keyboard.json');
      expect(composerPickerTransitionAsset(ComposerPickerTab.stickers, openingPicker: true), 'assets/json/sticker_to_keyboard.json');
      expect(composerPickerTransitionAsset(ComposerPickerTab.gif, openingPicker: true), 'assets/json/gif_to_keyboard.json');
    });

    test('maps keyboard return to the previously selected tab', () {
      expect(composerPickerTransitionAsset(ComposerPickerTab.emoji, openingPicker: false), 'assets/json/keyboard_to_smile.json');
      expect(composerPickerTransitionAsset(ComposerPickerTab.stickers, openingPicker: false), 'assets/json/keyboard_to_sticker.json');
      expect(composerPickerTransitionAsset(ComposerPickerTab.gif, openingPicker: false), 'assets/json/keyboard_to_gif.json');
    });
  });

  group('composerPickerPanelHeight', () {
    test('keeps picker height plus remaining IME inset constant', () {
      const target = 318.0;
      for (final inset in <double>[0, 40, 120, 240, 318, 360]) {
        final panel = composerPickerPanelHeight(
          targetHeight: target,
          currentViewInsetsBottom: inset,
          maxAvailableHeight: 800,
        );
        expect(panel + inset.clamp(0.0, target), target);
      }
    });

    test('caps height to available space and handles invalid dimensions', () {
      expect(composerPickerPanelHeight(
        targetHeight: 500,
        currentViewInsetsBottom: 100,
        maxAvailableHeight: 300,
      ), 200);
      expect(composerPickerPanelHeight(
        targetHeight: 0,
        currentViewInsetsBottom: 20,
        maxAvailableHeight: 300,
      ), 0);
    });
  });
}
