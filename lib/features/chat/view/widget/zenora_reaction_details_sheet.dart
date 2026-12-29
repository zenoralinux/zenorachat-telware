import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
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
      backgroundColor: ZenoraThemeColors.of(context).surface,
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
  String? _loadMoreError;
  final ScrollController _scrollController = ScrollController();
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
    _scrollController.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loading || _loadingMore || _cursor == null) {
      return;
    }
    if (_scrollController.position.maxScrollExtent <= 0 ||
        _scrollController.position.extentAfter < 180) {
      _load(reset: false);
    }
  }

  void _maybeLoadMoreAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients ||
          _loading || _loadingMore || _cursor == null) {
        return;
      }
      if (_scrollController.position.maxScrollExtent <= 0 ||
          _scrollController.position.extentAfter < 180) {
        _load(reset: false);
      }
    });
  }

  List<Map<String, dynamic>> _mergeUsers(
    List<Map<String, dynamic>> existing,
    List<Map<String, dynamic>> incoming,
  ) {
    final merged = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final user in <Map<String, dynamic>>[...existing, ...incoming]) {
      final id = (user['id'] ?? '').toString().trim();
      final username = (user['username'] ?? '').toString().trim();
      final key = id.isNotEmpty ? id : username;
      if (key.isEmpty || seen.add(key)) merged.add(user);
    }
    return merged;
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
    final requestedCursor = reset ? null : _cursor;
    if (reset) {
      _requestGeneration += 1;
      setState(() {
        _loading = true;
        _loadingMore = false;
        _loadMoreError = null;
        _error = null;
        _cursor = null;
        _users = <Map<String, dynamic>>[];
      });
    } else {
      setState(() {
        _loadingMore = true;
        _loadMoreError = null;
      });
    }
    final generation = _requestGeneration;
    try {
      final result =
          await ZenoraApiClient.instance.fetchMessageReactionDetails(
        messageId: widget.messageId,
        emoji: _selectedEmoji,
        limit: 30,
        cursor: requestedCursor,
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
        _cursor = next.isEmpty || next == requestedCursor ? null : next;
        _users = reset ? _mergeUsers(<Map<String, dynamic>>[], users) : _mergeUsers(_users, users);
        _loading = false;
        _loadingMore = false;
        _loadMoreError = null;
        _error = null;
      });
      _maybeLoadMoreAfterLayout();
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) {
          _error = error.toString();
        } else {
          _loadMoreError = error.toString();
        }
      });
    }
  }

  void _selectEmoji(String emoji) {
    if (_selectedEmoji == emoji) return;
    setState(() => _selectedEmoji = emoji);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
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
                      color: ZenoraThemeColors.of(context).primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: ZenoraThemeColors.of(context).secondaryText),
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
          Divider(height: 1, color: ZenoraThemeColors.of(context).surfaceSecondary),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _errorView()
                    : RefreshIndicator(
                        onRefresh: () => _load(reset: true),
                        child: _identitiesHidden
                            ? _hiddenView(context, visibleCount)
                            : _userList(),
                      ),
          ),
          if (!_loading && !_identitiesHidden && _cursor != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: _loadMoreError != null
                    ? TextButton(
                        onPressed: _loadingMore ? null : () => _load(reset: false),
                        child: Text('Could not load more. Tap to retry'),
                      )
                    : OutlinedButton(
                        onPressed: _loadingMore ? null : () => _load(reset: false),
                        child: _loadingMore
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text('Load more'),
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
          color: selected ? const Color(0xFF64A7F2) : ZenoraThemeColors.of(context).primaryText,
        ),
        side: BorderSide(
          color: selected ? const Color(0xFF64A7F2) : ZenoraThemeColors.of(context).surfaceSecondary,
        ),
        backgroundColor: ZenoraThemeColors.of(context).surfaceSecondary,
      ),
    );
  }

  Widget _userList() {
    if (_users.isEmpty) {
      return ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: 96),
          Center(
            child: Text(
              'No reactions yet',
              style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
            ),
          ),
        ],
      );
    }
    return ListView.separated(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _users.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, indent: 72, color: ZenoraThemeColors.of(context).surfaceSecondary),
      itemBuilder: (context, index) {
        final user = _users[index];
        final userId = _asInt(user['id']);
        final name =
            (user['display_name'] ?? user['username'] ?? 'User').toString();
        final username = (user['username'] ?? '').toString();
        final rawAvatar = (user['avatar_url'] ?? '').toString();
        final avatarFuture = rawAvatar.isEmpty
            ? Future<Uint8List?>.value(null)
            : ZenoraApiClient.instance.downloadReactionAvatarBytes(rawAvatar);
        final fallbackInitial =
            name.isEmpty ? '?' : name.characters.first.toUpperCase();
        return ListTile(
          onTap: userId > 0
              ? () => context.push(Routes.userProfile, extra: userId.toString())
              : null,
          leading: FutureBuilder<Uint8List?>(
            future: avatarFuture,
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              return CircleAvatar(
                backgroundColor: ZenoraThemeColors.of(context).surfaceSecondary,
                backgroundImage: bytes == null ? null : MemoryImage(bytes),
                child: bytes == null
                    ? Text(
                        fallbackInitial,
                        style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
                      )
                    : null,
              );
            },
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
          ),
          subtitle: Text(
            username.isEmpty ? 'ZenoraChat user' : '@$username',
            style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
          ),
          trailing: Text(
            (user['emoji'] ?? '').toString(),
            style: TextStyle(fontSize: 23),
          ),
        );
      },
    );
  }

  Widget _hiddenView(BuildContext context, int count) {
    return ListView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * .18),
        Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.privacy_tip_outlined,
                  size: 38, color: ZenoraThemeColors.of(context).secondaryText),
              const SizedBox(height: 12),
              Text(
                count > 0 ? '$count reactions' : 'No reactions yet',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Individual reactor identities are hidden for this post to protect privacy.',
                textAlign: TextAlign.center,
                style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 36, color: ZenoraThemeColors.of(context).secondaryText),
            const SizedBox(height: 10),
            Text(
              'Could not load reaction details.',
              style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => _load(reset: true),
              child: Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
