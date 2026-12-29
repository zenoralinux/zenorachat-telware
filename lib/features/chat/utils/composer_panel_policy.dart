import 'package:flutter/material.dart';

enum ComposerPickerTab { emoji, stickers, gif }

IconData composerPickerKeyboardIcon(ComposerPickerTab tab) {
  return switch (tab) {
    ComposerPickerTab.emoji => Icons.emoji_emotions_outlined,
    ComposerPickerTab.stickers => Icons.sticky_note_2_outlined,
    ComposerPickerTab.gif => Icons.gif_box_outlined,
  };
}

String composerPickerTransitionAsset(
  ComposerPickerTab tab, {
  required bool openingPicker,
}) {
  final iconName = switch (tab) {
    ComposerPickerTab.emoji => 'smile',
    ComposerPickerTab.stickers => 'sticker',
    ComposerPickerTab.gif => 'gif',
  };
  final fileName = openingPicker
      ? '${iconName}_to_keyboard.json'
      : 'keyboard_to_${iconName}.json';
  return 'assets/json/$fileName';
}

/// Keeps the picker and the software keyboard occupying one shared vertical
/// budget while Android animates its IME insets.
double composerPickerPanelHeight({
  required double targetHeight,
  required double currentViewInsetsBottom,
  required double maxAvailableHeight,
}) {
  if (targetHeight <= 0 || maxAvailableHeight <= 0) return 0;
  final target = targetHeight.clamp(0.0, maxAvailableHeight).toDouble();
  final inset = currentViewInsetsBottom.clamp(0.0, target).toDouble();
  return (target - inset).clamp(0.0, target).toDouble();
}
