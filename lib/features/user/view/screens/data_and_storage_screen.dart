import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_data_storage_detail_screens.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_toggle_switch_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class DataAndStorageScreen extends ConsumerStatefulWidget {
  static const String route = '/data-and-storage';

  const DataAndStorageScreen({super.key});

  @override
  ConsumerState<DataAndStorageScreen> createState() =>
      _DataAndStorageScreenState();
}

class _DataAndStorageScreenState extends ConsumerState<DataAndStorageScreen> {
  final _manager = ZenoraDataStorageManager.instance;
  Map<String, dynamic> _settings = <String, dynamic>{};
  Map<String, int> _storage = <String, int>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  Future<void> _load() async {
    final values = await _manager.loadSettings(force: true);
    final storage = await _manager.storageUsage();
    if (!mounted) return;
    setState(() {
      _settings = values;
      _storage = storage;
      _loading = false;
    });
  }

  bool _bool(String path, [bool fallback = false]) {
    dynamic current = _settings;
    for (final part in path.split('.')) {
      if (current is! Map || !current.containsKey(part)) return fallback;
      current = current[part];
    }
    return current is bool ? current : fallback;
  }

  Future<void> _set(String path, dynamic value) async {
    await _manager.setValue(path, value);
    await _load();
  }

  int get _storageBytes =>
      _storage.values.fold<int>(0, (total, bytes) => total + bytes);

  String _size(int value) {
    if (value < 1024 * 1024) return (value / 1024).toStringAsFixed(0) + ' KB';
    return (value / (1024 * 1024)).toStringAsFixed(1) + ' MB';
  }

  Future<void> _openConnectionSettings(String network) async {
    await context.push(Routes.wifiMediaScreen, extra: network);
    await _load();
  }

  Future<void> _resetAutoDownload() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset Auto-Download Settings'),
        content: const Text(
          'Restore default automatic media download settings for mobile data, Wi-Fi and roaming?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _manager.resetAutoDownloadSettings();
    await _load();
  }

  Future<void> _clearCloudDrafts() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete All Cloud Drafts'),
        content: const Text(
          'Clear the draft text for all conversations and send the empty draft updates to your other sessions?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete drafts'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final count =
        await ref.read(chattingControllerProvider).clearAllCloudDrafts();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Queued clearing for ' + count.toString() + ' conversation drafts.')),
    );
  }

  Future<void> _openProxy() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ZenoraProxySettingsScreen(),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: const ToolbarWidget(title: 'Data and Storage'),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final auto = _map(_settings['autoDownload']);
    Map<String, dynamic> profile(String key) => _map(auto[key]);
    String profileSummary(String key) {
      final item = profile(key);
      if (item['enabled'] != true) return 'Disabled';
      final labels = <String>[];
      for (final pair in const <String, String>{
        'photos': 'Photos',
        'videos': 'Videos',
        'files': 'Files',
        'audio': 'Audio',
        'gifs': 'GIFs',
        'voice': 'Voice',
        'videoNotes': 'Video notes',
        'stories': 'Stories',
      }.entries) {
        if (item[pair.key] == true) labels.add(pair.value);
      }
      return labels.isEmpty ? 'No media selected' : labels.join(', ');
    }

    final gallery = _map(_settings['saveToGallery']);
    final autoplay = _map(_settings['autoplay']);

    return Scaffold(
      appBar: const ToolbarWidget(title: 'Data and Storage'),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SettingsSection(
            title: 'Disk and network usage',
            settingsOptions: [
              {
                'icon': Icons.storage_outlined,
                'text': 'Storage Usage',
                'trailing': _size(_storageBytes),
                'onTap': () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ZenoraStorageUsageScreen(),
                    ),
                  );
                  await _load();
                },
              },
              {
                'icon': Icons.data_usage_outlined,
                'text': 'Data Usage',
                'trailing': 'View statistics',
                'onTap': () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ZenoraDataUsageScreen(),
                  ),
                ),
              },
            ],
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Automatic Media Download',
            settingsOptions: const [],
            actions: [
              for (final network in const ['mobile', 'wifi', 'roaming'])
                SettingsToggleSwitchWidget(
                  text: network == 'mobile'
                      ? 'When using mobile data'
                      : network == 'wifi'
                          ? 'When connected to Wi-Fi'
                          : 'When roaming',
                  subtext: profileSummary(network),
                  isChecked: profile(network)['enabled'] == true,
                  onToggle: (value) => _manager
                      .setProfileValue(network, 'enabled', value)
                      .then((_) => _load()),
                  onTap: (_) => _openConnectionSettings(network),
                  oneFunction: false,
                ),
              SettingsOptionWidget(
                text: 'Reset Auto-Download Settings',
                color: Palette.error,
                showDivider: false,
                onTap: _resetAutoDownload,
              ),
            ],
            trailing:
                'Choose media types, chat categories and size limits separately for each network.',
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Save to Gallery',
            settingsOptions: const [],
            actions: [
              for (final item in const <(String, String)>[
                ('privateChats', 'Private Chats'),
                ('groups', 'Groups'),
                ('channels', 'Channels'),
              ])
                SettingsToggleSwitchWidget(
                  text: item.$2,
                  subtext: gallery[item.$1] == true ? 'On' : 'Off',
                  isChecked: gallery[item.$1] == true,
                  onToggle: (value) => _set('saveToGallery.' + item.$1, value),
                  oneFunction: true,
                  showDivider: item.$1 != 'channels',
                ),
              SettingsOptionWidget(
                text: 'Save Photos',
                trailing: gallery['photos'] == true ? 'On' : 'Off',
                onTap: () => _set(
                  'saveToGallery.photos',
                  gallery['photos'] != true,
                ),
              ),
              SettingsOptionWidget(
                text: 'Maximum Video Size',
                trailing: ((int.tryParse((gallery['maxVideoBytes'] ?? 0).toString()) ?? 0) <= 0)
                    ? 'Unlimited'
                    : ((int.tryParse((gallery['maxVideoBytes'] ?? 0).toString())! / (1024 * 1024)).round().toString() + ' MB'),
                onTap: () async {
                  final current = int.tryParse((gallery['maxVideoBytes'] ?? 0).toString()) ?? 100 * 1024 * 1024;
                  final selected = await showDialog<int>(
                    context: context,
                    builder: (context) => SimpleDialog(
                      title: const Text('Maximum Video Size'),
                      children: [
                        for (final option in const <(String, int)>[
                          ('25 MB', 25),
                          ('50 MB', 50),
                          ('100 MB', 100),
                          ('250 MB', 250),
                          ('500 MB', 500),
                          ('Unlimited', 0),
                        ])
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(
                              context,
                              option.$2 == 0 ? 0 : option.$2 * 1024 * 1024,
                            ),
                            child: Text(option.$1),
                          ),
                      ],
                    ),
                  );
                  if (selected != null) {
                    await _set('saveToGallery.maxVideoBytes', selected);
                  }
                },
                showDivider: false,
              ),
              SettingsOptionWidget(
                text: 'Save Videos',
                trailing: gallery['videos'] == true ? 'On' : 'Off',
                onTap: () => _set(
                  'saveToGallery.videos',
                  gallery['videos'] != true,
                ),
                showDivider: false,
              ),
            ],
            trailing:
                'Automatic gallery saving is separate from the in-app media cache.',
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Streaming',
            settingsOptions: const [],
            actions: [
              SettingsToggleSwitchWidget(
                text: 'Stream Videos and Audio Files',
                subtext: _settings['streamingEnabled'] == true ? 'On' : 'Off',
                isChecked: _settings['streamingEnabled'] == true,
                onToggle: (value) => _set('streamingEnabled', value),
                oneFunction: true,
                showDivider: false,
              ),
            ],
            trailing:
                'The preference is stored, but protected media playback still downloads first until the server exposes a verified authenticated byte-range contract.',
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Autoplay Media',
            settingsOptions: const [],
            actions: [
              SettingsToggleSwitchWidget(
                text: 'GIFs',
                subtext: autoplay['gifs'] == true ? 'On' : 'Off',
                isChecked: autoplay['gifs'] == true,
                onToggle: (value) => _set('autoplay.gifs', value),
              ),
              SettingsToggleSwitchWidget(
                text: 'Videos (in viewer)',
                subtext: autoplay['videos'] == true ? 'On' : 'Off',
                isChecked: autoplay['videos'] == true,
                onToggle: (value) => _set('autoplay.videos', value),
                oneFunction: true,
                showDivider: false,
              ),
            ],
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Calls',
            settingsOptions: const [],
            actions: [
              ListTile(
                title: const Text('Use Less Data for Calls'),
                trailing: DropdownButton<String>(
                  value: (_settings['callDataMode'] ?? 'never').toString(),
                  items: const [
                    DropdownMenuItem(value: 'never', child: Text('Never')),
                    DropdownMenuItem(value: 'roaming', child: Text('On Roaming')),
                    DropdownMenuItem(value: 'always', child: Text('Always')),
                  ],
                  onChanged: (value) {
                    if (value != null) _set('callDataMode', value);
                  },
                ),
              ),
            ],
            trailing:
                'Call quality controls are stored here; WebRTC bitrate adaptation is applied separately.',
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Proxy',
            settingsOptions: [
              {
                'text': 'Proxy Settings',
                'trailing': (_map(_settings['proxy'])['enabled'] == true)
                    ? 'Enabled'
                    : 'Disabled',
                'onTap': _openProxy,
              },
            ],
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            settingsOptions: [
              {
                'text': 'Delete All Cloud Drafts',
                'color': Palette.error,
                'onTap': _clearCloudDrafts,
              },
            ],
            trailing:
                'Sends an empty draft update for each conversation that currently has a saved draft.',
          ),
        ],
      ),
    );
  }
}
