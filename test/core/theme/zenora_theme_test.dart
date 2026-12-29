import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/app_theme.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

void main() {
  test('light and dark themes keep separate visual surfaces', () {
    expect(appLightTheme.brightness, Brightness.light);
    expect(appLightTheme.scaffoldBackgroundColor, const Color(0xFFFFFFFF));
    expect(appLightTheme.colorScheme.primary, const Color(0xFF3390EC));

    expect(appDarkTheme.brightness, Brightness.dark);
    expect(appDarkTheme.scaffoldBackgroundColor, const Color(0xFF151E27));
    expect(appDarkTheme.colorScheme.primary, const Color(0xFF5FA3DE));
  });

  testWidgets('legacy Palette resolves colors from the active Theme',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appLightTheme,
        home: Builder(
          builder: (context) {
            Palette.bind(context);
            return ColoredBox(
              color: Palette.background,
              child: Text(
                'light palette',
                style: TextStyle(color: Palette.primaryText),
              ),
            );
          },
        ),
      ),
    );

    expect(Palette.background, const Color(0xFFFFFFFF));
    expect(Palette.primaryText, const Color(0xFF212121));

    await tester.pumpWidget(
      MaterialApp(
        theme: appLightTheme,
        darkTheme: appDarkTheme,
        themeMode: ThemeMode.dark,
        home: Builder(
          builder: (context) {
            Palette.bind(context);
            return ColoredBox(
              color: Palette.background,
              child: Text(
                'dark palette',
                style: TextStyle(color: Palette.primaryText),
              ),
            );
          },
        ),
      ),
    );

    expect(Palette.background, const Color(0xFF151E27));
    expect(Palette.primaryText, const Color(0xFFFFFFFF));
  });
}
