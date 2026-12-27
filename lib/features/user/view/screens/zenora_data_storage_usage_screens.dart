import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';

const _background = Color(0xFF000000);
const _card = Color(0xFF181818);
const _muted = Color(0xFF767676);
const _purple = Color(0xFF996BE1);
const _divider = Color(0xFF303030);

const _videos = Color(0xFF60A6FC);
const _documents = Color(0xFF48C64A);
const _messages = Color(0xFFE4B832);
const _music = Color(0xFFA56BE6);
const _photos = Color(0xFF438DE9);
const _voice = Color(0xFFB05DDB);
const _profilePhotos = Color(0xFF49C8C5);
const _stickers = Color(0xFFEF8D35);
const _stories = Color(0xFFE65353);
const _misc = Color(0xFF8A76D9);

String zenoraFormatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final decimals = unit == 0 ? 0 : (unit == 1 ? 1 : 2);
  return value.toStringAsFixed(decimals) + ' ' + units[unit];
}

String _shortBytes(int bytes) {
  if (bytes <= 0) return '0';
  if (bytes >= 1024 * 1024 * 1024) return (bytes / (1024 * 1024 * 1024)).toStringAsFixed(1);
  if (bytes >= 1024 * 1024) return (bytes / (1024 * 1024)).toStringAsFixed(1);
  return (bytes / 1024).toStringAsFixed(0);
}

String _unitForBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return 'GB';
  if (bytes >= 1024 * 1024) return 'MB';
  return 'KB';
}

int _asInt(dynamic value) => int.tryParse((value ?? 0).toString()) ?? 0;

Map<String, dynamic> _asMap(dynamic value) {
  if (value is! Map) return <String, dynamic>{};
  return value.map((key, item) => MapEntry(key.toString(), item));
}

class _UsageSlice {
  const _UsageSlice(this.key, this.label, this.bytes, this.color);
  final String key;
  final String label;
  final int bytes;
  final Color color;
}

class _ZenoraDonut extends StatelessWidget {
  const _ZenoraDonut({
    required this.slices,
    required this.totalBytes,
    this.diameter = 232,
    this.centerTop,
    this.centerBottom,
  });

  final List<_UsageSlice> slices;
  final int totalBytes;
  final double diameter;
  final String? centerTop;
  final String? centerBottom;

  @override
  Widget build(BuildContext context) {
    final safeTotal = totalBytes <= 0 ? 1 : totalBytes;
    return SizedBox(
      width: diameter,
      height: diameter,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(diameter),
            painter: _ZenoraDonutPainter(slices: slices, total: safeTotal),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                centerTop ?? _shortBytes(totalBytes),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 37,
                  height: 1.05,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -1,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                centerBottom ?? _unitForBytes(totalBytes),
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ZenoraDonutPainter extends CustomPainter {
  _ZenoraDonutPainter({required this.slices, required this.total});
  final List<_UsageSlice> slices;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 7;
    const stroke = 31.0;
    final rect = Rect.fromCircle(center: center, radius: radius - stroke / 2);
    final backgroundPaint = Paint()
      ..color = const Color(0xFF242424)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius - stroke / 2, backgroundPaint);

    final visible = slices.where((slice) => slice.bytes > 0).toList();
    final sum = visible.fold<int>(0, (value, slice) => value + slice.bytes);
    if (sum <= 0) return;
    var start = -math.pi / 2;
    const gap = 0.018;
    for (final slice in visible) {
      final sweep = 2 * math.pi * slice.bytes / sum;
      final paint = Paint()
        ..color = slice.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      final paintedSweep = math.max(0.0, sweep - gap).toDouble();
      canvas.drawArc(rect, start, paintedSweep, false, paint);
      if (sweep > 0.24) {
        final mid = start + sweep / 2;
        final labelRadius = radius - stroke / 2;
        final position = center + Offset(math.cos(mid) * labelRadius, math.sin(mid) * labelRadius);
        final percentage = (slice.bytes * 100 / sum).round();
        final painter = TextPainter(
          text: TextSpan(
            text: '$percentage%',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              shadows: [Shadow(color: Colors.black45, blurRadius: 2)],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(canvas, position - Offset(painter.width / 2, painter.height / 2));
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _ZenoraDonutPainter oldDelegate) =>
      oldDelegate.slices != slices || oldDelegate.total != total;
}

class _ZenoraScreenAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _ZenoraScreenAppBar({required this.title, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      toolbarHeight: 64,
      backgroundColor: _background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      automaticallyImplyLeading: false,
      leadingWidth: 72,
      leading: Padding(
        padding: const EdgeInsets.only(left: 14, top: 4, bottom: 4),
        child: Material(
          color: const Color(0xFF191919),
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back, color: Colors.white, size: 25),
          ),
        ),
      ),
      title: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white)),
      actions: actions,
    );
  }
}

class _NetworkTabs extends StatelessWidget {
  const _NetworkTabs({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const options = <(String, String)>[
      ('all', 'All'), ('mobile', 'Mobile'), ('wifi', 'Wi-Fi'), ('roaming', 'Roaming'),
    ];
    return Container(
      height: 51,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(28)),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => onChanged(option.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == option.$1 ? const Color(0xFF302A38) : Colors.transparent,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    option.$2,
                    style: TextStyle(
                      color: value == option.$1 ? _purple : const Color(0xFF9D9D9D),
                      fontSize: 15,
                      fontWeight: value == option.$1 ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.title,
    required this.bytes,
    required this.percent,
    required this.color,
    required this.icon,
    this.expanded = false,
    this.onTap,
    this.leading,
    this.trailingWidget,
  });

  final String title;
  final int bytes;
  final double percent;
  final Color color;
  final IconData icon;
  final bool expanded;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget? trailingWidget;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 67,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 17),
            child: Row(
              children: [
                leading ??
                    Container(
                      width: 39,
                      height: 39,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      child: Icon(icon, size: 21, color: Colors.white),
                    ),
                const SizedBox(width: 14),
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 16)),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        percent < 1 && percent > 0 ? '<1.0%' : '${percent.round()}%',
                        style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 13),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 4),
                        Icon(expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                          color: const Color(0xFFCACACA), size: 20),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                trailingWidget ??
                    Text(zenoraFormatBytes(bytes),
                      style: const TextStyle(color: _purple, fontSize: 15, fontWeight: FontWeight.w500,
                        fontFeatures: [FontFeature.tabularFigures()])),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.title, required this.bytes, this.indent = 70});
  final String title;
  final int bytes;
  final double indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(indent, 0, 17, 0),
      child: SizedBox(
        height: 43,
        child: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(color: Color(0xFFD4D4D4), fontSize: 14))),
            Text(zenoraFormatBytes(bytes), style: const TextStyle(color: _purple, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(20)),
      child: Column(
        children: [
          for (var index = 0; index < children.length; index++) ...[
            if (index > 0)
              const Padding(
                padding: EdgeInsets.only(left: 78),
                child: Divider(height: 1, thickness: 0.7, color: _divider),
              ),
            children[index],
          ],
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
  final _manager = ZenoraDataStorageManager.instance;
  late Future<Map<String, dynamic>> _future;
  String _network = 'all';
  final Set<String> _expanded = <String>{};

  @override
  void initState() {
    super.initState();
    _future = _manager.usageStatistics();
  }

  void _refresh() {
    setState(() => _future = _manager.usageStatistics());
  }

  Future<void> _reset() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _card,
        title: const Text('Reset Statistics', style: TextStyle(color: Colors.white)),
        content: const Text('Reset all recorded data usage statistics for this account?',
          style: TextStyle(color: Color(0xFFB8B8B8))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset', style: TextStyle(color: Color(0xFFE87979)))),
        ],
      ),
    );
    if (confirm != true) return;
    await _manager.resetUsageStatistics();
    if (mounted) _refresh();
  }

  Map<String, dynamic> _selectedNetworkData(Map<String, dynamic> data) {
    final networks = _asMap(data['networks']);
    final selected = <Map<String, dynamic>>[];
    if (_network == 'all') {
      for (final key in const ['mobile', 'wifi', 'roaming', 'other', 'unknown', 'none']) {
        if (networks[key] is Map) selected.add(_asMap(networks[key]));
      }
    } else if (networks[_network] is Map) {
      selected.add(_asMap(networks[_network]));
    }

    var sent = 0;
    var received = 0;
    final categories = <String, Map<String, int>>{};
    for (final network in selected) {
      sent += _asInt(network['sent']);
      received += _asInt(network['received']);
      final nested = _asMap(network['categories']);
      if (nested.isNotEmpty) {
        for (final entry in nested.entries) {
          final category = _normalizeDataCategory(entry.key);
          final value = _asMap(entry.value);
          final target = categories.putIfAbsent(category, () => <String, int>{'sent': 0, 'received': 0});
          target['sent'] = (target['sent'] ?? 0) + _asInt(value['sent']);
          target['received'] = (target['received'] ?? 0) + _asInt(value['received']);
        }
      } else {
        for (final key in const ['videos','documents','files','messages','music','audio','photos','voiceMessages','voice','stickers','stories','other']) {
          final bytes = _asInt(network[key]);
          if (bytes <= 0) continue;
          final category = _normalizeDataCategory(key);
          final target = categories.putIfAbsent(category, () => <String, int>{'sent': 0, 'received': 0});
          target['received'] = (target['received'] ?? 0) + bytes;
        }
      }
    }
    return <String, dynamic>{'sent': sent, 'received': received, 'categories': categories};
  }

  String _normalizeDataCategory(String value) {
    switch (value.toLowerCase()) {
      case 'video': case 'videos': case 'gif': case 'gifs': case 'video_note': return 'videos';
      case 'file': case 'files': case 'document': case 'documents': return 'documents';
      case 'audio': case 'music': return 'music';
      case 'voice': case 'voice_message': case 'voice_messages': case 'voicemessages': return 'voiceMessages';
      case 'photo': case 'image': case 'images': return 'photos';
      case 'sticker': case 'emoji': return 'stickers';
      case 'story': return 'stories';
      case 'message': case 'text': return 'messages';
      default: return value == 'other' ? 'other' : value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: _ZenoraScreenAppBar(
        title: 'Data Usage',
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _refresh,
            icon: const Icon(Icons.refresh, color: Colors.white)),
          const SizedBox(width: 7),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator(color: _purple));
          }
          if (snapshot.hasError) {
            return Center(child: TextButton(onPressed: _refresh,
              child: const Text('Could not load statistics. Tap to retry.')));
          }
          final data = snapshot.data ?? <String, dynamic>{};
          final usage = _selectedNetworkData(data);
          final sent = _asInt(usage['sent']);
          final received = _asInt(usage['received']);
          final total = sent + received;
          final categoryMap = _asMap(usage['categories']);
          const definitions = <(String, String, Color, IconData)>[
            ('videos', 'Videos', _videos, Icons.videocam_rounded),
            ('documents', 'Documents', _documents, Icons.insert_drive_file_rounded),
            ('messages', 'Messages', _messages, Icons.chat_bubble_rounded),
            ('music', 'Music', _music, Icons.music_note_rounded),
            ('photos', 'Photos', _photos, Icons.image_rounded),
            ('voiceMessages', 'Voice messages', _voice, Icons.mic_rounded),
            ('stickers', 'Stickers & Emoji', _stickers, Icons.emoji_emotions_rounded),
            ('stories', 'Stories', _stories, Icons.auto_awesome_rounded),
            ('other', 'Other', _misc, Icons.more_horiz_rounded),
          ];
          final slices = definitions.map((item) {
            final values = _asMap(categoryMap[item.$1]);
            return _UsageSlice(item.$1, item.$2,
              _asInt(values['sent']) + _asInt(values['received']), item.$3);
          }).where((item) => item.bytes > 0).toList();
          final since = DateTime.tryParse((data['since'] ?? '').toString())?.toLocal();
          return RefreshIndicator(
            color: _purple,
            backgroundColor: _card,
            onRefresh: () async => _refresh(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
              children: [
                _NetworkTabs(
                  value: _network,
                  onChanged: (value) => setState(() {
                    _network = value;
                    _expanded.clear();
                  }),
                ),
                const SizedBox(height: 24),
                Center(child: _ZenoraDonut(slices: slices, totalBytes: total)),
                const SizedBox(height: 20),
                Center(
                  child: Text(
                    since == null
                        ? 'Your network usage since statistics were enabled'
                        : 'Your network usage since ${_dateLabel(since)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 20),
                _SectionCard(
                  children: [
                    for (final item in definitions)
                      Builder(builder: (context) {
                        final values = _asMap(categoryMap[item.$1]);
                        final bytes = _asInt(values['sent']) + _asInt(values['received']);
                        if (bytes <= 0) return const SizedBox.shrink();
                        final expanded = _expanded.contains(item.$1);
                        return Column(
                          children: [
                            _CategoryTile(
                              title: item.$2,
                              bytes: bytes,
                              percent: total > 0 ? bytes * 100 / total : 0,
                              color: item.$3,
                              icon: item.$4,
                              expanded: expanded,
                              onTap: () => setState(() {
                                if (expanded) {
                                  _expanded.remove(item.$1);
                                } else {
                                  _expanded.add(item.$1);
                                }
                              }),
                            ),
                            if (expanded) ...[
                              _DetailLine(title: 'Data sent', bytes: _asInt(values['sent'])),
                              _DetailLine(title: 'Data received', bytes: _asInt(values['received'])),
                              const SizedBox(height: 6),
                            ],
                          ],
                        );
                      }),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 26),
                  child: Text(
                    'Tap a category to see its sent and received data. Statistics are recorded by transfers handled by ZenoraChat.',
                    style: TextStyle(color: _muted, fontSize: 13, height: 1.4),
                  ),
                ),
                Container(
                  decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(20)),
                  padding: const EdgeInsets.fromLTRB(20, 19, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Total network usage',
                        style: TextStyle(color: _purple, fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      _TotalTransferRow(title: 'Data sent', bytes: sent,
                        color: const Color(0xFF438DE9), icon: Icons.upload_rounded),
                      const Divider(height: 1, color: _divider),
                      _TotalTransferRow(title: 'Data received', bytes: received,
                        color: _documents, icon: Icons.download_rounded),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 14, 15, 12),
                  child: Text(
                    since == null
                        ? 'Statistics start from the first recorded transfer.'
                        : 'Your network usage since ${_dateLabel(since)}',
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                ),
                Container(
                  decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(18)),
                  child: ListTile(
                    onTap: _reset,
                    title: const Text('Reset Statistics',
                      style: TextStyle(color: Color(0xFFE87979), fontSize: 16)),
                    trailing: const Icon(Icons.restart_alt_rounded, color: Color(0xFFE87979)),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TotalTransferRow extends StatelessWidget {
  const _TotalTransferRow({required this.title, required this.bytes, required this.color, required this.icon});
  final String title;
  final int bytes;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 62,
      child: Row(
        children: [
          Container(
            width: 38, height: 38,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 16))),
          Text(zenoraFormatBytes(bytes), style: const TextStyle(color: _purple, fontSize: 15)),
        ],
      ),
    );
  }
}

String _dateLabel(DateTime value) {
  const months = <String>['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '${months[value.month - 1]} ${value.day}, ${value.year}, $hour:$minute';
}

class ZenoraStorageUsageScreen extends StatefulWidget {
  const ZenoraStorageUsageScreen({super.key});

  @override
  State<ZenoraStorageUsageScreen> createState() => _ZenoraStorageUsageScreenState();
}

class _ZenoraStorageUsageScreenState extends State<ZenoraStorageUsageScreen> {
  final _manager = ZenoraDataStorageManager.instance;
  final Set<String> _selected = <String>{
    'videos','documents','music','profilePhotos','stickers','photos',
    'voiceMessages','miscellaneous','stories','other',
  };
  final Set<String> _otherKeys = <String>{
    'stickers','photos','voiceMessages','miscellaneous','stories','other',
  };
  Map<String, int> _usage = <String, int>{};
  Map<String, int> _device = <String, int>{};
  int _maxCacheBytes = 2 * 1024 * 1024 * 1024;
  int _keepDays = 30;
  bool _expandedOther = true;
  bool _loading = true;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int get _otherBytes => _otherKeys.fold<int>(0, (sum, key) => sum + (_usage[key] ?? 0));
  int get _totalBytes => _usage.values.fold<int>(0, (sum, value) => sum + value);
  int get _selectedBytes =>
      _selected.fold<int>(0, (sum, key) => sum + (_usage[key] ?? 0));

  Future<void> _load() async {
    final settings = await _manager.loadSettings(force: true);
    final results = await Future.wait<dynamic>([
      _manager.storageUsage(),
      _manager.deviceStorageInfo(),
    ]);
    if (!mounted) return;
    final rawUsage = results[0] as Map<String, int>;
    final normalized = <String, int>{
      for (final key in _otherKeys) key: rawUsage[key] ?? 0,
      'videos': rawUsage['videos'] ?? 0,
      'documents': rawUsage['documents'] ?? rawUsage['files'] ?? 0,
      'music': rawUsage['music'] ?? rawUsage['audio'] ?? 0,
      'profilePhotos': rawUsage['profilePhotos'] ?? rawUsage['avatars'] ?? 0,
    };
    setState(() {
      _usage = normalized;
      _device = results[1] as Map<String, int>;
      _maxCacheBytes = int.tryParse((settings['maxCacheBytes'] ?? 0).toString()) ?? 2 * 1024 * 1024 * 1024;
      _keepDays = int.tryParse((settings['keepMediaDays'] ?? 30).toString()) ?? 30;
      _loading = false;
    });
  }

  void _toggle(String key) {
    setState(() {
      if (key == 'other') {
        final allSelected = _otherKeys.every(_selected.contains);
        if (allSelected) {
          _selected.removeAll(_otherKeys);
        } else {
          _selected.addAll(_otherKeys);
        }
      } else if (key == 'miscellaneous') {
        if (_selected.contains('miscellaneous') && _selected.contains('other')) {
          _selected.remove('miscellaneous');
          _selected.remove('other');
        } else {
          _selected.add('miscellaneous');
          _selected.add('other');
        }
      } else if (_selected.contains(key)) {
        _selected.remove(key);
      } else {
        _selected.add(key);
      }
    });
  }

  Future<void> _clearSelected() async {
    final categories = <String>{..._selected};
    if (categories.isEmpty || _clearing) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _card,
        title: const Text('Clear selected cache', style: TextStyle(color: Colors.white)),
        content: const Text(
          'The selected local cache files will be removed. Messages and media stored in ZenoraChat cloud remain available to download again.',
          style: TextStyle(color: Color(0xFFB8B8B8)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear', style: TextStyle(color: _purple))),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _clearing = true);
    final removed = await _manager.clearCache(categories);
    await _load();
    if (!mounted) return;
    setState(() => _clearing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Cleared ${zenoraFormatBytes(removed)}')),
    );
  }

  Future<void> _setRetention(int days) async {
    setState(() => _keepDays = days);
    await _manager.setValue('keepMediaDays', days);
    await _manager.enforceGlobalCacheLimit();
    await _load();
  }

  Future<void> _setCacheLimit(int bytes) async {
    setState(() => _maxCacheBytes = bytes);
    await _manager.setValue('maxCacheBytes', bytes);
    await _manager.enforceGlobalCacheLimit();
    await _load();
  }

  Widget _buildStorageRow(
    String title,
    String key,
    Color color,
    IconData icon, {
    bool nested = false,
    bool expanded = false,
    double? trailingPercent,
    bool? selectedOverride,
    VoidCallback? onExpand,
  }) {
    final bytes = key == 'other'
        ? _otherBytes
        : (key == 'miscellaneous'
            ? (_usage['miscellaneous'] ?? 0) + (_usage['other'] ?? 0)
            : (_usage[key] ?? 0));
    final percent = trailingPercent ?? (bytes * 100 / (_totalBytes <= 0 ? 1 : _totalBytes));
    final selected = selectedOverride ??
        (key == 'miscellaneous'
            ? _selected.contains('miscellaneous') && _selected.contains('other')
            : _selected.contains(key));
    final marker = Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? color : const Color(0xFF2D2D2D),
        border: Border.all(color: selected ? color : const Color(0xFF606060), width: 1),
      ),
      child: selected ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
    );
    return Padding(
      padding: EdgeInsets.only(left: nested ? 12 : 0),
      child: _CategoryTile(
        title: title,
        bytes: bytes,
        percent: percent,
        color: color,
        icon: icon,
        expanded: expanded,
        onTap: () {
          if (key == 'other') {
            _toggle(key);
            onExpand?.call();
          } else {
            _toggle(key);
          }
        },
        leading: marker,
      ),
    );
  }

  Widget _buildRetentionCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 15),
      decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Auto-remove cached media',
            style: TextStyle(color: _purple, fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          const Text(
            'Automatically remove media that has not been opened for the selected period.',
            style: TextStyle(color: _muted, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: _keepDays,
            dropdownColor: _card,
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFF222222),
              contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
            style: const TextStyle(color: Colors.white, fontSize: 15),
            items: const [
              DropdownMenuItem(value: 1, child: Text('After 1 day')),
              DropdownMenuItem(value: 3, child: Text('After 3 days')),
              DropdownMenuItem(value: 7, child: Text('After 1 week')),
              DropdownMenuItem(value: 30, child: Text('After 1 month')),
              DropdownMenuItem(value: 90, child: Text('After 3 months')),
              DropdownMenuItem(value: 0, child: Text('Never')),
            ],
            onChanged: (value) {
              if (value != null) _setRetention(value);
            },
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(child: Text('Maximum cache size', style: TextStyle(color: Colors.white, fontSize: 15))),
              Text(zenoraFormatBytes(_maxCacheBytes), style: const TextStyle(color: _purple, fontSize: 14)),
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
            activeColor: _purple,
            inactiveColor: const Color(0xFF454545),
            onChanged: (value) => setState(() => _maxCacheBytes = value.round()),
            onChangeEnd: (value) => _setCacheLimit(value.round()),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text('512 MB', style: TextStyle(color: _muted, fontSize: 12)),
              Text('8 GB', style: TextStyle(color: _muted, fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deviceTotal = _device['totalBytes'] ?? 0;
    final usedByAppPercent = deviceTotal > 0
        ? (_totalBytes * 100 / deviceTotal).clamp(0, 100)
        : 0.0;
    final slices = <_UsageSlice>[
      _UsageSlice('videos', 'Videos', _usage['videos'] ?? 0, _videos),
      _UsageSlice('documents', 'Documents', _usage['documents'] ?? 0, _documents),
      _UsageSlice('music', 'Music', _usage['music'] ?? 0, _music),
      _UsageSlice('profilePhotos', 'Profile Photos', _usage['profilePhotos'] ?? 0, _profilePhotos),
      _UsageSlice('stickers', 'Stickers & Emoji', _usage['stickers'] ?? 0, _stickers),
      _UsageSlice('photos', 'Photos', _usage['photos'] ?? 0, _photos),
      _UsageSlice('voiceMessages', 'Voice messages', _usage['voiceMessages'] ?? 0, _voice),
      _UsageSlice('miscellaneous', 'Miscellaneous', _usage['miscellaneous'] ?? 0, _misc),
      _UsageSlice('stories', 'Stories', _usage['stories'] ?? 0, _stories),
      _UsageSlice('other', 'Other', _usage['other'] ?? 0, const Color(0xFF7C7C7C)),
    ];
    if (_loading) {
      return const Scaffold(
        backgroundColor: _background,
        appBar: _ZenoraScreenAppBar(title: 'Storage Usage'),
        body: Center(child: CircularProgressIndicator(color: _purple)),
      );
    }
    final rows = <Widget>[
      _buildStorageRow('Videos', 'videos', _videos, Icons.videocam_rounded),
      _buildStorageRow('Documents', 'documents', _documents, Icons.insert_drive_file_rounded),
      _buildStorageRow('Music', 'music', _music, Icons.music_note_rounded),
      _buildStorageRow('Profile Photos', 'profilePhotos', _profilePhotos, Icons.account_circle_rounded),
      _buildStorageRow(
        'Other',
        'other',
        const Color(0xFFE4B832),
        Icons.more_horiz_rounded,
        expanded: _expandedOther,
        trailingPercent: _otherBytes * 100 / (_totalBytes <= 0 ? 1 : _totalBytes),
        selectedOverride: _otherKeys.every(_selected.contains),
        onExpand: () => setState(() => _expandedOther = !_expandedOther),
      ),
      if (_expandedOther) ...[
        _buildStorageRow('Stickers & Emoji', 'stickers', _stickers, Icons.emoji_emotions_rounded, nested: true),
        _buildStorageRow('Photos', 'photos', _photos, Icons.image_rounded, nested: true),
        _buildStorageRow('Voice messages', 'voiceMessages', _voice, Icons.mic_rounded, nested: true),
        _buildStorageRow('Miscellaneous', 'miscellaneous', _misc, Icons.more_horiz_rounded, nested: true),
        _buildStorageRow('Stories', 'stories', _stories, Icons.auto_awesome_rounded, nested: true),
      ],
    ];

    return Scaffold(
      backgroundColor: _background,
      appBar: _ZenoraScreenAppBar(
        title: 'Storage Usage',
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _load,
            icon: const Icon(Icons.refresh, color: Colors.white)),
          const SizedBox(width: 7),
        ],
      ),
      body: RefreshIndicator(
        color: _purple,
        backgroundColor: _card,
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
          children: [
            const SizedBox(height: 10),
            Center(child: _ZenoraDonut(slices: slices, totalBytes: _totalBytes)),
            const SizedBox(height: 17),
            Center(
              child: Text(
                deviceTotal > 0
                    ? 'Your ZenoraChat media cache uses ${usedByAppPercent.toStringAsFixed(0)}% of your device storage.'
                    : 'Local cache used by ZenoraChat on this device.',
                style: const TextStyle(color: _muted, fontSize: 14),
                textAlign: TextAlign.center,
              ),
            ),
            if (deviceTotal > 0) ...[
              const SizedBox(height: 13),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  minHeight: 5,
                  value: usedByAppPercent / 100,
                  backgroundColor: const Color(0xFF2C2C2C),
                  valueColor: const AlwaysStoppedAnimation<Color>(_purple),
                ),
              ),
            ],
            const SizedBox(height: 24),
            _SectionCard(children: rows),
            const SizedBox(height: 12),
            SizedBox(
              height: 56,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _purple,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                onPressed: _clearing || _selectedBytes <= 0 ? null : _clearSelected,
                child: _clearing
                    ? const SizedBox(width: 22, height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text('Clear Cache  ${zenoraFormatBytes(_selectedBytes)}'),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 17, 14, 23),
              child: Text(
                'All media will stay in the ZenoraChat cloud and can be downloaded again whenever you need it.',
                style: TextStyle(color: _muted, fontSize: 13, height: 1.45),
              ),
            ),
            _buildRetentionCard(),
          ],
        ),
      ),
    );
  }
}
