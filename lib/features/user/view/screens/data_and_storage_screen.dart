import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/services/zenora_data_usage_service.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_toggle_switch_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class DataAndStorageScreen extends ConsumerStatefulWidget {
  static const String route = '/data-and-storage';

  const DataAndStorageScreen({super.key});

  @override
  ConsumerState<DataAndStorageScreen> createState() => _DataAndStorageScreenState();
}

class _DataAndStorageScreenState extends ConsumerState<DataAndStorageScreen> {
  bool mobileMedia = false;
  bool wifiMedia = false;
  bool roamingMedia = false;
  String _storageSummary = 'Calculating…';
  String _dataSummary = 'Calculating…';

  @override
  void initState() {
    super.initState();
    _loadAutoDownloadSettings();
    _loadUsageSummaries();
  }

  Future<void> _loadAutoDownloadSettings() async {
    final settings = await ZenoraAutoDownloadCoordinator.instance.loadSettings();
    if (!mounted) return;
    setState(() {
      mobileMedia = settings.networkEnabled['mobile'] ?? false;
      wifiMedia = settings.networkEnabled['wifi'] ?? false;
      roamingMedia = settings.networkEnabled['roaming'] ?? false;
    });
  }

  Future<void> _loadUsageSummaries() async {
    try {
      final values = await Future.wait<Object>([
        ZenoraDataUsageService.instance.loadStorageUsage(),
        ZenoraDataUsageService.instance.loadDataUsage(),
      ]);
      if (!mounted) return;
      final storage = values[0] as ZenoraStorageUsageSnapshot;
      final data = values[1] as ZenoraDataUsageSnapshot;
      setState(() {
        _storageSummary = ZenoraDataUsageService.formatBytes(storage.totalBytes);
        _dataSummary = ZenoraDataUsageService.formatBytes(data.totalBytes);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _storageSummary = 'Unavailable';
        _dataSummary = 'Unavailable';
      });
    }
  }

  Future<void> _resetAutoDownloadSettings() async {
    await ZenoraAutoDownloadCoordinator.instance.resetSettings();
    await _loadAutoDownloadSettings();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Data and Storage'),
      body: SingleChildScrollView(
        child: Column(
          children: [
            SettingsSection(
              title: 'Disk and network usage',
              settingsOptions: [],
              actions: [
                SettingsOptionWidget(
                  icon: Icons.storage_outlined,
                  text: 'Storage Usage',
                  trailing: _storageSummary,
                  onTap: () async {
                    await context.push(Routes.storageUsageScreen);
                    if (mounted) _loadUsageSummaries();
                  },
                ),
                SettingsOptionWidget(
                  icon: Icons.analytics_outlined,
                  text: 'Data Usage',
                  trailing: _dataSummary,
                  showDivider: false,
                  onTap: () async {
                    await context.push(Routes.dataUsageScreen);
                    if (mounted) _loadUsageSummaries();
                  },
                ),
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Automatic media download',
              settingsOptions: [],
              actions: [
                SettingsToggleSwitchWidget(
                  text: 'When using mobile data',
                  subtext: mobileMedia ? 'Configured' : 'Disabled',
                  isChecked: mobileMedia,
                  onToggle: (value) {
                    setState(() => mobileMedia = value);
                    unawaited(ZenoraAutoDownloadCoordinator.instance.setNetworkEnabled('mobile', value));
                  },
                  onTap: (_) => context.push(Routes.wifiMediaScreen, extra: 'mobile'),
                  oneFunction: false,
                ),
                SettingsToggleSwitchWidget(
                  text: 'When connected to Wi-Fi',
                  subtext: wifiMedia ? 'Configured' : 'Disabled',
                  isChecked: wifiMedia,
                  onToggle: (value) {
                    setState(() => wifiMedia = value);
                    unawaited(ZenoraAutoDownloadCoordinator.instance.setNetworkEnabled('wifi', value));
                  },
                  onTap: (_) => context.push(Routes.wifiMediaScreen, extra: 'wifi'),
                  oneFunction: false,
                ),
                SettingsToggleSwitchWidget(
                  text: 'When roaming',
                  subtext: roamingMedia ? 'Configured' : 'Disabled',
                  isChecked: roamingMedia,
                  onToggle: (value) {
                    setState(() => roamingMedia = value);
                    unawaited(ZenoraAutoDownloadCoordinator.instance.setNetworkEnabled('roaming', value));
                  },
                  onTap: (_) => context.push(Routes.wifiMediaScreen, extra: 'roaming'),
                  oneFunction: false,
                ),
                SettingsOptionWidget(
                  text: 'Reset Auto-Download Settings',
                  color: ZenoraThemeColors.of(context).error,
                  showDivider: false,
                  onTap: _resetAutoDownloadSettings,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
