import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Local Material styling for the reaction management and picker surfaces.
/// It intentionally does not alter the app-wide theme.
ThemeData zenoraReactionTheme(ThemeData base) {
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: Palette.primary,
      secondary: Palette.accent,
      surface: Palette.secondary,
      onPrimary: Palette.primaryText,
      onSurface: Palette.primaryText,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Palette.trinary,
      selectedColor: Palette.primary.withOpacity(.20),
      disabledColor: Palette.trinary.withOpacity(.55),
      labelStyle: const TextStyle(
        color: Palette.primaryText,
        fontWeight: FontWeight.w500,
      ),
      secondaryLabelStyle: const TextStyle(color: Palette.primaryText),
      side: const BorderSide(color: Palette.trinary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      showCheckmark: false,
      checkmarkColor: Palette.primaryText,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: MaterialStateProperty.resolveWith<Color?>((states) {
        return states.contains(MaterialState.selected)
            ? Palette.primaryText
            : Palette.accentText;
      }),
      trackColor: MaterialStateProperty.resolveWith<Color?>((states) {
        return states.contains(MaterialState.selected)
            ? Palette.primary.withOpacity(.55)
            : Palette.trinary;
      }),
      trackOutlineColor: MaterialStateProperty.resolveWith<Color?>((states) {
        return states.contains(MaterialState.selected)
            ? Palette.primary
            : Palette.accentText.withOpacity(.45);
      }),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.accent,
        backgroundColor: Palette.primary.withOpacity(.06),
        side: BorderSide(color: Palette.primary.withOpacity(.62)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        foregroundColor: Palette.primaryText,
        backgroundColor: Palette.primary,
        disabledForegroundColor: Palette.accentText,
        disabledBackgroundColor: Palette.trinary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Palette.accent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      ),
    ),
  );
}
