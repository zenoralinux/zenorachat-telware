import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/app_theme.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

void main() {
  group('Zenora Light and Dark theme tokens', () {
    test('Light theme uses Telegram Day outgoing bubble colors', () {
      final colors = lightTheme.extension<ZenoraThemeColors>()!;

      expect(lightTheme.brightness, Brightness.light);
      expect(colors.outgoingBubbleGradient.colors.first,
          const Color(0xFFEFFFDE));
      expect(colors.outgoingBubbleGradient.colors.last,
          const Color(0xFFE8F9D7));
      expect(colors.outgoingBubbleText, const Color(0xFF17212B));
      expect(colors.outgoingMetadata, const Color(0xFF70B15C));
      expect(colors.outgoingReplyAccent, const Color(0xFF55AB4F));
      expect(colors.outgoingWaveform, const Color(0xFF78C272));
      expect(colors.primaryAccent, const Color(0xFF2D7ED5));
    });

    test('Light chat wallpaper uses a soft three-color gradient', () {
      final colors = lightTheme.extension<ZenoraThemeColors>()!;

      expect(colors.chatWallpaperGradient.colors, hasLength(3));
      expect(colors.chatWallpaperGradient.colors.first,
          const Color(0xFFDCEBF5));
      expect(colors.chatWallpaperGradient.colors[1],
          const Color(0xFFEAF3F8));
      expect(colors.chatWallpaperGradient.colors.last,
          const Color(0xFFDDECF4));
    });

    test('Light semantic surfaces and shared widget themes are coherent', () {
      final colors = lightTheme.extension<ZenoraThemeColors>()!;

      expect(colors.isLight, isTrue);
      expect(colors.appBackground, lightTheme.scaffoldBackgroundColor);
      expect(colors.surface, const Color(0xFFFFFFFF));
      expect(colors.surfaceSecondary, const Color(0xFFF0F5F8));
      expect(colors.primaryText, const Color(0xFF17212B));
      expect(colors.secondaryText, const Color(0xFF71808E));
      expect(colors.divider, const Color(0xFFE2E9EF));
      expect(colors.skeletonBase, const Color(0xFFE3EBF0));
      expect(colors.success, Palette.valid);
      expect(colors.popupMenuSurface, const Color(0xFFFFFFFF));
      expect(colors.dialogSurface, const Color(0xFFFFFFFF));
      expect(lightTheme.dialogTheme.backgroundColor, const Color(0xFFFFFFFF));
      expect(lightTheme.popupMenuTheme.color, const Color(0xFFFFFFFF));
      expect(lightTheme.datePickerTheme.backgroundColor, const Color(0xFFFFFFFF));
      expect(lightTheme.bottomSheetTheme.backgroundColor, const Color(0xFFFFFFFF));
      expect(lightTheme.snackBarTheme.behavior, SnackBarBehavior.floating);
    });

    test('Dark semantic surfaces remain on the existing dark palette', () {
      final colors = darkTheme.extension<ZenoraThemeColors>()!;

      expect(colors.isLight, isFalse);
      expect(colors.surface, Palette.trinary);
      expect(colors.primaryText, Palette.primaryText);
      expect(colors.secondaryText, Palette.accentText);
      expect(colors.skeletonBase, Palette.quaternary.withOpacity(0.72));
      expect(darkTheme.dialogTheme.backgroundColor, Palette.secondary);
      expect(darkTheme.popupMenuTheme.color, Palette.secondary);
    });

    test('Dark theme keeps the current Zenora outgoing gradient', () {
      final colors = darkTheme.extension<ZenoraThemeColors>()!;

      expect(darkTheme.brightness, Brightness.dark);
      expect(colors.primaryAccent, const Color(0xFF6EB2EF));
      expect(colors.outgoingBubbleGradient.colors, const <Color>[
        Color(0xFF8B83E9),
        Color(0xFF607DEB),
        Color(0xFF398FE4),
      ]);
    });

    test('Light and Dark expose distinct incoming and composer surfaces', () {
      final light = lightTheme.extension<ZenoraThemeColors>()!;
      final dark = darkTheme.extension<ZenoraThemeColors>()!;

      expect(light.incomingBubble, const Color(0xFFFFFFFF));
      expect(light.composerSurface, const Color(0xFFFFFFFF));
      expect(dark.incomingBubble, isNot(light.incomingBubble));
      expect(dark.composerSurface, isNot(light.composerSurface));
    });
  });
}
