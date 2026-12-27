import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_toggle_switch_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class WifiMediaScreen extends StatefulWidget {
  static const String route = '/data-and-storage/wifi';

  final String connectionType;

  const WifiMediaScreen({
    super.key,
    this.connectionType = 'wifi',
  });

  @override
  State<WifiMediaScreen> createState() => _WifiMediaScreenState();
}

class _WifiMediaScreenState extends State<WifiMediaScreen> {
  final _manager = ZenoraDataStorageManager.instance;
  Map<String, dynamic> _profile = <String, dynamic>{};
  bool _loading = true;
  double _presetValue = 1;
  String _presetName = 'custom';

  String get _network =>
      const {'mobile', 'wifi', 'roaming'}.contains(widget.connectionType)
          ? widget.connectionType
          : 'wifi';

  String get _title => _network == 'mobile'
      ? 'When using mobile data'
      : _network == 'roaming'
          ? 'When roaming'
          : 'When connected to Wi-Fi';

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
    final settings = await _manager.loadSettings(force: true);
    final auto = _map(settings['autoDownload']);
    final profile = _map(auto[_network]);
    final preset = _manager.detectAutoDownloadPreset(profile);
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _presetName = preset;
      _presetValue = preset == 'low' ? 0 : preset == 'high' ? 2 : 1;
      _loading = false;
    });
  }

  Future<void> _set(String key, dynamic value) async {
    final updated = Map<String, dynamic>.from(_profile);
    if (key.startsWith('limits.')) {
      final limits = _map(updated['limits']);
      limits[key.substring('limits.'.length)] = value;
      updated['limits'] = limits;
      updated['preset'] = _manager.detectAutoDownloadPreset(updated);
    } else {
      updated[key] = value;
      if (const <String>{
        'photos', 'videos', 'files', 'audio', 'gifs',
        'voice', 'videoNotes', 'stories',
      }.contains(key)) {
        updated['preset'] = _manager.detectAutoDownloadPreset(updated);
      }
    }
    await _manager.saveAutoDownloadProfile(_network, updated);
    await _load();
  }

  Future<void> _editLimit(String media) async {
    final limits = _map(_profile['limits']);
    final existing = int.tryParse((limits[media] ?? 0).toString()) ?? 0;
    final controller = TextEditingController(
      text: existing == 0 ? '0' : (existing / (1024 * 1024)).toStringAsFixed(1),
    );
    final value = await showDialog<double?>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Maximum ' + media + ' size'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Size in MB (0 = unlimited)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              double.tryParse(controller.text.trim()),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value < 0) return;
    final updated = Map<String, dynamic>.from(_profile);
    final updatedLimits = _map(updated['limits']);
    updatedLimits[media] = (value * 1024 * 1024).round();
    updated['limits'] = updatedLimits;
    updated['preset'] = _manager.detectAutoDownloadPreset(updated);
    await _manager.saveAutoDownloadProfile(_network, updated);
    await _load();
  }

  Future<void> _applyPreset(double value) async {
    final level = value.round();
    final preset = level == 0 ? 'low' : level == 2 ? 'high' : 'medium';
    await _manager.applyAutoDownloadPreset(_network, preset);
    await _load();
  }

  String _limitLabel(String media) {
    final limits = _map(_profile['limits']);
    final value = int.tryParse((limits[media] ?? 0).toString()) ?? 0;
    if (value == 0) return 'Unlimited';
    return 'Up to ' + (value / (1024 * 1024)).toStringAsFixed(1) + ' MB';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: const ToolbarWidget(title: 'Data and Storage'),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final media = const <(String, String)>[
      ('photos', 'Photos'),
      ('videos', 'Videos'),
      ('files', 'Files'),
      ('audio', 'Music and Audio'),
      ('gifs', 'GIFs'),
      ('voice', 'Voice Messages'),
      ('videoNotes', 'Video Messages'),
      ('stories', 'Stories'),
    ];
    return Scaffold(
      appBar: ToolbarWidget(title: _title),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SettingsSection(
            title: 'Data usage preset',
            settingsOptions: const [],
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Column(
                  children: [
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [Text('Low'), Text('Medium'), Text('High')],
                    ),
                    Slider(
                      value: _presetValue,
                      min: 0,
                      max: 2,
                      divisions: 2,
                      activeColor: Palette.primary,
                      onChanged: (value) => setState(() => _presetValue = value),
                      onChangeEnd: _applyPreset,
                    ),
                    Text(
                      _presetName == 'custom'
                          ? 'Custom settings'
                          : _presetName[0].toUpperCase() + _presetName.substring(1) + ' preset',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Automatic Download',
            settingsOptions: const [],
            actions: [
              SettingsToggleSwitchWidget(
                text: 'Enable automatic downloads',
                subtext: _profile['enabled'] == true ? 'Enabled' : 'Disabled',
                isChecked: _profile['enabled'] == true,
                onToggle: (value) => _set('enabled', value),
                oneFunction: true,
              ),
            ],
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Types of Media',
            settingsOptions: const [],
            actions: [
              for (final item in media)
                SettingsToggleSwitchWidget(
                  text: item.$2,
                  subtext: _profile[item.$1] == true
                      ? _limitLabel(item.$1)
                      : 'Off',
                  isChecked: _profile[item.$1] == true,
                  onToggle: (value) => _set(item.$1, value),
                  onTap: (_) => _editLimit(item.$1),
                  oneFunction: false,
                  showDivider: item != media.last,
                ),
            ],
            trailing:
                'Tap a media row to change its maximum download size. A limit of 0 means no size limit.',
          ),
          const SizedBox(height: Dimensions.sectionGaps),
          SettingsSection(
            title: 'Chat Types',
            settingsOptions: const [],
            actions: [
              for (final item in const <(String, String)>[
                ('privateChats', 'Private Chats'),
                ('groups', 'Groups'),
                ('channels', 'Channels'),
              ])
                SettingsToggleSwitchWidget(
                  text: item.$2,
                  subtext: _profile[item.$1] == true ? 'Included' : 'Excluded',
                  isChecked: _profile[item.$1] == true,
                  onToggle: (value) => _set(item.$1, value),
                  oneFunction: true,
                  showDivider: item.$1 != 'channels',
                ),
            ],
          ),
        ],
      ),
    );
  }
}
