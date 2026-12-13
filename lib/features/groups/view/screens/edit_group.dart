import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_activity_repository.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';
import 'package:telware_cross_platform/features/groups/view/screens/members_screen.dart';

class EditGroup extends ConsumerStatefulWidget {
  static const String route = '/edit-chat';

  final ChatModel chatModel;

  const EditGroup({
    super.key,
    required this.chatModel,
  });

  @override
  ConsumerState<EditGroup> createState() => _EditGroupState();
}

class _EditGroupState extends ConsumerState<EditGroup> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final ZenoraRoomProfileRepository _repository =
      ZenoraRoomProfileRepository.instance;

  Map<String, dynamic>? _roomProfile;
  Uint8List? _avatarBytes;
  File? _pendingAvatar;

  String _initialName = '';
  String _initialDescription = '';

  bool _isLoading = true;
  bool _isSaving = false;
  bool _canEditInfo = false;
  bool _canManageRoom = false;
  bool _canManageAdmins = false;
  bool _canViewRecentActions = false;
  bool _canViewMembers = false;
  bool _roomTypeWasUpdated = false;
  bool _updatingControllers = false;
  bool _discardDialogOpen = false;
  String? _loadError;
  int _memberCount = 0;

  bool get _isGroup => _roomType == 'group';

  bool get _isPublic =>
      (_roomProfile?['visibility'] ?? 'public').toString().toLowerCase() !=
      'private';

  String get _roomLabel => _isGroup ? 'group' : 'channel';

  String get _roomType =>
      (_roomProfile?['type'] ?? widget.chatModel.getChatTypeString())
          .toString()
          .toLowerCase();

  bool get _hasUnsavedChanges {
    if (_roomProfile == null || _isLoading) return false;
    return _nameController.text.trim() != _initialName ||
        _descriptionController.text.trim() != _initialDescription ||
        _pendingAvatar != null;
  }

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_onFormChanged);
    _descriptionController.addListener(_onFormChanged);
    _loadRoomProfile();
  }

  @override
  void dispose() {
    _nameController.removeListener(_onFormChanged);
    _descriptionController.removeListener(_onFormChanged);
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _onFormChanged() {
    if (!mounted || _updatingControllers) return;
    setState(() {});
  }

  void _setProfileText({
    required String name,
    required String description,
  }) {
    _updatingControllers = true;
    _nameController.text = name;
    _descriptionController.text = description;
    _updatingControllers = false;
  }

  Future<void> _loadRoomProfile() async {
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    if (roomId <= 0) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'This room could not be identified. Return and try again.';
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
      final profile = await _repository.fetchRoomProfile(roomId: roomId);
      if (!mounted) return;

      // This is the management home, not only the profile editor. A user
      // with Manage Admins or Recent Actions may enter without Change Info;
      // each section and mutation is still gated by its own server permission.
      if (!ZenoraRoomProfileRepository.canOpenManagementHome(profile)) {
        showToastMessage('You do not have permission to manage this room.');
        context.pop(false);
        return;
      }

      final avatarPath = (profile['avatar_path'] ?? '').toString();
      Uint8List? avatar;
      if (avatarPath.isNotEmpty) {
        try {
          avatar = await ZenoraApiClient.instance.downloadAvatarBytes(
            avatarPath,
          );
        } catch (error) {
          debugPrint('[Zenora room editor] avatar preload failed: $error');
        }
      }
      if (!mounted) return;

      final name = (profile['name'] ?? widget.chatModel.title).toString();
      final description =
          (profile['bio'] ?? widget.chatModel.description ?? '').toString();
      _setProfileText(name: name, description: description);
      setState(() {
        _roomProfile = profile;
        _canEditInfo = ZenoraRoomProfileRepository.canEditRoomInfo(profile);
        _canManageRoom = ZenoraRoomProfileRepository.canManageRoom(profile);
        _canManageAdmins = ZenoraRoomProfileRepository.canManageAdmins(profile);
        _canViewRecentActions =
            ZenoraRoomActivityRepository.canViewRecentActions(profile);
        _canViewMembers = ZenoraRoomMembersRepository.canViewMembers(profile);
        _initialName = name.trim();
        _initialDescription = description.trim();
        _memberCount = ZenoraRoomProfileRepository.memberCount(profile);
        _avatarBytes = avatar ?? widget.chatModel.photoBytes;
        _pendingAvatar = null;
        _isLoading = false;
        _loadError = null;
      });
    } catch (error) {
      debugPrint('[Zenora room editor] profile load failed: $error');
      if (!mounted) return;

      final denied = error is ZenoraApiException &&
          (error.statusCode == 403 ||
              error.message == 'FORBIDDEN' ||
              error.message == 'ROOM_NOT_FOUND');
      if (denied) {
        showToastMessage('You do not have permission to edit this room.');
        context.pop(false);
        return;
      }

      setState(() {
        _isLoading = false;
        _loadError =
            'Could not load this room. Check your connection and try again.';
      });
    }
  }

  int _asInt(dynamic value, {int fallback = 0}) {
    if (value == true) return 1;
    if (value == false || value == null) return fallback;
    return int.tryParse(value.toString()) ?? fallback;
  }

  String _saveErrorMessage(Object error) {
    final code =
        error is ZenoraApiException ? error.message : error.toString();
    switch (code) {
      case 'PUBLIC_USERNAME_REQUIRED':
        return 'Set a public username for this room on ZenoraChat Web before making it public.';
      case 'CHAT_ID_TAKEN':
        return 'This public username is already in use.';
      case 'ROOM_PROFILE_STATE_MISMATCH':
        return 'The server returned different room details. Refresh and try again.';
      case 'FORBIDDEN':
        return 'Your permission to make this change has been revoked.';
      case 'NAME_REQUIRED':
      case 'ROOM_ID_AND_NAME_REQUIRED':
        return 'Enter a room name.';
      default:
        return 'Could not save room changes: $code';
    }
  }

  Future<void> _saveProfile() async {
    if (_isLoading || _isSaving || _roomProfile == null) return;

    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    final name = _nameController.text.trim();
    final description = _descriptionController.text.trim();
    if (name.isEmpty) {
      _showMessage('Room name cannot be empty.');
      return;
    }

    final profile = _roomProfile!;
    final chatId = (profile['chat_id'] ?? '').toString().trim();
    final profileChanged = name != _initialName ||
        description != _initialDescription ||
        _pendingAvatar != null;
    if (!profileChanged) {
      return;
    }

    setState(() => _isSaving = true);
    var aWriteSucceeded = false;

    try {
      if (profileChanged) {
        final avatarChanged = _pendingAvatar != null;
        await _repository.updateRoomProfile(
          roomId: roomId,
          name: name,
          chatId: chatId,
          bio: description,
          avatar: _pendingAvatar,
        );
        aWriteSucceeded = true;
        if (avatarChanged) {
          ZenoraApiClient.invalidateAvatarCache();
          _pendingAvatar = null;
        }
      }

      final latestProfile = await _repository.fetchRoomProfile(
        roomId: roomId,
      );
      if (!mounted) return;

      final latestName = (latestProfile['name'] ?? name).toString();
      final latestDescription =
          (latestProfile['bio'] ?? description).toString();
      if (latestName.trim() != name ||
          latestDescription.trim() != description) {
        throw const ZenoraApiException('ROOM_PROFILE_STATE_MISMATCH', 502);
      }
      final latestAvatarPath =
          (latestProfile['avatar_path'] ?? '').toString();
      Uint8List? latestAvatar;
      if (latestAvatarPath.isNotEmpty) {
        try {
          latestAvatar = await ZenoraApiClient.instance.downloadAvatarBytes(
            latestAvatarPath,
          );
        } catch (error) {
          debugPrint('[Zenora room editor] refreshed avatar load failed: $error');
        }
      }
      if (!mounted) return;

      _setProfileText(
        name: latestName,
        description: latestDescription,
      );
      setState(() {
        _roomProfile = latestProfile;
        _initialName = latestName.trim();
        _initialDescription = latestDescription.trim();
        _roomProfile = latestProfile;
        _memberCount = ZenoraRoomProfileRepository.memberCount(latestProfile);
        _avatarBytes = latestAvatar ?? _avatarBytes;
        _pendingAvatar = null;
      });

      try {
        await ref.read(chattingControllerProvider).getUserChats();
      } catch (error) {
        debugPrint('[Zenora room editor] local chat list refresh failed: $error');
      }
      if (mounted) context.pop(true);
    } catch (error) {
      debugPrint('[Zenora room editor] save failed: $error');
      if (!mounted) return;

      if (aWriteSucceeded) {
        // One of several independent existing Web endpoints may have
        // committed before a later request failed. Reload the server snapshot
        // so the next Save cannot unknowingly replay stale values.
        await _loadRoomProfile();
      }
      if (mounted) _showMessage(_saveErrorMessage(error));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _pickRoomPhoto() async {
    if (!_canEditInfo || _isSaving) return;
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
        maxWidth: 1600,
      );
      if (image == null || !mounted) return;

      final file = File(image.path);
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _pendingAvatar = file;
        _avatarBytes = bytes;
      });
    } catch (error) {
      debugPrint('[Zenora room editor] photo selection failed: $error');
      if (mounted) _showMessage('Could not read the selected room photo.');
    }
  }

  Future<void> _openRoomTypePage() async {
    if (!_canManageRoom || _isSaving) return;
    final updated = await context.push<bool>(
      Routes.roomTypeScreen,
      extra: widget.chatModel,
    );
    if (updated != true || !mounted) return;
    _roomTypeWasUpdated = true;
    await _refreshRoomTypeSnapshot();
  }

  /// Refresh only server-owned room capabilities and visibility metadata.
  /// Do not reload the whole profile editor here: the user may have unsaved
  /// name, description, photo or posting-policy changes in this screen.
  Future<void> _refreshRoomTypeSnapshot() async {
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    if (roomId <= 0) return;
    try {
      final profile = await _repository.fetchRoomProfile(roomId: roomId);
      if (!mounted) return;
      if (!ZenoraRoomProfileRepository.canOpenManagementHome(profile)) {
        showToastMessage('Your room-management permissions have changed.');
        if (mounted) context.pop(false);
        return;
      }
      setState(() {
        _roomProfile = profile;
        _canEditInfo = ZenoraRoomProfileRepository.canEditRoomInfo(profile);
        _canManageRoom = ZenoraRoomProfileRepository.canManageRoom(profile);
        _canManageAdmins = ZenoraRoomProfileRepository.canManageAdmins(profile);
        _canViewRecentActions =
            ZenoraRoomActivityRepository.canViewRecentActions(profile);
        _canViewMembers = ZenoraRoomMembersRepository.canViewMembers(profile);
        _memberCount = ZenoraRoomProfileRepository.memberCount(profile);
      });
    } catch (error) {
      debugPrint('[Zenora room editor] room type snapshot refresh failed: $error');
      if (mounted) {
        _showMessage(
          'Room type was saved, but the latest room details could not be refreshed.',
        );
      }
    }
  }

  Future<void> _openGroupPermissionsPage() async {
    if (!_canManageRoom || !_isGroup || _isSaving) return;
    final updated = await context.push<bool>(
      Routes.groupPermissionsScreen,
      extra: widget.chatModel,
    );
    if (updated != true || !mounted) return;
    await _refreshRoomTypeSnapshot();
  }

  Future<void> _openAdministrators() async {
    if (!_canManageAdmins || _isSaving) return;
    await context.push<bool>(
      Routes.roomAdminsScreen,
      extra: widget.chatModel,
    );
    if (mounted) await _refreshRoomTypeSnapshot();
  }

  Future<void> _openRecentActions() async {
    if (!_canViewRecentActions || _isSaving) return;
    await context.push<void>(
      Routes.roomRecentActionsScreen,
      extra: widget.chatModel,
    );
  }

  Future<void> _confirmDiscard() async {
    if (_discardDialogOpen || _isSaving || !_hasUnsavedChanges) return;
    _discardDialogOpen = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your unsaved room changes will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    _discardDialogOpen = false;
    if (discard == true && mounted) {
      context.pop(_roomTypeWasUpdated);
    }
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
          style: const TextStyle(
            color: Palette.accentText,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.35,
          ),
        ),
      ),
    );
  }

  Widget _managementRow({
    required IconData icon,
    required String title,
    String? subtitle,
    String? value,
    Widget? trailing,
    VoidCallback? onTap,
    bool showDivider = true,
  }) {
    return Material(
      color: Palette.secondary,
      child: Column(
        children: [
          ListTile(
            minVerticalPadding: 8,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: Icon(icon, size: 23, color: Palette.accentText),
            title: Text(
              title,
              style: const TextStyle(
                color: Palette.primaryText,
                fontSize: 16,
                fontWeight: FontWeight.w400,
              ),
            ),
            subtitle: subtitle == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      subtitle,
                      style: const TextStyle(
                        color: Palette.accentText,
                        fontSize: 13,
                      ),
                    ),
                  ),
            trailing: trailing ??
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (value != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Text(
                          value,
                          style: const TextStyle(
                            color: Palette.accentText,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    if (onTap != null)
                      const Icon(
                        Icons.chevron_right,
                        color: Palette.accentText,
                      ),
                  ],
                ),
            onTap: _isSaving ? null : onTap,
          ),
          if (showDivider)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 56),
              child: Divider(height: 1, thickness: 0.5, color: Palette.trinary),
            ),
        ],
      ),
    );
  }

  Widget _profileHeader() {
    final title = _isGroup ? 'Group name' : 'Channel name';
    return Container(
      color: Palette.secondary,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: _canEditInfo ? _pickRoomPhoto : null,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: _avatarBytes == null
                          ? getRandomColor(_nameController.text)
                          : null,
                      backgroundImage: _avatarBytes == null
                          ? null
                          : MemoryImage(_avatarBytes!),
                      child: _avatarBytes == null
                          ? Text(
                              getInitials(_nameController.text),
                              style: const TextStyle(
                                color: Palette.primaryText,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : null,
                    ),
                    if (_canEditInfo)
                      PositionedDirectional(
                        end: -2,
                        bottom: -2,
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: Palette.primary,
                          child: const Icon(
                            Icons.camera_alt,
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 17),
              Expanded(
                child: TextField(
                  controller: _nameController,
                  enabled: !_isSaving && _canEditInfo,
                  maxLength: 128,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(
                    color: Palette.primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    hintText: title,
                    hintStyle: const TextStyle(color: Palette.accentText),
                    counterText: '',
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    enabledBorder: const UnderlineInputBorder(
                      borderSide: BorderSide(color: Palette.primary),
                    ),
                    focusedBorder: const UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: Palette.primary,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _descriptionController,
            enabled: !_isSaving && _canEditInfo,
            minLines: 2,
            maxLines: 5,
            maxLength: 255,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(
              color: Palette.primaryText,
              fontSize: 15,
              height: 1.35,
            ),
            decoration: const InputDecoration(
              hintText: 'Description',
              hintStyle: TextStyle(color: Palette.accentText),
              counterStyle: TextStyle(
                color: Palette.accentText,
                fontSize: 11,
              ),
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          ),
          if (_canEditInfo)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _isSaving ? null : _pickRoomPhoto,
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Set profile photo'),
                style: TextButton.styleFrom(
                  foregroundColor: Palette.primary,
                  padding: EdgeInsets.zero,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        _profileHeader(),
        if (_canManageRoom) ...[
          _sectionCaption('Group Settings'),
          _managementRow(
            icon: _isPublic ? Icons.public : Icons.lock_outline,
            title: _isGroup ? 'Group Type' : 'Channel Type',
            subtitle: _isPublic
                ? 'Anyone can find this ' + _roomLabel
                : 'Private ' + _roomLabel,
            value: _isPublic ? 'Public' : 'Private',
            onTap: _openRoomTypePage,
            showDivider: _isGroup,
          ),
          if (_isGroup)
            _managementRow(
              icon: Icons.tune_rounded,
              title: 'Permissions',
              subtitle: 'Manage what members can send and do',
              onTap: _openGroupPermissionsPage,
              showDivider: false,
            ),
        ],
        if (_canViewMembers) ...[
          _sectionCaption('Members'),
          _managementRow(
            icon: Icons.group_outlined,
            title: _isGroup ? 'Members' : 'Subscribers',
            subtitle: 'View and manage the people in this conversation',
            value: _memberCount.toString(),
            onTap: () => context.push(
              MembersScreen.route,
              extra: widget.chatModel,
            ),
            showDivider: false,
          ),
        ],
        if (_canManageAdmins || _canViewRecentActions) ...[
          _sectionCaption('Administration'),
          if (_canManageAdmins)
            _managementRow(
              icon: Icons.admin_panel_settings_outlined,
              title: 'Administrators',
              subtitle: 'Manage administrators and their privileges',
              onTap: _openAdministrators,
              showDivider: _canViewRecentActions,
            ),
          if (_canViewRecentActions)
            _managementRow(
              icon: Icons.history_rounded,
              title: 'Recent Actions',
              subtitle: 'Review administrator activity from the last 48 hours',
              onTap: _openRecentActions,
              showDivider: false,
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _canEditInfo
        ? (_isGroup ? 'Edit Group' : 'Edit Channel')
        : (_isGroup ? 'Manage Group' : 'Manage Channel');
    return PopScope<Object?>(
      canPop: !_hasUnsavedChanges && !_isSaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_isSaving) {
          _confirmDiscard();
        }
      },
      child: Scaffold(
        backgroundColor: Palette.background,
        appBar: AppBar(
          backgroundColor: Palette.secondary,
          elevation: 0,
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: _isSaving
                ? null
                : () {
                    if (_hasUnsavedChanges) {
                      _confirmDiscard();
                    } else {
                      context.pop(_roomTypeWasUpdated);
                    }
                  },
          ),
          title: Text(
            title,
            style: const TextStyle(
              color: Palette.primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w500,
            ),
          ),
          actions: [
            if (_hasUnsavedChanges)
              TextButton(
                onPressed: _isSaving ? null : _saveProfile,
                style: TextButton.styleFrom(
                  foregroundColor: Palette.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text(
                        'Save',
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
                child: CircularProgressIndicator(color: Palette.primary),
              )
            : _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_off_outlined,
                            color: Palette.accentText,
                            size: 36,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Palette.primaryText,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: _loadRoomProfile,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Try Again'),
                          ),
                        ],
                      ),
                    ),
                  )
                : _buildContent(),
      ),
    );
  }
}
