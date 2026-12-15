import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';

ThemeData get appTheme {
  final base = ThemeData.dark();
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: Palette.accent,
      secondary: Palette.accent,
    ),
    primaryColor: Palette.accent,
    scaffoldBackgroundColor: Palette.background,
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Palette.trinary,
      contentTextStyle: TextStyle(color: Palette.primaryText),
    ),
    appBarTheme: const AppBarTheme(color: Palette.trinary, elevation: 0),
    inputDecorationTheme: InputDecorationTheme(
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.all(Dimensions.inputContentPadding),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
        borderSide: const BorderSide(
          width: Dimensions.inputBorderWidth,
          color: Palette.accentText,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
        borderSide: BorderSide(
          width: Dimensions.inputFocusBorderWidth,
          color: Palette.accent,
        ),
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
    textTheme: base.textTheme.copyWith(
      bodyMedium: const TextStyle(
        fontSize: Dimensions.fontSizeP,
        color: Palette.accentText,
      ),
      bodySmall: const TextStyle(
        fontSize: Dimensions.fontSizeSmall,
        color: Palette.accentText,
      ),
      labelMedium: TextStyle(
        fontSize: Dimensions.fontSizeSmall,
        color: Palette.accent,
      ),
      titleLarge: TextStyle(
        fontSize: Dimensions.fontSizeTitle,
        color: Palette.accent,
      ),
    ),
    dividerTheme: const DividerThemeData(
      thickness: 0.8,
      color: Palette.background,
      space: 0,
    ),
  );
}
