import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

String zenoraFormatBytes(int bytes) {
  if (bytes < 1024) return bytes.toString() + ' B';
  if (bytes < 1024 * 1024) return (bytes / 1024).toStringAsFixed(1) + ' KB';
  if (bytes < 1024 * 1024 * 1024) {
    return (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MB';
  }
  return (bytes / (1024 * 1024 * 1024)).toStringAsFixed(2) + ' GB';
}

class ZenoraStorageUsageScreen extends StatefulWidget {
  const ZenoraStorageUsageScreen({super.key});

  @override
  State<ZenoraStorageUsageScreen> createState() =>
      _ZenoraStorageUsageScreenState();
}

class _ZenoraStorageUsageScreenState extends State<ZenoraStorageUsageScreen> {
  static const Map<String, String> _labels = <String, String>{
    'photos': 'Photos',
    'videos': 'Videos',
    'files': 'Files',
    'audio': 'Music and voice messages',
    'stickers': 'Stickers',
    'previews': 'Media previews',
    'avatars': 'Avatars',
    'other': 'Other data',
  };

  final Set<String> _selected = <String>{};
  Map<String, int>? _usage;
  int _maxCacheBytes = 2 * 1024 * 1024 * 1024;
  int _keepDays = 30;
  bool _loading = true;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final manager = ZenoraDataStorageManager.instance;
    final settings = await manager.loadSettings(force: true);
    final usage = await manager.storageUsage();
    if (!mounted) return;
    setState(() {
      _usage = usage;
      _selected
        ..clear()
        ..addAll(_labels.keys);
      _maxCacheBytes = int.tryParse((settings['maxCacheBytes'] ?? 0).toString()) ??
          2 * 1024 * 1024 * 1024;
      _keepDays = int.tryParse((settings['keepMediaDays'] ?? 30).toString()) ?? 30;
      _loading = false;
    });
  }

  Future<void> _clearSelected() async {
    if (_selected.isEmpty || _clearing) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear selected cache'),
        content: const Text(
          'The selected local cache files will be removed. Media can be downloaded again from your chats.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _clearing = true);
    final removed = await ZenoraDataStorageManager.instance.clearCache(_selected);
    await _load();
    if (!mounted) return;
    setState(() => _clearing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Cleared ' + zenoraFormatBytes(removed))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage ?? <String, int>{};
    final total = usage.values.fold<int>(0, (sum, value) => sum + value);
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Storage Usage'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        zenoraFormatBytes(total),
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Local cache used by this account. Files saved to your phone gallery are not included.',
                        style: TextStyle(color: Palette.accentText),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                ..._labels.entries.map((entry) {
                  final size = usage[entry.key] ?? 0;
                  return CheckboxListTile(
                    value: _selected.contains(entry.key),
                    onChanged: (value) => setState(() {
                      if (value == true) {
                        _selected.add(entry.key);
                      } else {
                        _selected.remove(entry.key);
                      }
                    }),
                    title: Text(entry.value),
                    subtitle: Text(zenoraFormatBytes(size)),
                    activeColor: Palette.primary,
                    controlAffinity: ListTileControlAffinity.leading,
                  );
                }),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Text(
                    'Maximum Cache Size',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('512 MB'),
                          Text(zenoraFormatBytes(_maxCacheBytes)),
                        ],
                      ),
                      Slider(
                        value: _maxCacheBytes.toDouble().clamp(
                          512 * 1024 * 1024,
                          8 * 1024 * 1024 * 1024,
                        ).toDouble(),
                        min: (512 * 1024 * 1024).toDouble(),
                        max: (8 * 1024 * 1024 * 1024).toDouble(),
                        divisions: 15,
                        onChanged: (value) => setState(
                          () => _maxCacheBytes = value.round(),
                        ),
                        onChangeEnd: (value) async {
                          await ZenoraDataStorageManager.instance.setValue('maxCacheBytes', value.round());
                          await ZenoraDataStorageManager.instance.enforceGlobalCacheLimit();
                          await _load();
                        },
                      ),
                    ],
                  ),
                ),
                ListTile(
                  title: const Text('Keep Media'),
                  subtitle: const Text('Remove older cached files when cleanup runs.'),
                  trailing: DropdownButton<int>(
                    value: _keepDays,
                    items: const [
                      DropdownMenuItem(value: 3, child: Text('3 days')),
                      DropdownMenuItem(value: 7, child: Text('1 week')),
                      DropdownMenuItem(value: 30, child: Text('1 month')),
                      DropdownMenuItem(value: 90, child: Text('3 months')),
                      DropdownMenuItem(value: 0, child: Text('Forever')),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() => _keepDays = value);
                      ZenoraDataStorageManager.instance.setValue('keepMediaDays', value);
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton.icon(
                    onPressed: _clearing ? null : _clearSelected,
                    icon: _clearing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delete_outline),
                    label: const Text('Clear Selected'),
                  ),
                ),
              ],
            ),
    );
  }
}

class ZenoraDataUsageScreen extends StatefulWidget {
  const ZenoraDataUsageScreen({super.key});

  @override
  State<ZenoraDataUsageScreen> createState() => _ZenoraDataUsageScreenState();
}

class _ZenoraDataUsageScreenState extends State<ZenoraDataUsageScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = ZenoraDataStorageManager.instance.usageStatistics();
  }

  void _refresh() {
    setState(() {
      _future = ZenoraDataStorageManager.instance.usageStatistics();
    });
  }

  Future<void> _reset() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset Data Usage'),
        content: const Text('Reset all recorded data usage statistics?'),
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
    if (confirm != true) return;
    await ZenoraDataStorageManager.instance.resetUsageStatistics();
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Data Usage'),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          final since = DateTime.tryParse((data['since'] ?? '').toString())?.toLocal();
          final sent = int.tryParse((data['sent'] ?? 0).toString()) ?? 0;
          final received = int.tryParse((data['received'] ?? 0).toString()) ?? 0;
          final networks = data['networks'] is Map
              ? (data['networks'] as Map).map(
                  (key, value) => MapEntry(key.toString(), value),
                )
              : <String, dynamic>{};
          Widget stat(String title, int value) => ListTile(
                title: Text(title),
                trailing: Text(
                  zenoraFormatBytes(value),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              );
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  since == null
                      ? 'Since reset'
                      : 'Since ' + since.toString().substring(0, 16),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              stat('Total Received', received),
              stat('Total Sent', sent),
              stat('Total', sent + received),
              const Divider(),
              const ListTile(
                title: Text('Network breakdown'),
                subtitle: Text('Data captured by instrumented transfers since this version.'),
              ),
              for (final network in const ['mobile', 'wifi', 'roaming', 'other', 'unknown', 'none'])
                if (networks[network] is Map)
                  Builder(builder: (context) {
                    final values = (networks[network] as Map).map(
                      (key, value) => MapEntry(key.toString(), value),
                    );
                    final down = int.tryParse((values['received'] ?? 0).toString()) ?? 0;
                    final up = int.tryParse((values['sent'] ?? 0).toString()) ?? 0;
                    final categories = const <String>['photos', 'videos', 'files', 'audio', 'stickers'];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          title: Text(network[0].toUpperCase() + network.substring(1)),
                          subtitle: Text('Received ' + zenoraFormatBytes(down)),
                          trailing: Text('Sent ' + zenoraFormatBytes(up)),
                        ),
                        for (final category in categories)
                          if (int.tryParse((values[category] ?? 0).toString()) != null &&
                              int.parse((values[category] ?? 0).toString()) > 0)
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                              title: Text(category[0].toUpperCase() + category.substring(1)),
                              trailing: Text(zenoraFormatBytes(
                                int.tryParse((values[category] ?? 0).toString()) ?? 0,
                              )),
                            ),
                        const Divider(height: 1),
                      ],
                    );
                  }),
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'Some platform and call traffic may not be included until its transfer path reports byte counts.',
                  style: TextStyle(color: Palette.accentText),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton(
                  onPressed: _reset,
                  child: const Text('Reset Statistics'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class ZenoraProxySettingsScreen extends StatefulWidget {
  const ZenoraProxySettingsScreen({super.key});

  @override
  State<ZenoraProxySettingsScreen> createState() =>
      _ZenoraProxySettingsScreenState();
}

class _ZenoraProxySettingsScreenState extends State<ZenoraProxySettingsScreen> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '8080');
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _enabled = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final values = await ZenoraDataStorageManager.instance.proxySettings();
    if (!mounted) return;
    _host.text = (values['host'] ?? '').toString();
    _port.text = (values['port'] ?? 8080).toString();
    _username.text = (values['username'] ?? '').toString();
    _password.text = (values['password'] ?? '').toString();
    setState(() {
      _enabled = values['enabled'] == true;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final port = int.tryParse(_port.text.trim());
    if (_enabled &&
        (_host.text.trim().isEmpty || port == null || port < 1 || port > 65535)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid proxy host and port.')),
      );
      return;
    }
    try {
      await ZenoraDataStorageManager.instance.saveProxySettings(
        enabled: _enabled,
        host: _host.text,
        port: port ?? 8080,
        username: _username.text,
        password: _password.text,
      );
      await ZenoraApiClient.instance.applyStoredProxySettings();
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save proxy settings: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Proxy Settings'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Use Proxy'),
                  value: _enabled,
                  onChanged: (value) => setState(() => _enabled = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _host,
                  enabled: _enabled,
                  decoration: const InputDecoration(
                    labelText: 'Proxy Host',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _port,
                  enabled: _enabled,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Port',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _username,
                  enabled: _enabled,
                  decoration: const InputDecoration(
                    labelText: 'Username (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  enabled: _enabled,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'HTTP proxy support is enabled for Dio HTTP requests and media downloads. SOCKS5 is not supported by this transport; WebSocket and WebRTC call traffic are not routed through this proxy.',
                  style: TextStyle(color: Palette.accentText),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _save,
                  child: const Text('Save Proxy Settings'),
                ),
              ],
            ),
    );
  }
}
