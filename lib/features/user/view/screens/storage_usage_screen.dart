import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_data_usage_service.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class StorageUsageScreen extends StatefulWidget {
  static const String route = '/data-and-storage/storage-usage';
  const StorageUsageScreen({super.key});
  @override
  State<StorageUsageScreen> createState() => _StorageUsageScreenState();
}

class _StorageUsageScreenState extends State<StorageUsageScreen> {
  ZenoraStorageUsageSnapshot? _snapshot;
  ZenoraStorageCachePolicy _policy = const ZenoraStorageCachePolicy();
  final Set<String> _selected = <String>{};
  bool _loading = true;
  bool _clearing = false;

  static const Map<String, IconData> _icons = <String, IconData>{
    'photos': Icons.photo_outlined,
    'videos': Icons.movie_outlined,
    'voice': Icons.mic_none,
    'music': Icons.music_note_outlined,
    'files': Icons.insert_drive_file_outlined,
    'gifs': Icons.gif,
    'stickers': Icons.emoji_emotions_outlined,
    'other': Icons.folder_outlined,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final service = ZenoraDataUsageService.instance;
      await service.pruneCache();
      final values = await Future.wait<Object>([
        service.loadStorageUsage(),
        service.loadCachePolicy(),
      ]);
      if (!mounted) return;
      setState(() {
        _snapshot = values[0] as ZenoraStorageUsageSnapshot;
        _policy = values[1] as ZenoraStorageCachePolicy;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load storage usage: $error')));
    }
  }

  Future<void> _savePolicy({int? keepDays, int? maxCacheBytes}) async {
    final nextKeepDays = keepDays ?? _policy.keepDays;
    final nextMax = maxCacheBytes ?? _policy.maxCacheBytes;
    await ZenoraDataUsageService.instance.saveCachePolicy(
      keepDays: nextKeepDays,
      maxCacheBytes: nextMax,
    );
    if (!mounted) return;
    setState(() => _policy = ZenoraStorageCachePolicy(keepDays: nextKeepDays, maxCacheBytes: nextMax));
    await _load();
  }

  Future<void> _clearSelected() async {
    if (_selected.isEmpty) return;
    final names = _selected.map((key) => zenoraUsageCategoryLabels[key] ?? key).join(', ');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Clear selected cache?'),
        content: Text('Remove cached files for: ' + names + '?\nYour messages and original files stored on the Zenora server will not be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text('Clear cache')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _clearing = true);
    final deleted = await ZenoraDataUsageService.instance.clearCache(_selected);
    if (!mounted) return;
    setState(() { _clearing = false; _selected.clear(); });
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cleared ' + ZenoraDataUsageService.formatBytes(deleted))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot ?? ZenoraStorageUsageSnapshot(
      bytesByCategory: <String, int>{for (final key in _icons.keys) key: 0},
      fileCount: 0,
    );
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Storage Usage'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: ZenoraThemeColors.of(context).surface, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Cached media', style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 13)),
                const SizedBox(height: 6),
                Text(
                  ZenoraDataUsageService.formatBytes(snapshot.totalBytes),
                  style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 28, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                Text(
                  _loading ? 'Calculating…' : snapshot.fileCount.toString() + ' cached files',
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
                ),
              ]),
            ),
            const SizedBox(height: 20),
            Text('Cache by type', style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            ..._icons.entries.map((entry) {
              final bytes = snapshot.bytesByCategory[entry.key] ?? 0;
              return Container(
                color: ZenoraThemeColors.of(context).surface,
                child: CheckboxListTile(
                  value: _selected.contains(entry.key),
                  onChanged: _loading ? null : (value) => setState(() {
                    if (value == true) {
                      _selected.add(entry.key);
                    } else {
                      _selected.remove(entry.key);
                    }
                  }),
                  secondary: Icon(entry.value, color: ZenoraThemeColors.of(context).secondaryText),
                  title: Text(zenoraUsageCategoryLabels[entry.key] ?? entry.key,
                    style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 14)),
                  subtitle: Text(ZenoraDataUsageService.formatBytes(bytes),
                    style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12)),
                  controlAffinity: ListTileControlAffinity.trailing,
                  dense: true,
                  activeColor: ZenoraThemeColors.of(context).primaryAccent,
                ),
              );
            }),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              TextButton(
                onPressed: () => setState(() {
                  if (_selected.length == _icons.length) {
                    _selected.clear();
                  } else {
                    _selected..clear()..addAll(_icons.keys);
                  }
                }),
                child: Text(_selected.length == _icons.length ? 'Deselect all' : 'Select all'),
              ),
              FilledButton.tonalIcon(
                onPressed: _selected.isEmpty || _clearing || _loading ? null : _clearSelected,
                icon: Icon(Icons.delete_outline),
                label: Text(_clearing ? 'Clearing…' : 'Clear selected'),
              ),
            ]),
            const SizedBox(height: 18),
            Text('Automatic cache management', style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            _policyRow(
              title: 'Keep media',
              child: DropdownButton<int>(
                value: _policy.keepDays,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: [
                  DropdownMenuItem(value: 0, child: Text('Forever')),
                  DropdownMenuItem(value: 3, child: Text('3 days')),
                  DropdownMenuItem(value: 7, child: Text('1 week')),
                  DropdownMenuItem(value: 30, child: Text('1 month')),
                ],
                onChanged: (value) { if (value != null) _savePolicy(keepDays: value); },
              ),
            ),
            const SizedBox(height: 8),
            _policyRow(
              title: 'Maximum cache size',
              child: DropdownButton<int>(
                value: _policy.maxCacheBytes,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: [
                  DropdownMenuItem(value: 0, child: Text('Unlimited')),
                  DropdownMenuItem(value: 524288000, child: Text('500 MB')),
                  DropdownMenuItem(value: 1073741824, child: Text('1 GB')),
                  DropdownMenuItem(value: 2147483648, child: Text('2 GB')),
                ],
                onChanged: (value) { if (value != null) _savePolicy(maxCacheBytes: value); },
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Only Zenora-managed media cache folders are measured. Download caches can be cleared; upload-processing derivatives are counted but retained to protect active transfers. Message history, server uploads and in-progress partial downloads are not cleared.',
              style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _policyRow({required String title, required Widget child}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(color: ZenoraThemeColors.of(context).surface, borderRadius: BorderRadius.circular(12)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 14)),
      const SizedBox(height: 4),
      child,
    ]),
  );
}
