import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

final lightTheme = ThemeData.light().copyWith(
  scaffoldBackgroundColor: const Color(0xFFF4F7FA),
  colorScheme: const ColorScheme.light(
    primary: Color(0xFF2D7ED5),
    secondary: Color(0xFF5CB6E0),
    surface: Color(0xFFFFFFFF),
    onSurface: Color(0xFF17212B),
    error: Palette.error,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xFFFFFFFF),
    foregroundColor: Color(0xFF17212B),
    elevation: 0,
    surfaceTintColor: Colors.transparent,
  ),
  drawerTheme: const DrawerThemeData(
    backgroundColor: Color(0xFFFFFFFF),
    surfaceTintColor: Colors.transparent,
  ),
  cardColor: const Color(0xFFFFFFFF),
  dividerColor: const Color(0xFFE2E9EF),
  iconTheme: const IconThemeData(color: Color(0xFF6B7A89)),
  listTileTheme: const ListTileThemeData(
    textColor: Color(0xFF17212B),
    iconColor: Color(0xFF6B7A89),
    contentPadding: EdgeInsets.zero,
    dense: true,
  ),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: Color(0xFF263746),
    contentTextStyle: TextStyle(color: Colors.white),
  ),
  inputDecorationTheme: InputDecorationTheme(
    floatingLabelBehavior: FloatingLabelBehavior.always,
    contentPadding: const EdgeInsets.all(Dimensions.inputContentPadding),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputBorderWidth,
        color: Color(0xFFD4DEE7),
      ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputFocusBorderWidth,
        color: Color(0xFF2D7ED5),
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
  textTheme: ThemeData.light().textTheme.apply(
    bodyColor: const Color(0xFF17212B),
    displayColor: const Color(0xFF17212B),
  ),
  dividerTheme: const DividerThemeData(
    thickness: 0.8,
    color: Color(0xFFE2E9EF),
    space: 0,
  ),
  extensions: const <ThemeExtension<dynamic>>[
    ZenoraThemeColors.light,
  ],
);

final darkTheme = ThemeData.dark().copyWith(
  colorScheme: ThemeData.dark().colorScheme.copyWith(
    primary: Palette.accent,
    secondary: Palette.primary,
  ),
  scaffoldBackgroundColor: Palette.background,
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: Palette.trinary,
    contentTextStyle: TextStyle(color: Palette.primaryText),
  ),
  appBarTheme: const AppBarTheme(
    color: Palette.trinary,
    elevation: 0,
    surfaceTintColor: Colors.transparent,
  ),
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
      borderSide: const BorderSide(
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
  textTheme: const TextTheme(
    bodyMedium: TextStyle(
      fontSize: Dimensions.fontSizeP,
      color: Palette.accentText,
    ),
    bodySmall: TextStyle(
      fontSize: Dimensions.fontSizeSmall,
      color: Palette.accentText,
    ),
    labelMedium: TextStyle(
      fontSize: Dimensions.fontSizeSmall,
      color: Palette.primary,
    ),
    titleLarge: TextStyle(
      fontSize: Dimensions.fontSizeTitle,
      color: Palette.primary,
    ),
  ),
  dividerTheme: const DividerThemeData(
    thickness: 0.8,
    color: Palette.background,
    space: 0,
  ),
  extensions: const <ThemeExtension<dynamic>>[
    ZenoraThemeColors.dark,
  ],
);

// Keep the legacy name available for any existing importers.
final appTheme = darkTheme;
