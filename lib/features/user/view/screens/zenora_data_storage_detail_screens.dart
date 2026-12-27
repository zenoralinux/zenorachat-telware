import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

export 'zenora_data_storage_usage_screens.dart'
    show ZenoraStorageUsageScreen, ZenoraDataUsageScreen;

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
