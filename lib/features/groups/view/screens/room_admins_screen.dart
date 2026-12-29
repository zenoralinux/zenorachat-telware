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
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';

class RoomAdminRightsArgs {
  final ChatModel chatModel;
  final Map<String, dynamic> user;
  final Map<String, dynamic>? admin;
  final Map<String, dynamic> actorPermissions;
  final bool actorIsSuper;

  const RoomAdminRightsArgs({
    required this.chatModel,
    required this.user,
    required this.actorPermissions,
    required this.actorIsSuper,
    this.admin,
  });
}

class RoomAdminsScreen extends ConsumerStatefulWidget {
  static const String route = '/room-admins';
  final ChatModel chatModel;
  const RoomAdminsScreen({super.key, required this.chatModel});

  @override
  ConsumerState<RoomAdminsScreen> createState() => _RoomAdminsScreenState();
}

class _RoomAdminsScreenState extends ConsumerState<RoomAdminsScreen> {
  final _repository = ZenoraRoomMembersRepository.instance;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _items = [];
  Timer? _debounce;

  Map<String, dynamic> _myPermissions = {};
  bool _isSuper = false;
  bool _candidateView = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  int _total = 0;
  int? _cursor;
  int _generation = 0;
  int _currentUserId = 0;

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;

  @override
  void initState() {
    super.initState();
    _currentUserId = int.tryParse(ref.read(userProvider)?.id ?? '') ?? 0;
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.hasClients &&
        !_loadingMore &&
        _hasMore &&
        _scroll.position.extentAfter < 320) {
      _load(reset: false);
    }
  }

  void _onQuery(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _load(reset: true);
    });
  }

  Future<void> _setView(bool candidates) async {
    if (_candidateView == candidates) return;
    setState(() => _candidateView = candidates);
    await _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    if (_roomId <= 0) {
      setState(() {
        _loading = false;
        _error = 'This room could not be identified.';
      });
      return;
    }
    if (!reset && (_loadingMore || !_hasMore || _cursor == null)) return;
    final generation = reset ? ++_generation : _generation;
    final cursor = reset ? null : _cursor;
    setState(() {
      if (reset) {
        _loading = true;
        _hasMore = false;
        _cursor = null;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final page = await _repository.fetchAdmins(
        roomId: _roomId,
        view: _candidateView ? 'candidates' : 'admins',
        query: _search.text.trim(),
        beforeId: cursor,
        limit: 40,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        if (reset) _items.clear();
        final seen = _items.map((e) => _asInt(e['id'])).toSet();
        for (final item in page.admins) {
          final id = _asInt(item['id']);
          if (id > 0 && !seen.contains(id)) {
            _items.add(item);
            seen.add(id);
          }
        }
        _myPermissions = page.myPermissions;
        _isSuper = _asInt(page.myPermissions['is_super']) == 1;
        _total = page.total;
        _hasMore = page.hasMore;
        _cursor = page.nextCursor;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _hasMore = false;
        _error = _errorMessage(error);
      });
    }
  }

  Future<void> _openRights(
    Map<String, dynamic> user, {
    Map<String, dynamic>? admin,
  }) async {
    final id = _asInt(user['id']);
    if (id <= 0) return;
    if (admin != null &&
        (!ZenoraRoomMembersRepository.canManageAdminTarget(admin) ||
            (id == _currentUserId && !_isSuper))) {
      _message('This administrator cannot be edited from this account.');
      return;
    }
    final saved = await context.push<bool>(
      Routes.roomAdminRightsScreen,
      extra: RoomAdminRightsArgs(
        chatModel: widget.chatModel,
        user: user,
        admin: admin,
        actorPermissions: _myPermissions,
        actorIsSuper: _isSuper,
      ),
    );
    if (saved == true && mounted) await _load(reset: true);
  }

  Future<void> _removeAdmin(Map<String, dynamic> admin) async {
    final id = _asInt(admin['id']);
    if (!ZenoraRoomMembersRepository.canRemoveAdminTarget(
          target: admin,
          actorPermissions: _myPermissions,
          actorIsSuper: _isSuper,
          roomType: widget.chatModel.getChatTypeString().toLowerCase(),
        ) ||
        (id == _currentUserId && !_isSuper)) {
      _message('This administrator cannot be removed.');
      return;
    }
    final name = _displayName(admin);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Dismiss administrator?'),
        content: Text(name + ' will lose administrator privileges.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Remove Admin',
                style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await _repository.updateAdmin(
        roomId: _roomId,
        userId: id,
        action: 'remove',
        permissions: const {},
      );
      if (!mounted) return;
      _message(name + ' is no longer an administrator.');
      await _load(reset: true);
    } catch (error) {
      if (mounted) _message(_errorMessage(error));
    }
  }

  String _displayName(Map<String, dynamic> user) {
    final display = (user['display_name'] ?? '').toString().trim();
    if (display.isNotEmpty) return display;
    final username = (user['username'] ?? '').toString().trim();
    if (username.isNotEmpty) return '@' + username;
    return 'User ' + _asInt(user['id']).toString();
  }

  Widget _itemTile(Map<String, dynamic> item) {
    final candidate = _candidateView;
    final id = _asInt(item['id']);
    final owner = _asInt(item['is_owner']) == 1;
    final siteAdmin = _asInt(item['is_site_admin']) == 1;
    final roomAdmin = _asInt(item['is_room_admin']) == 1;
    final self = id == _currentUserId;
    final canEdit = !candidate &&
        !owner &&
        !siteAdmin &&
        (!self || _isSuper);
    final canDismiss = !candidate &&
        !self &&
        ZenoraRoomMembersRepository.canRemoveAdminTarget(
          target: item,
          actorPermissions: _myPermissions,
          actorIsSuper: _isSuper,
          roomType: widget.chatModel.getChatTypeString().toLowerCase(),
        );
    final title = (item['admin_title'] ?? '').toString().trim();
    final subtitle = candidate
        ? 'Member'
        : owner
            ? 'Owner'
            : siteAdmin
                ? 'Site administrator'
                : title.isEmpty
                    ? 'Administrator'
                    : title;
    final name = _displayName(item);
    return Material(
      color: ZenoraThemeColors.of(context).surface,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 3, 10, 3),
        leading: ProfileAvatarWidget(
          text: name,
          imagePath: (item['avatar_path'] ?? '').toString(),
          avatarIdentity: id.toString(),
          authenticatedImage: true,
          imageWidth: 48,
          imageHeight: 48,
        ),
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
        trailing: candidate
            ? TextButton(
                onPressed: () => _openRights(item),
                child: Text('Add'),
              )
            : canEdit
                ? PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert, color: ZenoraThemeColors.of(context).secondaryText),
                    onSelected: (value) {
                      if (value == 'remove') {
                        _removeAdmin(item);
                      } else {
                        _openRights(item, admin: item);
                      }
                    },
                    itemBuilder: (ctx) => <PopupMenuEntry<String>>[
                      PopupMenuItem(
                        value: 'edit',
                        child: Text('Edit Admin Rights'),
                      ),
                      if (canDismiss)
                        PopupMenuItem(
                          value: 'remove',
                          child: Text('Dismiss Admin',
                              style: TextStyle(color: Colors.red)),
                        ),
                    ],
                  )
                : (roomAdmin || owner || siteAdmin)
                    ? Icon(Icons.shield_outlined,
                        color: ZenoraThemeColors.of(context).secondaryText)
                    : null,
        onTap: candidate
            ? () => _openRights(item)
            : canEdit
                ? () => _openRights(item, admin: item)
                : null,
      ),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => _load(reset: true),
                child: Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Text(
          _candidateView
              ? 'No eligible members found.'
              : 'No administrators found.',
          style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: _items.length + (_loadingMore ? 1 : 0),
      itemBuilder: (ctx, index) {
        if (index >= _items.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return _itemTile(_items[index]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        title: Text(
          'Administrators',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).primaryText,
            fontSize: 18,
            fontWeight: FontWeight.w500,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => _setView(false),
                  child: Text(
                    'Administrators',
                    style: TextStyle(
                      color: !_candidateView
                          ? ZenoraThemeColors.of(context).primaryAccent
                          : ZenoraThemeColors.of(context).secondaryText,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: () => _setView(true),
                  child: Text(
                    'Add Admin',
                    style: TextStyle(
                      color: _candidateView
                          ? ZenoraThemeColors.of(context).primaryAccent
                          : ZenoraThemeColors.of(context).secondaryText,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: TextField(
              controller: _search,
              onChanged: _onQuery,
              style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
              decoration: InputDecoration(
                hintText: _candidateView
                    ? 'Search members'
                    : 'Search administrators',
                hintStyle: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                prefixIcon: Icon(Icons.search, color: ZenoraThemeColors.of(context).secondaryText),
                border: InputBorder.none,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _total.toString() +
                    (_candidateView ? ' members available' : ' administrators'),
                style: TextStyle(
                    color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(reset: true),
              child: _body(),
            ),
          ),
        ],
      ),
    );
  }

  String _errorMessage(Object error) {
    final code = error is ZenoraApiException
        ? error.message
        : error.toString().replaceFirst('Exception: ', '');
    switch (code) {
      case 'FORBIDDEN':
        return 'You do not have permission to manage administrators.';
      case 'CANNOT_GRANT_HIGHER_PERMISSION':
        return 'You cannot grant a permission above your own rights.';
      case 'IMMUTABLE_TARGET':
        return 'The owner and site administrators cannot be changed here.';
      case 'USER_NOT_MEMBER':
        return 'Only current room members can become administrators.';
      default:
        return 'Administrator operation failed: ' + code;
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  static int _asInt(dynamic value) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? 0;
  }
}

class RoomAdminRightsScreen extends StatefulWidget {
  static const String route = '/room-admin-rights';
  final RoomAdminRightsArgs args;
  const RoomAdminRightsScreen({super.key, required this.args});

  @override
  State<RoomAdminRightsScreen> createState() => _RoomAdminRightsScreenState();
}

class _RoomAdminRightsScreenState extends State<RoomAdminRightsScreen> {
  final _repository = ZenoraRoomMembersRepository.instance;
  final _title = TextEditingController();
  late final Map<String, int> _rights;
  bool _saving = false;

  bool get _isGroup =>
      widget.args.chatModel.getChatTypeString().toLowerCase() == 'group';
  int get _roomId => int.tryParse(widget.args.chatModel.id ?? '') ?? 0;
  int get _userId => _asInt(widget.args.user['id']);
  bool get _adding => widget.args.admin == null;

  @override
  void initState() {
    super.initState();
    final admin = widget.args.admin ?? <String, dynamic>{};
    _title.text = (admin['admin_title'] ?? '').toString();
    _rights = {
      'can_manage_info': _asInt(admin['can_manage_info']),
      'can_ban': _asInt(admin['can_ban']),
      'can_mute': _isGroup ? _asInt(admin['can_mute']) : 0,
      'can_delete_messages': _asInt(admin['can_delete_messages']),
      'can_pin_messages': _asInt(admin['can_pin_messages']),
      'can_post_messages': _isGroup ? 0 : _asInt(admin['can_post_messages']),
      'can_edit_messages': _isGroup ? 0 : _asInt(admin['can_edit_messages']),
      'can_manage_admins': _asInt(admin['can_manage_admins']),
      'can_invite_users': _asInt(admin['can_invite_users']),
    };
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  bool _canEdit(String key) {
    return ZenoraRoomMembersRepository.canEditAdminPermission(
      actorPermissions: widget.args.actorPermissions,
      actorIsSuper: widget.args.actorIsSuper,
      permission: key,
    );
  }

  Widget _rightTile({
    required String key,
    required String title,
    required String description,
    required IconData icon,
  }) {
    final canEdit = _canEdit(key);
    return SwitchListTile(
      value: _rights[key] == 1,
      onChanged: _saving || !canEdit
          ? null
          : (value) => setState(() => _rights[key] = value ? 1 : 0),
      secondary: Icon(icon, color: ZenoraThemeColors.of(context).secondaryText),
      title: Text(title,
          style: TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 15)),
      subtitle: Text(
        canEdit ? description : description + ' (not delegated to your account)',
        style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
      ),
      activeColor: ZenoraThemeColors.of(context).primaryAccent,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              color: ZenoraThemeColors.of(context).secondaryText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        ),
        Material(color: ZenoraThemeColors.of(context).surface, child: Column(children: children)),
      ],
    );
  }

  Future<void> _save() async {
    if (_saving || _roomId <= 0 || _userId <= 0) return;
    setState(() => _saving = true);
    try {
      await _repository.updateAdmin(
        roomId: _roomId,
        userId: _userId,
        action: _adding ? 'add' : 'update',
        title: _title.text.trim(),
        permissions: _rights,
      );
      final name = (widget.args.user['display_name'] ?? '').toString().trim();
      final username = (widget.args.user['username'] ?? '').toString().trim();
      final query = name.isNotEmpty ? name : username;
      final page = await _repository.fetchAdmins(
        roomId: _roomId,
        view: 'admins',
        query: query,
        limit: 80,
      );
      final matches =
          page.admins.where((item) => _asInt(item['id']) == _userId);
      if (matches.isEmpty) {
        throw const ZenoraApiException('ROOM_ADMIN_STATE_MISMATCH', 502);
      }
      final saved = matches.first;
      for (final entry in _rights.entries) {
        if (_asInt(saved[entry.key]) != entry.value) {
          throw const ZenoraApiException('ROOM_ADMIN_STATE_MISMATCH', 502);
        }
      }
      if ((saved['admin_title'] ?? '').toString().trim() != _title.text.trim()) {
        throw const ZenoraApiException('ROOM_ADMIN_STATE_MISMATCH', 502);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) _message(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final display = (widget.args.user['display_name'] ?? '').toString().trim();
    final username = (widget.args.user['username'] ?? '').toString().trim();
    final name = display.isNotEmpty
        ? display
        : username.isNotEmpty
            ? '@' + username
            : 'User ' + _userId.toString();

    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        title: Text(
          _adding ? 'Add Administrator' : 'Admin Rights',
          style: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText, fontWeight: FontWeight.w500),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text('Save'),
          ),
        ],
      ),
      body: ListView(
        children: [
          Material(
            color: ZenoraThemeColors.of(context).surface,
            child: ListTile(
              leading: ProfileAvatarWidget(
                text: name,
                imagePath: (widget.args.user['avatar_path'] ?? '').toString(),
                avatarIdentity: _userId.toString(),
                authenticatedImage: true,
                imageWidth: 50,
                imageHeight: 50,
              ),
              title: Text(name,
                  style: TextStyle(
                      color: ZenoraThemeColors.of(context).primaryText,
                      fontWeight: FontWeight.w600)),
              subtitle: Text('Administrator',
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12)),
            ),
          ),
          _section('Administrator Title', [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: TextField(
                controller: _title,
                enabled: !_saving,
                maxLength: 80,
                style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
                decoration: InputDecoration(
                  labelText: 'Custom title (optional)',
                  hintText: 'For example: Moderator',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ]),
          _section('Room Permissions', [
            _rightTile(
              key: 'can_manage_info',
              title: _isGroup ? 'Change Group Info' : 'Change Channel Info',
              description: 'Edit room name, description and photo',
              icon: Icons.edit_outlined,
            ),
            _rightTile(
              key: 'can_delete_messages',
              title: 'Delete Messages',
              description: 'Delete messages sent by other members',
              icon: Icons.delete_outline,
            ),
            _rightTile(
              key: 'can_ban',
              title: 'Ban Users',
              description: 'Remove members and manage banned users',
              icon: Icons.person_off_outlined,
            ),
            if (_isGroup)
              _rightTile(
                key: 'can_mute',
                title: 'Restrict Members',
                description: 'Mute or unmute group members',
                icon: Icons.volume_off_outlined,
              ),
            _rightTile(
              key: 'can_pin_messages',
              title: 'Pin Messages',
              description: 'Pin and unpin messages',
              icon: Icons.push_pin_outlined,
            ),
            if (!_isGroup)
              _rightTile(
                key: 'can_post_messages',
                title: 'Post Messages',
                description: 'Publish new channel posts',
                icon: Icons.campaign_outlined,
              ),
            if (!_isGroup)
              _rightTile(
                key: 'can_edit_messages',
                title: 'Edit Messages',
                description: 'Edit channel posts',
                icon: Icons.edit_note_outlined,
              ),
            _rightTile(
              key: 'can_invite_users',
              title: 'Invite Users',
              description: 'Add members and manage invite access',
              icon: Icons.person_add_alt_outlined,
            ),
            _rightTile(
              key: 'can_manage_admins',
              title: 'Add New Admins',
              description: 'Appoint administrators and edit their rights',
              icon: Icons.admin_panel_settings_outlined,
            ),
          ]),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 28),
            child: Text(
              'Only permissions supported by the ZenoraChat server are shown. Every change is checked again by the server before it is saved.',
              style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  String _errorMessage(Object error) {
    final code = error is ZenoraApiException
        ? error.message
        : error.toString().replaceFirst('Exception: ', '');
    switch (code) {
      case 'FORBIDDEN':
        return 'You are not allowed to change these administrator rights.';
      case 'CANNOT_GRANT_HIGHER_PERMISSION':
        return 'You cannot grant a permission that you do not have.';
      case 'IMMUTABLE_TARGET':
        return 'The room owner and site administrators cannot be edited.';
      case 'ALREADY_ROOM_ADMIN':
        return 'This member is already an administrator.';
      case 'NOT_ROOM_ADMIN':
        return 'This user is no longer an administrator.';
      case 'USER_NOT_MEMBER':
        return 'Only current members can become administrators.';
      case 'ROOM_ADMIN_STATE_MISMATCH':
        return 'The server did not confirm the requested rights. Reload and verify the current state.';
      default:
        return 'Could not save administrator rights: ' + code;
    }
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  static int _asInt(dynamic value) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? 0;
  }
}
