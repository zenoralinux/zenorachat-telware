import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_data_usage_service.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class DataUsageScreen extends StatefulWidget {
  static const String route = '/data-and-storage/data-usage';
  const DataUsageScreen({super.key});
  @override
  State<DataUsageScreen> createState() => _DataUsageScreenState();
}

class _DataUsageScreenState extends State<DataUsageScreen> {
  String _network = 'all';
  ZenoraDataUsageSnapshot? _snapshot;
  bool _loading = true;
  bool _resetting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final result = await ZenoraDataUsageService.instance.loadDataUsage();
      if (!mounted) return;
      setState(() { _snapshot = result; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load data usage: $error')));
    }
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reset data usage?'),
        content: Text('This clears the statistics stored on this device. It does not change your mobile data plan or Android system statistics.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text('Reset')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _resetting = true);
    await ZenoraDataUsageService.instance.resetDataUsage();
    await _load();
    if (mounted) setState(() => _resetting = false);
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot ?? ZenoraDataUsageSnapshot.fromMap(null);
    final sent = snapshot.sentFor(_network);
    final received = snapshot.receivedFor(_network);
    final sentTotal = sent.values.fold<int>(0, (total, value) => total + value);
    final receivedTotal = received.values.fold<int>(0, (total, value) => total + value);

    return Scaffold(
      appBar: const ToolbarWidget(title: 'Data Usage'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Wrap(spacing: 8, children: [
              _networkChip('all', 'All'),
              _networkChip('mobile', 'Mobile'),
              _networkChip('wifi', 'Wi-Fi'),
              _networkChip('roaming', 'Roaming'),
            ]),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: ZenoraThemeColors.of(context).surface, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total data', style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 13)),
                  const SizedBox(height: 6),
                  Text(
                    ZenoraDataUsageService.formatBytes(sentTotal + receivedTotal),
                    style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 28, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(child: _totalCell('Received', receivedTotal, Icons.south, const Color(0xFF35A66F))),
                    const SizedBox(width: 14),
                    Expanded(child: _totalCell('Sent', sentTotal, Icons.north, ZenoraThemeColors.of(context).primaryAccent)),
                  ]),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text('Usage by type', style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()))
            else
              ...zenoraUsageCategories.map((category) {
                final down = received[category] ?? 0;
                final up = sent[category] ?? 0;
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                  decoration: BoxDecoration(
                    color: ZenoraThemeColors.of(context).surface,
                    border: Border(bottom: BorderSide(color: ZenoraThemeColors.of(context).appBackground.withOpacity(0.65))),
                  ),
                  child: Row(children: [
                    Expanded(child: Text(zenoraUsageCategoryLabels[category] ?? category,
                      style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 14))),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text('↓ ' + ZenoraDataUsageService.formatBytes(down), style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 12)),
                      const SizedBox(height: 3),
                      Text('↑ ' + ZenoraDataUsageService.formatBytes(up), style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12)),
                    ]),
                  ]),
                );
              }),
            const SizedBox(height: 14),
            Text(
              'Statistics are measured by ZenoraChat on this device. HTTP requests, Socket.IO payloads and tracked media transfers are included; Android system totals, third-party app traffic and WebRTC call media are not.',
              style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: _resetting ? null : _reset,
              icon: Icon(Icons.refresh),
              label: Text(_resetting ? 'Resetting…' : 'Reset Statistics'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _networkChip(String value, String label) => ChoiceChip(
    label: Text(label),
    selected: _network == value,
    onSelected: (_) => setState(() => _network = value),
    selectedColor: ZenoraThemeColors.of(context).primaryAccent.withOpacity(0.2),
    labelStyle: TextStyle(color: _network == value ? ZenoraThemeColors.of(context).primaryText : ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
    side: BorderSide(color: _network == value ? ZenoraThemeColors.of(context).primaryAccent : ZenoraThemeColors.of(context).secondaryText.withOpacity(0.25)),
  );

  Widget _totalCell(String label, int bytes, IconData icon, Color color) => Row(children: [
    Icon(icon, size: 18, color: color),
    const SizedBox(width: 7),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12)),
      const SizedBox(height: 3),
      Text(ZenoraDataUsageService.formatBytes(bytes),
        style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 16, fontWeight: FontWeight.w600)),
    ])),
  ]);
}
