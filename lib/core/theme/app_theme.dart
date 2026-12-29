import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

const _lightText = Color(0xFF17212B);
const _lightMuted = Color(0xFF71808E);
const _lightSurface = Color(0xFFFFFFFF);
const _lightCanvas = Color(0xFFEAF3F8);
const _lightBorder = Color(0xFFE2E9EF);
const _telegramBlue = Color(0xFF2D7ED5);
const _zenoraGreen = Color(0xFF55AB4F);

final lightTheme = ThemeData.light().copyWith(
  brightness: Brightness.light,
  scaffoldBackgroundColor: _lightCanvas,
  colorScheme: const ColorScheme.light(
    primary: _telegramBlue,
    secondary: _zenoraGreen,
    surface: _lightSurface,
    onSurface: _lightText,
    error: Palette.error,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: _lightSurface,
    foregroundColor: _lightText,
    elevation: 0,
    surfaceTintColor: Colors.transparent,
    iconTheme: IconThemeData(color: _lightMuted),
  ),
  drawerTheme: const DrawerThemeData(
    backgroundColor: _lightSurface,
    surfaceTintColor: Colors.transparent,
  ),
  cardColor: _lightSurface,
  dividerColor: _lightBorder,
  iconTheme: const IconThemeData(color: _lightMuted),
  listTileTheme: const ListTileThemeData(
    textColor: _lightText,
    iconColor: _lightMuted,
    contentPadding: EdgeInsets.zero,
    dense: true,
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: _lightSurface,
    surfaceTintColor: Colors.transparent,
    elevation: 12,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    titleTextStyle: const TextStyle(color: _lightText, fontSize: 20, fontWeight: FontWeight.w600),
    contentTextStyle: const TextStyle(color: _lightText, fontSize: 14),
  ),
  popupMenuTheme: PopupMenuThemeData(
    color: _lightSurface,
    surfaceTintColor: Colors.transparent,
    elevation: 8,
    textStyle: const TextStyle(color: _lightText, fontSize: 14),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: _lightSurface,
    modalBackgroundColor: _lightSurface,
    surfaceTintColor: Colors.transparent,
    showDragHandle: true,
    dragHandleColor: _lightBorder,
  ),
  datePickerTheme: DatePickerThemeData(
    backgroundColor: _lightSurface,
    surfaceTintColor: Colors.transparent,
    headerBackgroundColor: const Color(0xFFF0F5F8),
    headerForegroundColor: _lightText,
    todayForegroundColor: const WidgetStatePropertyAll<Color>(_telegramBlue),
    todayBorder: const BorderSide(color: _telegramBlue),
    dayForegroundColor: const WidgetStatePropertyAll<Color>(_lightText),
    yearForegroundColor: const WidgetStatePropertyAll<Color>(_lightText),
    dayBackgroundColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
    yearBackgroundColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
    dividerColor: _lightBorder,
    cancelButtonStyle: TextButton.styleFrom(foregroundColor: _telegramBlue),
    confirmButtonStyle: TextButton.styleFrom(foregroundColor: _telegramBlue),
  ),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: Color(0xFF263746),
    contentTextStyle: TextStyle(color: Colors.white, fontSize: 14),
    behavior: SnackBarBehavior.floating,
    showCloseIcon: false,
  ),
  inputDecorationTheme: InputDecorationTheme(
    floatingLabelBehavior: FloatingLabelBehavior.always,
    contentPadding: const EdgeInsets.all(Dimensions.inputContentPadding),
    hintStyle: const TextStyle(color: _lightMuted),
    labelStyle: const TextStyle(color: _lightMuted),
    filled: true,
    fillColor: _lightSurface,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(width: Dimensions.inputBorderWidth, color: Color(0xFFD4DEE7)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(width: Dimensions.inputFocusBorderWidth, color: _telegramBlue),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(width: Dimensions.inputBorderWidth, color: Palette.error),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius),
      borderSide: const BorderSide(width: Dimensions.inputFocusBorderWidth, color: Palette.error),
    ),
    errorStyle: const TextStyle(color: Palette.error, fontWeight: FontWeight.bold),
  ),
  textTheme: ThemeData.light().textTheme.apply(bodyColor: _lightText, displayColor: _lightText),
  dividerTheme: const DividerThemeData(thickness: 0.8, color: _lightBorder, space: 0),
  switchTheme: SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? _telegramBlue : const Color(0xFFADB8C2)),
    trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? const Color(0x332D7ED5) : const Color(0xFFE1E7EC)),
  ),
  checkboxTheme: CheckboxThemeData(
    fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? _telegramBlue : Colors.transparent),
    checkColor: const WidgetStatePropertyAll<Color>(Colors.white),
    side: const BorderSide(color: _lightMuted),
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(color: _telegramBlue, linearTrackColor: _lightBorder),
  extensions: const <ThemeExtension<dynamic>>[ZenoraThemeColors.light],
);

final darkTheme = ThemeData.dark().copyWith(
  brightness: Brightness.dark,
  colorScheme: ThemeData.dark().colorScheme.copyWith(primary: Palette.accent, secondary: Palette.primary),
  scaffoldBackgroundColor: Palette.background,
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: Palette.trinary,
    contentTextStyle: TextStyle(color: Palette.primaryText),
    behavior: SnackBarBehavior.floating,
  ),
  appBarTheme: const AppBarTheme(color: Palette.trinary, elevation: 0, surfaceTintColor: Colors.transparent),
  dialogTheme: DialogThemeData(
    backgroundColor: Palette.secondary,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18))),
    titleTextStyle: TextStyle(color: Palette.primaryText, fontSize: 20, fontWeight: FontWeight.w600),
    contentTextStyle: TextStyle(color: Palette.primaryText, fontSize: 14),
  ),
  popupMenuTheme: PopupMenuThemeData(
    color: Palette.background,
    surfaceTintColor: Colors.transparent,
    elevation: 8,
    textStyle: TextStyle(color: Palette.primaryText, fontSize: 14),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: Palette.trinary,
    modalBackgroundColor: Palette.trinary,
    surfaceTintColor: Colors.transparent,
  ),
  inputDecorationTheme: InputDecorationTheme(
    floatingLabelBehavior: FloatingLabelBehavior.always,
    contentPadding: const EdgeInsets.all(Dimensions.inputContentPadding),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius), borderSide: const BorderSide(width: Dimensions.inputBorderWidth, color: Palette.accentText)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius), borderSide: const BorderSide(width: Dimensions.inputFocusBorderWidth, color: Palette.accent)),
    errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius), borderSide: const BorderSide(width: Dimensions.inputBorderWidth, color: Palette.error)),
    focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Dimensions.inputBorderRadius), borderSide: const BorderSide(width: Dimensions.inputFocusBorderWidth, color: Palette.error)),
    errorStyle: const TextStyle(color: Palette.error, fontWeight: FontWeight.bold),
  ),
  iconTheme: const IconThemeData(color: Palette.icons),
  listTileTheme: const ListTileThemeData(textColor: Palette.primaryText, iconColor: Palette.accentText, contentPadding: EdgeInsets.zero, dense: true),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(fontSize: Dimensions.fontSizeP, color: Palette.accentText),
    bodySmall: TextStyle(fontSize: Dimensions.fontSizeSmall, color: Palette.accentText),
    labelMedium: TextStyle(fontSize: Dimensions.fontSizeSmall, color: Palette.primary),
    titleLarge: TextStyle(fontSize: Dimensions.fontSizeTitle, color: Palette.primary),
  ),
  dividerTheme: const DividerThemeData(thickness: 0.8, color: Palette.background, space: 0),
  extensions: const <ThemeExtension<dynamic>>[ZenoraThemeColors.dark],
);

// Keep the legacy name available for any existing importers.
final appTheme = darkTheme;
