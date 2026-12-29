import 'package:flutter/material.dart';

import 'zenora_theme_controller.dart';

Future<void> showZenoraThemeModeSheet(
  BuildContext context, {
  Offset? revealOrigin,
}) async {
  final selectedMode = await showModalBottomSheet<ThemeMode>(
    context: context,
    useSafeArea: true,
    isScrollControlled: false,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (sheetContext) {
      final currentMode = ZenoraThemeController.instance.themeMode;
      final options = <(ThemeMode, IconData, String, String)>[
        (
          ThemeMode.system,
          Icons.settings_brightness_outlined,
          'Follow System',
          'Use the Android appearance setting',
        ),
        (
          ThemeMode.light,
          Icons.light_mode_outlined,
          'Light',
          'Telegram-style bright appearance',
        ),
        (
          ThemeMode.dark,
          Icons.dark_mode_outlined,
          'Dark',
          'Keep the current dark appearance',
        ),
      ];

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(sheetContext).dividerColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                title: const Text(
                  'Appearance',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Choose how Zenora chat looks'),
              ),
              for (final option in options)
                ListTile(
                  leading: Icon(
                    option.$2,
                    color: option.$1 == currentMode
                        ? Theme.of(sheetContext).colorScheme.primary
                        : Theme.of(sheetContext).iconTheme.color,
                  ),
                  title: Text(option.$3),
                  subtitle: Text(option.$4),
                  trailing: option.$1 == currentMode
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(option.$1),
                ),
            ],
          ),
        ),
      );
    },
  );

  if (selectedMode == null || !context.mounted) return;
  await ZenoraThemeController.instance.setThemeMode(
    selectedMode,
    sourceContext: context,
    globalPosition: revealOrigin,
  );
}
