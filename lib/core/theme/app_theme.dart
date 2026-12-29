import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';

const _lightBlue = Color(0xFF3390EC);
const _lightPrimaryText = Color(0xFF212121);
const _lightSecondaryText = Color(0xFF707579);
const _lightIcon = Color(0xFF7E8791);
const _lightDivider = Color(0xFFE5E8EB);
const _lightSurface = Color(0xFFFFFFFF);
const _lightInput = Color(0xFFF2F3F5);
const _darkBackground = Color(0xFF151E27);
const _darkSurface = Color(0xFF212D3B);
const _darkText = Color(0xFFFFFFFF);
const _darkMuted = Color(0xFF7D8B99);
const _darkBlue = Color(0xFF5FA3DE);

final appLightTheme = ThemeData.light().copyWith(
  useMaterial3: false,
  colorScheme: const ColorScheme.light(
    primary: _lightBlue,
    secondary: _lightBlue,
    surface: _lightSurface,
    error: Color(0xFFD32F2F),
  ),
  scaffoldBackgroundColor: _lightSurface,
  canvasColor: _lightSurface,
  cardColor: _lightSurface,
  appBarTheme: const AppBarTheme(
    color: _lightSurface,
    foregroundColor: _lightPrimaryText,
    elevation: 0,
    iconTheme: IconThemeData(color: _lightIcon),
    actionsIconTheme: IconThemeData(color: _lightIcon),
    titleTextStyle: TextStyle(
      color: _lightPrimaryText,
      fontSize: 20,
      fontWeight: FontWeight.w500,
    ),
  ),
  drawerTheme: const DrawerThemeData(
    backgroundColor: _lightSurface,
    surfaceTintColor: Colors.transparent,
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: _lightSurface,
    surfaceTintColor: Colors.transparent,
    modalBackgroundColor: _lightSurface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
  ),
  popupMenuTheme: const PopupMenuThemeData(
    color: _lightSurface,
    surfaceTintColor: Colors.transparent,
    textStyle: TextStyle(color: _lightPrimaryText),
  ),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: Color(0xFF323232),
    contentTextStyle: TextStyle(color: Colors.white),
    behavior: SnackBarBehavior.floating,
  ),
  inputDecorationTheme: InputDecorationTheme(
    floatingLabelBehavior: FloatingLabelBehavior.always,
    contentPadding: const EdgeInsets.all(Dimensions.inputContentPadding),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputBorderWidth,
        color: _lightDivider,
      ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputFocusBorderWidth,
        color: _lightBlue,
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputBorderWidth,
        color: Color(0xFFD32F2F),
      ),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputFocusBorderWidth,
        color: Color(0xFFD32F2F),
      ),
    ),
    errorStyle: const TextStyle(
      color: Color(0xFFD32F2F),
      fontWeight: FontWeight.bold,
    ),
  ),
  iconTheme: const IconThemeData(color: _lightIcon),
  listTileTheme: const ListTileThemeData(
    textColor: _lightPrimaryText,
    iconColor: _lightIcon,
    contentPadding: EdgeInsets.zero,
    dense: true,
  ),
  textTheme: ThemeData.light().textTheme.copyWith(
    bodyMedium: const TextStyle(
      fontSize: Dimensions.fontSizeP,
      color: _lightSecondaryText,
    ),
    bodySmall: const TextStyle(
      fontSize: Dimensions.fontSizeSmall,
      color: _lightSecondaryText,
    ),
    labelMedium: const TextStyle(
      fontSize: Dimensions.fontSizeSmall,
      color: _lightBlue,
    ),
    titleLarge: const TextStyle(
      fontSize: Dimensions.fontSizeTitle,
      color: _lightPrimaryText,
    ),
  ),
  dividerTheme: const DividerThemeData(
    thickness: 0.8,
    color: _lightDivider,
    space: 0,
  ),
  bottomNavigationBarTheme: const BottomNavigationBarThemeData(
    backgroundColor: _lightSurface,
    selectedItemColor: _lightBlue,
    unselectedItemColor: _lightIcon,
    elevation: 0,
  ),
  tabBarTheme: const TabBarThemeData(
    labelColor: _lightBlue,
    unselectedLabelColor: _lightIcon,
    indicatorColor: _lightBlue,
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(
    color: _lightBlue,
    linearTrackColor: Color(0xFFE5E8EB),
  ),
);

final appDarkTheme = ThemeData.dark().copyWith(
  useMaterial3: false,
  colorScheme: ThemeData.dark().colorScheme.copyWith(
    primary: _darkBlue,
    secondary: const Color(0xFF6EB2EF),
    surface: _darkBackground,
    error: const Color(0xFFD32F2F),
  ),
  scaffoldBackgroundColor: _darkBackground,
  canvasColor: _darkBackground,
  cardColor: const Color(0xFF1D2733),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: _darkSurface,
    contentTextStyle: TextStyle(color: _darkText),
  ),
  appBarTheme: const AppBarTheme(
    color: _darkSurface,
    foregroundColor: _darkText,
    elevation: 0,
    iconTheme: IconThemeData(color: _darkText),
    actionsIconTheme: IconThemeData(color: _darkText),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: _darkSurface,
    modalBackgroundColor: _darkSurface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    floatingLabelBehavior: FloatingLabelBehavior.always,
    contentPadding: const EdgeInsets.all(Dimensions.inputContentPadding),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputBorderWidth,
        color: _darkMuted,
      ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputFocusBorderWidth,
        color: Color(0xFF6EB2EF),
      ),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputBorderWidth,
        color: Color(0xFFD32F2F),
      ),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(
        width: Dimensions.inputFocusBorderWidth,
        color: Color(0xFFD32F2F),
      ),
    ),
    errorStyle: const TextStyle(
      color: Color(0xFFD32F2F),
      fontWeight: FontWeight.bold,
    ),
  ),
  iconTheme: const IconThemeData(color: _darkText),
  listTileTheme: const ListTileThemeData(
    textColor: _darkText,
    iconColor: _darkMuted,
    contentPadding: EdgeInsets.zero,
    dense: true,
  ),
  textTheme: ThemeData.dark().textTheme.copyWith(
    bodyMedium: const TextStyle(
      fontSize: Dimensions.fontSizeP,
      color: _darkMuted,
    ),
    bodySmall: const TextStyle(
      fontSize: Dimensions.fontSizeSmall,
      color: _darkMuted,
    ),
    labelMedium: const TextStyle(
      fontSize: Dimensions.fontSizeSmall,
      color: _darkBlue,
    ),
    titleLarge: const TextStyle(
      fontSize: Dimensions.fontSizeTitle,
      color: _darkText,
    ),
  ),
  dividerTheme: const DividerThemeData(
    thickness: 0.8,
    color: _darkBackground,
    space: 0,
  ),
);

/// Backwards-compatible default for code and tests that still refer to appTheme.
final appTheme = appDarkTheme;
