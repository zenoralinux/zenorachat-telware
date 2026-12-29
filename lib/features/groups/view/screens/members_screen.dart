import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';
import 'package:telware_cross_platform/features/groups/view/screens/room_admins_screen.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';

class MembersScreen extends ConsumerStatefulWidget {
  static const String route = '/members-screen';
  final ChatModel chatModel;
  const MembersScreen({super.key, required this.chatModel});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  final ZenoraRoomMembersRepository _membersRepository =
      ZenoraRoomMembersRepository.instance;
  final ZenoraRoomProfileRepository _profileRepository =
      ZenoraRoomProfileRepository.instance;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _members = <Map<String, dynamic>>[];
  Timer? _searchDebounce;
  Map<String, dynamic> _profile = <String, dynamic>{};

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _searchVisible = false;
  bool _hasMore = false;
  bool _canAddMembers = false;
  bool _canManageRoom = false;
  bool _canManageAdmins = false;
  bool _canBan = false;
  bool _canMute = false;
  bool _canViewMuted = false;
  bool _actorIsSuper = false;
  bool _moderationEnabled = false;
  String? _error;
  String _filter = 'all';
  int _totalMembers = 0;
  int _filteredTotal = 0;
  int? _nextCursor;
  int _requestGeneration = 0;
  int _currentUserId = 0;

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;
  bool get _isGroup =>
      widget.chatModel.getChatTypeString().toLowerCase() == 'group';
  String get _roomType => _isGroup ? 'group' : 'channel';

  @override
  void initState() {
    super.initState();
    _currentUserId = int.tryParse(ref.read(userProvider)?.id ?? '') ?? 0;
    _scrollController.addListener(_onScroll);
    _loadMembers(reset: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore || !_hasMore) return;
    if (_scrollController.position.extentAfter < 360) {
      _loadMembers(reset: false);
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _loadMembers(reset: true);
    });
  }

  Future<void> _loadMembers({required bool reset}) async {
    if (_roomId <= 0) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'This room could not be identified.';
      });
      return;
    }
    if (!reset && (_isLoadingMore || !_hasMore || _nextCursor == null)) return;

    final generation = reset ? ++_requestGeneration : _requestGeneration;
    final cursor = reset ? null : _nextCursor;
    if (mounted) {
      setState(() {
        if (reset) {
          _isLoading = true;
          _error = null;
          _hasMore = false;
          _nextCursor = null;
        } else {
          _isLoadingMore = true;
        }
      });
    }

    try {
      if (reset) {
        final profile = await _profileRepository.fetchRoomProfile(roomId: _roomId);
        if (!mounted || generation != _requestGeneration) return;
        _profile = profile;
        _canAddMembers = ZenoraRoomProfileRepository.canAddMembers(profile);
        _canManageRoom = ZenoraRoomProfileRepository.canManageRoom(profile);
        _canManageAdmins = ZenoraRoomProfileRepository.canManageAdmins(profile);
        final permissions = _asMap(profile['my_permissions']);
        _canBan = _asInt(permissions['can_ban']) == 1;
        _canMute = _isGroup && _asInt(permissions['can_mute']) == 1;
        _actorIsSuper = _asInt(permissions['is_super']) == 1;
        _moderationEnabled = _asInt(profile['moderation_enabled']) == 1;
      }

      final page = await _membersRepository.fetchMembers(
        roomId: _roomId,
        filter: _filter,
        query: _searchController.text.trim(),
        beforeId: cursor,
        limit: 40,
      );
      if (!mounted || generation != _requestGeneration) return;

      setState(() {
        if (reset) _members.clear();
        final existing = _members.map((user) => _asInt(user['id'])).toSet();
        for (final user in page.users) {
          final id = _asInt(user['id']);
          if (id > 0 && !existing.contains(id)) {
            _members.add(user);
            existing.add(id);
          }
        }
        _totalMembers = page.totalMembers > 0
            ? page.totalMembers
            : (_filter == 'banned' ? page.total : _totalMembers);
        _filteredTotal = page.total;
        _hasMore = page.hasMore;
        _nextCursor = page.nextCursor;
        _canViewMuted = page.canViewMuted;
        _isLoading = false;
        _isLoadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      debugPrint('[Zenora members] load failed: $error');
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _hasMore = false;
        _error = _errorMessage(error);
      });
    }
  }

  Future<void> _setFilter(String filter) async {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    await _loadMembers(reset: true);
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _openAddMembers() async {
    if (!_canAddMembers) return;
    final added = await context.push<bool>(
      Routes.addMembersScreen,
      extra: _roomId.toString(),
    );
    if (added == true && mounted) await _loadMembers(reset: true);
  }

  Future<void> _openMemberAdminRights(
    Map<String, dynamic> member,
  ) async {
    if (!_canManageAdmins) return;
    final userId = _asInt(member['id']);
    if (userId <= 0 || userId == _currentUserId) return;

    Map<String, dynamic>? canonicalAdmin;
    if (_asInt(member['is_room_admin']) == 1) {
      final displayName = (member['display_name'] ?? '').toString().trim();
      final username = (member['username'] ?? '').toString().trim();
      final query = displayName.isNotEmpty ? displayName : username;
      final page = await _membersRepository.fetchAdmins(
        roomId: _roomId,
        view: 'admins',
        query: query,
        limit: 80,
      );
      for (final admin in page.admins) {
        if (_asInt(admin['id']) == userId) {
          canonicalAdmin = admin;
          break;
        }
      }
      if (canonicalAdmin == null) {
        _showMessage('Could not load the current administrator rights.');
        return;
      }
    }

    final saved = await context.push<bool>(
      Routes.roomAdminRightsScreen,
      extra: RoomAdminRightsArgs(
        chatModel: widget.chatModel,
        user: member,
        admin: canonicalAdmin,
        actorPermissions: _asMap(_profile['my_permissions']),
        actorIsSuper: _actorIsSuper,
      ),
    );
    if (saved == true && mounted) await _loadMembers(reset: true);
  }

  Future<void> _openInviteLinks() async {
    if (!_canManageRoom) return;
    await context.push(Routes.roomInviteLinksScreen, extra: widget.chatModel);
  }

  Future<void> _performMemberAction(
    Map<String, dynamic> member,
    String action,
  ) async {
    final userId = _asInt(member['id']);
    if (userId <= 0) return;
    final label = _displayName(member);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_confirmationTitle(action)),
        content: Text(_confirmationDescription(action, label)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              action == 'ban' ? 'Ban' : _confirmationTitle(action),
              style: TextStyle(
                color: action == 'ban' ? Colors.red : ZenoraThemeColors.of(context).primaryAccent,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    try {
      await _membersRepository.moderateMember(
        roomId: _roomId,
        userId: userId,
        action: action,
      );
      if (!mounted) return;
      _showMessage(_successMessage(action, label));
      await _loadMembers(reset: true);
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  void _openUserProfile(Map<String, dynamic> member) {
    final userId = _asInt(member['id']);
    if (userId <= 0) return;
    context.push(
      Routes.userProfile,
      extra: <String, dynamic>{
        'userId': userId.toString(),
        'presenceRoomId': _roomId,
      },
    );
  }

  List<Widget> _managementActions() {
    final actions = <Widget>[];
    if (_canAddMembers) {
      actions.add(_managementTile(
        icon: Icons.person_add_alt_1_outlined,
        title: 'Add Members',
        subtitle: 'Add people to this ${_isGroup ? 'group' : 'channel'}',
        onTap: _openAddMembers,
      ));
    }
    if (_canManageRoom) {
      actions.add(_managementTile(
        icon: Icons.link,
        title: 'Invite Links',
        subtitle: 'Create and revoke invite links',
        onTap: _openInviteLinks,
      ));
    }
    if (_canBan && _moderationEnabled && _filter != 'banned') {
      actions.add(_managementTile(
        icon: Icons.person_off_outlined,
        title: 'Removed Users',
        subtitle: 'View and unban people removed from this room',
        onTap: () => _setFilter('banned'),
        showDivider: false,
      ));
    }
    return actions;
  }

  Widget _managementTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool showDivider = true,
  }) {
    return Material(
      color: ZenoraThemeColors.of(context).surface,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18),
        leading: Icon(icon, color: ZenoraThemeColors.of(context).primaryAccent, size: 23),
        title: Text(
          title,
          style: TextStyle(
            color: ZenoraThemeColors.of(context).primaryText,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
        ),
        trailing: Icon(Icons.chevron_right, color: ZenoraThemeColors.of(context).secondaryText),
        onTap: onTap,
      ),
    );
  }

  Widget _filterBar() {
    final filters = <(String, String)>[
      ('all', 'All'),
      ('admins', 'Admins'),
      ('online', 'Online'),
      if (_canViewMuted) ('muted', 'Muted'),
      if (_canBan && _moderationEnabled) ('banned', 'Removed'),
    ];
    return SizedBox(
      height: 54,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        scrollDirection: Axis.horizontal,
        itemCount: filters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (value, label) = filters[index];
          return ChoiceChip(
            label: Text(label),
            selected: _filter == value,
            onSelected: (_) => _setFilter(value),
            selectedColor: ZenoraThemeColors.of(context).primaryAccent.withOpacity(0.18),
            labelStyle: TextStyle(
              color: _filter == value ? ZenoraThemeColors.of(context).primaryAccent : ZenoraThemeColors.of(context).primaryText,
              fontSize: 13,
            ),
            backgroundColor: ZenoraThemeColors.of(context).surface,
            side: BorderSide(
              color: _filter == value ? ZenoraThemeColors.of(context).primaryAccent : ZenoraThemeColors.of(context).surfaceSecondary,
            ),
            showCheckmark: false,
          );
        },
      ),
    );
  }

  Widget _memberTile(Map<String, dynamic> member) {
    final name = _displayName(member);
    final username = (member['username'] ?? '').toString().trim();
    final isOnline = _asInt(member['is_online']) == 1;
    final isMuted = _asInt(member['is_muted']) == 1;
    final isAdmin = _asInt(member['is_room_admin']) == 1;
    final isOwner = _asInt(member['is_owner']) == 1;
    final isSiteAdmin = _asInt(member['is_site_admin']) == 1;
    final isBanned = _filter == 'banned' || _asInt(member['is_banned']) == 1;
    final adminTitle = (member['admin_title'] ?? '').toString().trim();
    final subtitle = _filter == 'banned'
        ? 'Removed from this room'
        : isOwner
            ? 'Owner'
            : isSiteAdmin
                ? 'Site administrator'
                : isAdmin
                    ? (adminTitle.isNotEmpty ? adminTitle : 'Administrator')
                    : isMuted
                        ? 'Muted'
                        : isOnline
                            ? 'Online'
                            : username.isNotEmpty
                                ? '@$username'
                                : 'Member';

    final canTarget = !isOwner && !isSiteAdmin;
    final canModerateTarget =
        ZenoraRoomMembersRepository.canModerateMember(
      permissions: _asMap(_profile['my_permissions']),
      target: member,
      actorIsSuper: _actorIsSuper,
      roomType: _roomType,
    );
    final canOpenAdminRights = _canManageAdmins &&
        canTarget &&
        _asInt(member['id']) != _currentUserId;
    final canShowMenu = _filter == 'banned'
        ? _canBan && isBanned
        : canTarget &&
            _asInt(member['id']) != _currentUserId &&
            (canOpenAdminRights ||
                (canModerateTarget && _moderationEnabled));

    return Material(
      color: ZenoraThemeColors.of(context).surface,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 2, 8, 2),
        leading: ProfileAvatarWidget(
          text: name,
          imagePath: (member['avatar_path'] ?? '').toString(),
          avatarIdentity: (member['id'] ?? '').toString(),
          authenticatedImage: true,
          imageWidth: 48,
          imageHeight: 48,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (_asInt(member['is_verified']) == 1)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 4),
                child: Icon(Icons.verified, color: ZenoraThemeColors.of(context).primaryAccent, size: 16),
              ),
          ],
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: isOnline ? ZenoraThemeColors.of(context).success : ZenoraThemeColors.of(context).secondaryText,
            fontSize: 12,
          ),
        ),
        trailing: canShowMenu
            ? PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, color: ZenoraThemeColors.of(context).secondaryText),
                onSelected: (action) {
                  if (action == 'admin') {
                    _openMemberAdminRights(member);
                  } else {
                    _performMemberAction(member, action);
                  }
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  if (_filter != 'banned' && canOpenAdminRights)
                    PopupMenuItem(
                      value: 'admin',
                      child: Text('Manage administrator rights'),
                    ),
                  if (_filter == 'banned')
                    PopupMenuItem(
                      value: 'unban',
                      child: Text('Unban from room'),
                    ),
                  if (_filter != 'banned' &&
                      canModerateTarget &&
                      _canMute &&
                      _isGroup &&
                      !isMuted)
                    PopupMenuItem(
                      value: 'mute',
                      child: Text('Mute'),
                    ),
                  if (_filter != 'banned' &&
                      canModerateTarget &&
                      _canMute &&
                      _isGroup &&
                      isMuted)
                    PopupMenuItem(
                      value: 'unmute',
                      child: Text('Unmute'),
                    ),
                  if (_filter != 'banned' && canModerateTarget && _canBan)
                    PopupMenuItem(
                      value: 'ban',
                      child: Text(
                        'Remove and ban',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              )
            : null,
        onTap: () => _openUserProfile(member),
      ),
    );
  }

  List<Widget> _memberSlivers() {
    if (_isLoading && _members.isEmpty) {
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_error != null && _members.isEmpty) {
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.cloud_off_outlined,
                      color: ZenoraThemeColors.of(context).secondaryText, size: 34),
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => _loadMembers(reset: true),
                    child: Text('Try Again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }
    if (_members.isEmpty) {
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _filter == 'banned'
                        ? Icons.person_off_outlined
                        : Icons.group_outlined,
                    size: 42,
                    color: ZenoraThemeColors.of(context).secondaryText,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _searchController.text.trim().isNotEmpty
                        ? 'No people match this search.'
                        : _emptyText(),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }
    return <Widget>[
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            if (index >= _members.length) {
              return const Padding(
                padding: EdgeInsets.all(18),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _memberTile(_members[index]);
          },
          childCount: _members.length + (_isLoadingMore ? 1 : 0),
        ),
      ),
    ];
  }

  String _emptyText() {
    switch (_filter) {
      case 'admins':
        return 'No administrators found.';
      case 'online':
        return 'Nobody is online right now.';
      case 'muted':
        return 'There are no muted members.';
      case 'banned':
        return 'There are no removed users.';
      default:
        return 'No members found.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _filter == 'banned' ? 'Removed Users' : 'Members';
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        title: _searchVisible
            ? TextField(
                controller: _searchController,
                autofocus: true,
                onChanged: _onSearchChanged,
                style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
                decoration: InputDecoration(
                  hintText: 'Search members',
                  border: InputBorder.none,
                  hintStyle: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                ),
              )
            : Text(
                title,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontSize: Sizes.primaryText,
                  fontWeight: FontWeight.w500,
                ),
              ),
        actions: [
          IconButton(
            tooltip: 'Search',
            icon: Icon(
              _searchVisible ? Icons.close : Icons.search,
              color: ZenoraThemeColors.of(context).primaryText,
            ),
            onPressed: () {
              setState(() {
                _searchVisible = !_searchVisible;
                if (!_searchVisible) _searchController.clear();
              });
              if (!_searchVisible) _loadMembers(reset: true);
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadMembers(reset: true),
        child: Builder(
          builder: (context) {
            final managementActions = _managementActions();
            return CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (managementActions.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Column(children: managementActions),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16, 12, 16, 0,
                    ),
                    child: Text(
                      _filter == 'banned'
                          ? '$_filteredTotal removed'
                          : '$_totalMembers members',
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).secondaryText,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _MembersFilterHeaderDelegate(
                    child: _filterBar(),
                  ),
                ),
                ..._memberSlivers(),
              ],
            );
          },
        ),
      ),
    );
  }

  String _displayName(Map<String, dynamic> user) {
    final display = (user['display_name'] ?? '').toString().trim();
    if (display.isNotEmpty) return display;
    final username = (user['username'] ?? '').toString().trim();
    if (username.isNotEmpty) return '@$username';
    return 'User ${_asInt(user['id'])}';
  }

  String _confirmationTitle(String action) {
    switch (action) {
      case 'ban':
        return 'Remove and ban member?';
      case 'unban':
        return 'Unban member?';
      case 'mute':
        return 'Mute member?';
      case 'unmute':
        return 'Unmute member?';
      default:
        return 'Confirm action';
    }
  }

  String _confirmationDescription(String action, String label) {
    switch (action) {
      case 'ban':
        return '$label will be removed from this room and will not be able to join again until unbanned.';
      case 'unban':
        return 'The ban on $label will be lifted. This will not automatically add them back to the room.';
      case 'mute':
        return '$label will no longer be able to send messages in this group.';
      case 'unmute':
        return '$label will be allowed to send messages again.';
      default:
        return 'Continue with this action?';
    }
  }

  String _successMessage(String action, String label) {
    switch (action) {
      case 'ban':
        return '$label was removed and banned.';
      case 'unban':
        return '$label was unbanned.';
      case 'mute':
        return '$label was muted.';
      case 'unmute':
        return '$label was unmuted.';
      default:
        return 'Member updated.';
    }
  }

  String _errorMessage(Object error) {
    final code = error is ZenoraApiException
        ? error.message
        : error.toString().replaceFirst('Exception: ', '');
    switch (code) {
      case 'FORBIDDEN':
        return 'You do not have permission to perform this action.';
      case 'FEATURE_DISABLED':
        return 'Member moderation is disabled on this server.';
      case 'CANNOT_MODERATE_ADMIN':
        return 'You cannot moderate another administrator.';
      case 'CANNOT_MOD_OWNER':
        return 'The room owner and site administrators cannot be moderated.';
      case 'CANNOT_BAN_SELF':
      case 'CANNOT_MUTE_SELF':
        return 'You cannot apply this action to yourself.';
      case 'USER_NOT_MEMBER':
        return 'This user is no longer a member of the room.';
      default:
        return 'Could not complete the action: $code';
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  static int _asInt(dynamic value) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? 0;
  }
}

class _MembersFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;

  const _MembersFilterHeaderDelegate({required this.child});

  @override
  double get minExtent => 54;

  @override
  double get maxExtent => 54;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      color: ZenoraThemeColors.of(context).appBackground,
      elevation: overlapsContent ? 2 : 0,
      child: SizedBox.expand(child: child),
    );
  }

  @override
  bool shouldRebuild(covariant _MembersFilterHeaderDelegate oldDelegate) =>
      oldDelegate.child != child;
}
