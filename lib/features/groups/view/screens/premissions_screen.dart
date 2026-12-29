import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';

class GroupPermissionsScreen extends StatefulWidget {
  static const String route = '/group-permissions';

  final ChatModel chatModel;

  const GroupPermissionsScreen({
    super.key,
    required this.chatModel,
  });

  @override
  State<GroupPermissionsScreen> createState() => _GroupPermissionsScreenState();
}

class _GroupPermissionsScreenState extends State<GroupPermissionsScreen> {
  final ZenoraRoomProfileRepository _repository =
      ZenoraRoomProfileRepository.instance;

  Map<String, int> _savedPermissions = <String, int>{};
  Map<String, int> _permissions = <String, int>{};
  bool _isLoading = true;
  bool _isSaving = false;
  bool _discardDialogOpen = false;
  String? _loadError;

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;

  bool get _hasChanges {
    if (_permissions.isEmpty || _savedPermissions.isEmpty) return false;
    return ZenoraRoomProfileRepository.groupPermissionDefaults.keys.any(
      (key) => _permissions[key] != _savedPermissions[key],
    );
  }

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  Future<void> _loadPermissions() async {
    if (_roomId <= 0) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'This group could not be identified. Return and try again.';
      });
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final profile = await _repository.fetchRoomProfile(roomId: _roomId);
      if (!mounted) return;

      if ((profile['type'] ?? '').toString().toLowerCase() != 'group') {
        setState(() {
          _isLoading = false;
          _loadError = 'Default member permissions are available for groups only.';
        });
        return;
      }

      if (!ZenoraRoomProfileRepository.canEditGroupPermissions(profile)) {
        setState(() {
          _isLoading = false;
          _loadError =
              'Only the group owner or main site administrator can edit these permissions.';
        });
        return;
      }

      final values =
          ZenoraRoomProfileRepository.groupPermissionsFromRoom(profile);
      setState(() {
        _savedPermissions = Map<String, int>.from(values);
        _permissions = Map<String, int>.from(values);
        _isLoading = false;
        _loadError = null;
      });
    } catch (error) {
      debugPrint('[Zenora group permissions] load failed: $error');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError =
            'Could not load group permissions. Check your connection and try again.';
      });
    }
  }

  void _togglePermission(String permission, bool enabled) {
    if (_isSaving || !_permissions.containsKey(permission)) return;
    setState(() => _permissions[permission] = enabled ? 1 : 0);
  }

  Future<void> _savePermissions() async {
    if (_isLoading || _isSaving || !_hasChanges) return;

    final changes = <String, int>{
      for (final key in ZenoraRoomProfileRepository.groupPermissionDefaults.keys)
        if (_permissions[key] != _savedPermissions[key]) key: _permissions[key]!,
    };
    if (changes.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      final response = await _repository.updateGroupPermissions(
        roomId: _roomId,
        permissions: changes,
      );

      final rawResponsePermissions = response['chat_permissions'];
      if (rawResponsePermissions is! Map) {
        throw StateError('The server did not return the saved group permissions.');
      }
      final confirmed = ZenoraRoomProfileRepository.groupPermissionsFromRoom(
        <String, dynamic>{'chat_permissions': rawResponsePermissions},
      );
      for (final entry in changes.entries) {
        if (confirmed[entry.key] != entry.value) {
          throw StateError('The server returned a different value for ${entry.key}.');
        }
      }

      if (!mounted) return;
      setState(() {
        _savedPermissions = Map<String, int>.from(confirmed);
        _permissions = Map<String, int>.from(confirmed);
      });
      context.pop(true);
    } catch (error) {
      debugPrint('[Zenora group permissions] save failed: $error');
      // A write may have reached the server before a transport failure. Reload
      // the canonical snapshot so a retry never assumes stale server values.
      await _loadPermissions();
      if (mounted) {
        _showMessage(
          'Could not save group permissions. Your latest server settings have been reloaded.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_discardDialogOpen || _isSaving || !_hasChanges) return;
    _discardDialogOpen = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Discard changes?'),
        content: Text('Your permission changes have not been saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Discard'),
          ),
        ],
      ),
    );
    _discardDialogOpen = false;
    if (discard == true && mounted) context.pop(false);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _sectionCaption(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          title.toUpperCase(),
          style: TextStyle(
            color: ZenoraThemeColors.of(context).secondaryText,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.35,
          ),
        ),
      ),
    );
  }

  Widget _permissionRow({
    required String permission,
    required IconData icon,
    required String title,
    required String subtitle,
    bool showDivider = true,
  }) {
    final enabled = _permissions[permission] == 1;
    return Material(
      color: ZenoraThemeColors.of(context).surface,
      child: Column(
        children: [
          ListTile(
            minVerticalPadding: 7,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: Icon(icon, size: 22, color: ZenoraThemeColors.of(context).secondaryText),
            title: Text(
              title,
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontSize: 16,
                fontWeight: FontWeight.w400,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                subtitle,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).secondaryText,
                  fontSize: 12,
                ),
              ),
            ),
            trailing: Switch.adaptive(
              value: enabled,
              activeColor: ZenoraThemeColors.of(context).primaryAccent,
              onChanged: _isSaving
                  ? null
                  : (value) => _togglePermission(permission, value),
            ),
            onTap: _isSaving
                ? null
                : () => _togglePermission(permission, !enabled),
          ),
          if (showDivider)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 56),
              child: Divider(height: 1, thickness: 0.5, color: ZenoraThemeColors.of(context).surfaceSecondary),
            ),
        ],
      ),
    );
  }

  Widget _buildPermissions() {
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
          child: Text(
            'Choose what regular group members are allowed to send or do. Administrator rights are managed separately.',
            style: TextStyle(
              color: ZenoraThemeColors.of(context).secondaryText,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ),
        _sectionCaption('Messages'),
        _permissionRow(
          permission: 'allow_messages',
          icon: Icons.chat_bubble_outline,
          title: 'Send Messages',
          subtitle: 'Allow members to send text messages.',
          showDivider: false,
        ),
        _sectionCaption('Media'),
        _permissionRow(
          permission: 'allow_photos',
          icon: Icons.photo_outlined,
          title: 'Send Photos',
          subtitle: 'Allow members to share photos and images.',
        ),
        _permissionRow(
          permission: 'allow_videos',
          icon: Icons.video_library_outlined,
          title: 'Send Videos',
          subtitle: 'Allow members to share video files.',
        ),
        _permissionRow(
          permission: 'allow_voice',
          icon: Icons.mic_none_outlined,
          title: 'Send Voice Messages',
          subtitle: 'Allow members to record and send voice messages.',
        ),
        _permissionRow(
          permission: 'allow_video_notes',
          icon: Icons.video_camera_back_outlined,
          title: 'Send Video Messages',
          subtitle: 'Allow members to send round video messages.',
        ),
        _permissionRow(
          permission: 'allow_music',
          icon: Icons.music_note_outlined,
          title: 'Send Music',
          subtitle: 'Allow members to share audio and music files.',
        ),
        _permissionRow(
          permission: 'allow_stickers',
          icon: Icons.emoji_emotions_outlined,
          title: 'Send Stickers',
          subtitle: 'Allow members to send stickers.',
        ),
        _permissionRow(
          permission: 'allow_gifs',
          icon: Icons.gif_box_outlined,
          title: 'Send GIFs',
          subtitle: 'Allow members to send animated GIFs.',
          showDivider: false,
        ),
        _sectionCaption('Other'),
        _permissionRow(
          permission: 'allow_reactions',
          icon: Icons.add_reaction_outlined,
          title: 'Send Reactions',
          subtitle: 'Allow members to react to messages.',
        ),
        _permissionRow(
          permission: 'allow_forwards',
          icon: Icons.forward_outlined,
          title: 'Forward Messages',
          subtitle: 'Allow members to forward messages into this group.',
        ),
        _permissionRow(
          permission: 'allow_member_add',
          icon: Icons.person_add_alt_1_outlined,
          title: 'Add Members',
          subtitle: 'Allow regular members to add other people.',
          showDivider: false,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(
            'Changes apply to all regular members. Existing administrator rights and individual moderation actions remain separate.',
            style: TextStyle(
              color: ZenoraThemeColors.of(context).secondaryText,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_hasChanges && !_isSaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_isSaving) _confirmDiscard();
      },
      child: Scaffold(
        backgroundColor: ZenoraThemeColors.of(context).appBackground,
        appBar: AppBar(
          backgroundColor: ZenoraThemeColors.of(context).surface,
          elevation: 0,
          leading: IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back),
            onPressed: _isSaving
                ? null
                : () {
                    if (_hasChanges) {
                      _confirmDiscard();
                    } else {
                      context.pop(false);
                    }
                  },
          ),
          title: Text(
            'Permissions',
            style: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w500,
            ),
          ),
          actions: [
            if (_hasChanges)
              TextButton(
                onPressed: _isSaving ? null : _savePermissions,
                style: TextButton.styleFrom(
                  foregroundColor: ZenoraThemeColors.of(context).primaryAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        'Done',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
          ],
        ),
        body: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: ZenoraThemeColors.of(context).primaryAccent),
              )
            : _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline,
                            size: 38,
                            color: ZenoraThemeColors.of(context).secondaryText,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: ZenoraThemeColors.of(context).primaryText,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextButton(
                            onPressed: _isSaving ? null : _loadPermissions,
                            child: Text('Try Again'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _buildPermissions(),
      ),
    );
  }
}
