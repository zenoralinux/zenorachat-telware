import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

class ZenoraReactionDetailsSheet extends StatefulWidget {
  const ZenoraReactionDetailsSheet({
    super.key,
    required this.messageId,
    required this.identitiesInitiallyHidden,
  });

  final int messageId;
  final bool identitiesInitiallyHidden;

  static Future<void> show(
    BuildContext context, {
    required int messageId,
    required bool identitiesHidden,
  }) {
    if (messageId <= 0) return Future<void>.value();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Palette.secondary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => ZenoraReactionDetailsSheet(
        messageId: messageId,
        identitiesInitiallyHidden: identitiesHidden,
      ),
    );
  }

  @override
  State<ZenoraReactionDetailsSheet> createState() =>
      _ZenoraReactionDetailsSheetState();
}

class _ZenoraReactionDetailsSheetState
    extends State<ZenoraReactionDetailsSheet> {
  bool _loading = true;
  int _requestGeneration = 0;
  bool _loadingMore = false;
  bool _identitiesHidden = false;
  String? _error;
  String? _cursor;
  String _selectedEmoji = '';
  int _total = 0;
  int _filteredTotal = 0;
  List<Map<String, dynamic>> _groups = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _users = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _identitiesHidden = widget.identitiesInitiallyHidden;
    _load(reset: true);
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _mapList(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.map(_asMap).where((item) => item.isNotEmpty).toList();
  }

  int _asInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  Future<void> _load({required bool reset}) async {
    if (_loadingMore && !reset) return;
    if (reset) {
      _requestGeneration += 1;
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _cursor = null;
        _users = <Map<String, dynamic>>[];
      });
    } else {
      setState(() => _loadingMore = true);
    }
    final generation = _requestGeneration;
    try {
      final result =
          await ZenoraApiClient.instance.fetchMessageReactionDetails(
        messageId: widget.messageId,
        emoji: _selectedEmoji,
        limit: 30,
        cursor: reset ? null : _cursor,
      );
      if (!mounted || generation != _requestGeneration) return;
      final groups = _mapList(result['groups']);
      final users = _mapList(result['users']);
      setState(() {
        _groups = groups;
        _total = _asInt(result['total']);
        _filteredTotal = _asInt(result['filtered_total']);
        final hidden = result['identities_hidden'];
        _identitiesHidden = _identitiesHidden ||
            hidden == true || hidden.toString().trim() == '1';
        final next = (result['next_cursor'] ?? '').toString().trim();
        _cursor = next.isEmpty ? null : next;
        _users = reset ? users : <Map<String, dynamic>>[..._users, ...users];
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = error.toString();
      });
    }
  }

  void _selectEmoji(String emoji) {
    if (_selectedEmoji == emoji) return;
    setState(() => _selectedEmoji = emoji);
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final visibleCount = _selectedEmoji.isEmpty ? _total : _filteredTotal;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.72,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Message reactions',
                    style: TextStyle(
                      color: Palette.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Palette.accentText),
                ),
              ],
            ),
          ),
          if (_groups.isNotEmpty)
            SizedBox(
              height: 45,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  _filterChip('', 'All', _total),
                  for (final group in _groups)
                    _filterChip(
                      (group['emoji'] ?? '').toString(),
                      (group['emoji'] ?? '').toString(),
                      _asInt(group['count']),
                    ),
                ],
              ),
            ),
          const Divider(height: 1, color: Palette.trinary),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _errorView()
                    : _identitiesHidden
                        ? _hiddenView(visibleCount)
                        : _userList(),
          ),
          if (!_loading && !_identitiesHidden && _cursor != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _loadingMore ? null : () => _load(reset: false),
                  child: _loadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Load more'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChip(String emoji, String label, int count) {
    final selected = _selectedEmoji == emoji;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 7),
      child: ChoiceChip(
        selected: selected,
        label: Text('$label  $count'),
        onSelected: (_) => _selectEmoji(emoji),
        selectedColor: const Color(0xFF2A72C5).withOpacity(0.18),
        labelStyle: TextStyle(
          color: selected ? const Color(0xFF64A7F2) : Palette.primaryText,
        ),
        side: BorderSide(
          color: selected ? const Color(0xFF64A7F2) : Palette.trinary,
        ),
        backgroundColor: Palette.trinary,
      ),
    );
  }

  Widget _userList() {
    if (_users.isEmpty) {
      return const Center(
        child: Text(
          'No reactions yet',
          style: TextStyle(color: Palette.accentText),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _users.length,
      separatorBuilder: (_, __) =>
          const Divider(height: 1, indent: 72, color: Palette.trinary),
      itemBuilder: (context, index) {
        final user = _users[index];
        final userId = _asInt(user['id']);
        final name =
            (user['display_name'] ?? user['username'] ?? 'User').toString();
        final username = (user['username'] ?? '').toString();
        final rawAvatar = (user['avatar_url'] ?? '').toString();
        final avatarUrl = rawAvatar.isEmpty
            ? ''
            : ZenoraApiClient.instance.resolvePublicUrl(rawAvatar);
        return ListTile(
          onTap: userId > 0
              ? () => context.push(Routes.userProfile, extra: userId.toString())
              : null,
          leading: CircleAvatar(
            backgroundColor: Palette.trinary,
            child: ClipOval(
              child: avatarUrl.isEmpty
                  ? Center(
                      child: Text(name.isEmpty ? '?' : name.characters.first),
                    )
                  : Image.network(
                      avatarUrl,
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                      cacheWidth: 120,
                      errorBuilder: (_, __, ___) => Center(
                        child: Text(
                          name.isEmpty ? '?' : name.characters.first,
                          style: const TextStyle(color: Palette.primaryText),
                        ),
                      ),
                    ),
            ),
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Palette.primaryText),
          ),
          subtitle: Text(
            username.isEmpty ? 'ZenoraChat user' : '@$username',
            style: const TextStyle(color: Palette.accentText),
          ),
          trailing: Text(
            (user['emoji'] ?? '').toString(),
            style: const TextStyle(fontSize: 23),
          ),
        );
      },
    );
  }

  Widget _hiddenView(int count) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.privacy_tip_outlined,
                size: 38, color: Palette.accentText),
            const SizedBox(height: 12),
            Text(
              count > 0 ? '$count reactions' : 'No reactions yet',
              style: const TextStyle(
                color: Palette.primaryText,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Individual reactor identities are hidden for this post to protect privacy.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Palette.accentText, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined,
                size: 36, color: Palette.accentText),
            const SizedBox(height: 10),
            const Text(
              'Could not load reaction details.',
              style: TextStyle(color: Palette.primaryText),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => _load(reset: true),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
