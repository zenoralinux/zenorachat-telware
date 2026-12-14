import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';

final appTheme = ThemeData.dark().copyWith(
  colorScheme: const ColorScheme.dark(
    primary: Palette.primary,
    secondary: Palette.accent,
    surface: Palette.secondary,
    error: Palette.error,
    onPrimary: Palette.background,
    onSecondary: Palette.primaryText,
    onSurface: Palette.primaryText,
    onError: Colors.white,
  ),
  chipTheme: ChipThemeData(
    backgroundColor: Palette.trinary,
    selectedColor: Palette.primary.withOpacity(.20),
    disabledColor: Palette.trinary.withOpacity(.55),
    labelStyle: const TextStyle(color: Palette.primaryText, fontSize: 13),
    secondaryLabelStyle: const TextStyle(color: Palette.primaryText, fontSize: 13),
    checkmarkColor: Palette.primaryText,
    side: const BorderSide(color: Palette.trinary),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    showCheckmark: false,
  ),
  switchTheme: SwitchThemeData(
    thumbColor: MaterialStateProperty.resolveWith((states) =>
      states.contains(MaterialState.selected) ? Palette.primaryText : Palette.accentText),
    trackColor: MaterialStateProperty.resolveWith((states) =>
      states.contains(MaterialState.selected) ? Palette.primary.withOpacity(.48) : Palette.inactiveSwitch.withOpacity(.35)),
    trackOutlineColor: MaterialStateProperty.all(Palette.trinary),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: Palette.accent,
      side: const BorderSide(color: Palette.trinary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      foregroundColor: Palette.background,
      backgroundColor: Palette.primary,
      disabledForegroundColor: Palette.accentText,
      disabledBackgroundColor: Palette.trinary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: Palette.accent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
  ),
  scaffoldBackgroundColor: Palette.background,
  snackBarTheme: const SnackBarThemeData(
      backgroundColor: Palette.trinary,
      contentTextStyle: TextStyle(color: Palette.primaryText)),
  appBarTheme: const AppBarTheme(color: Palette.trinary, elevation: 0),
  inputDecorationTheme: InputDecorationTheme(
    floatingLabelBehavior: FloatingLabelBehavior.always,
    contentPadding: const EdgeInsets.all(Dimensions.inputContentPadding),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
          width: Dimensions.inputBorderWidth, color: Palette.accentText),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
          width: Dimensions.inputFocusBorderWidth, color: Palette.accent),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputBorderWidth,
        color: Palette.error,
      ),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputFocusBorderWidth,
        color: Palette.error,
      ),
    ),
    errorStyle: const TextStyle(
      color: Palette.error,
      fontWeight: FontWeight.bold,
    ),
  ),
  iconTheme: const IconThemeData(color: Palette.icons),
  listTileTheme: const ListTileThemeData(
    textColor: Palette.primaryText,
    iconColor: Palette.accentText,
    contentPadding: EdgeInsets.zero,
    dense: true,
  ),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(fontSize: Dimensions.fontSizeP, color: Palette.accentText),
    bodySmall: TextStyle(fontSize: Dimensions.fontSizeSmall, color: Palette.accentText),
    labelMedium: TextStyle(fontSize: Dimensions.fontSizeSmall, color: Palette.primary),
    titleLarge: TextStyle(fontSize: Dimensions.fontSizeTitle, color: Palette.primary),
  ),
  dividerTheme: const DividerThemeData(
    thickness: 0.8,
    color: Palette.background,
    space: 0,
  ),
);
