import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy_refresh.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_activity_repository.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_profile_photo_crop_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/members_screen.dart';
import 'package:telware_cross_platform/features/groups/view/widget/zenora_reaction_settings_sheet.dart';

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
  Map<String, dynamic>? _linkedDiscussionGroup;
  List<Map<String, dynamic>> _availableDiscussionGroups =
      <Map<String, dynamic>>[];
  bool _linkedDiscussionGroupLoaded = false;
  bool _loadingDiscussionGroups = false;
  bool _savingDiscussionGroup = false;
  bool _deletingRoom = false;
  String? _discussionGroupError;

  bool get _isGroup => _roomType == 'group';

  bool get _isPublic =>
      (_roomProfile?['visibility'] ?? 'public').toString().toLowerCase() !=
      'private';

  String get _roomLabel => _isGroup ? 'group' : 'channel';

  String get _roomType =>
      (_roomProfile?['type'] ?? widget.chatModel.getChatTypeString())
          .toString()
          .toLowerCase();

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;

  bool get _canManageChannelDiscussion {
    final currentUserId =
        int.tryParse(ref.read(userProvider)?.id ?? '') ?? 0;
    return _roomProfile != null &&
        ZenoraRoomProfileRepository.canManageChannelDiscussion(
          _roomProfile!,
          currentUserId,
        );
  }

  bool get _canDeleteRoom {
    return _roomProfile != null &&
        ZenoraRoomProfileRepository.canDeleteRoom(_roomProfile!);
  }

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
      if (_canManageChannelDiscussion) {
        await _refreshDiscussionGroupSnapshot(showError: false);
      }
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
    final profileTextChanged =
        name != _initialName || description != _initialDescription;
    final avatarChanged = _pendingAvatar != null;
    if (!profileTextChanged && !avatarChanged) return;

    setState(() => _isSaving = true);
    var aWriteSucceeded = false;

    try {
      if (profileTextChanged) {
        await _repository.updateRoomProfile(
          roomId: roomId,
          name: name,
          chatId: chatId,
          bio: description,
          avatar: null,
        );
        aWriteSucceeded = true;
      }
      if (avatarChanged) {
        await _repository.uploadRoomProfilePhoto(roomId, _pendingAvatar!);
        aWriteSucceeded = true;
        ZenoraApiClient.invalidateAvatarCache();
        _pendingAvatar = null;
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
      final file = await pickAndCropZenoraProfilePhoto(
        context,
        ImagePicker(),
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _pendingAvatar = file;
        _avatarBytes = bytes;
      });
    } catch (error) {
      debugPrint('[Zenora room editor] photo selection/crop failed: $error');
      if (mounted) _showMessage('Could not prepare the selected room photo.');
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
      if (_canManageChannelDiscussion) {
        await _refreshDiscussionGroupSnapshot(showError: false);
      }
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

  Future<void> _openReactionSettings() async {
    if (!_canManageRoom || _isSaving || _deletingRoom || _roomId <= 0) {
      return;
    }

    try {
      // Read the canonical policy immediately before opening the sheet. This
      // avoids overwriting a more recent Web/admin change with stale editor data.
      final profile = await _repository.fetchRoomProfile(roomId: _roomId);
      if (!mounted) return;
      final roomType = (profile['type'] ?? '').toString().toLowerCase();
      if (!const <String>{'group', 'channel'}.contains(roomType) ||
          !ZenoraRoomProfileRepository.canManageRoom(profile)) {
        _showMessage('You no longer have permission to manage reactions.');
        return;
      }

      final initialEnabled =
          ZenoraRoomProfileRepository.reactionsEnabledFromRoom(profile);
      final initialAllowlist =
          ZenoraRoomProfileRepository.reactionEmojiAllowlistFromRoom(profile);

      final saved = await ZenoraReactionSettingsSheet.show(
        context,
        initialEnabled: initialEnabled,
        initialAllowedEmojis: initialAllowlist,
        onSave: (enabled, allowedEmojis) async {
          final response = await _repository.updateReactionSettings(
            roomId: _roomId,
            enabled: enabled,
            allowedEmojis: allowedEmojis,
          );
          if (response['ok'] != true) {
            throw StateError(
              (response['error'] ?? 'REACTION_SETTINGS_SAVE_FAILED').toString(),
            );
          }
          final confirmedAllowlist =
              ZenoraRoomProfileRepository.reactionEmojiAllowlistFromRoom(
            response,
          );
          final confirmedEnabled =
              ZenoraRoomProfileRepository.reactionsEnabledFromRoom(response);
          if (confirmedEnabled != enabled ||
              confirmedAllowlist.length != allowedEmojis.length ||
              !confirmedAllowlist.toSet().containsAll(allowedEmojis)) {
            throw StateError('The server did not confirm the requested reaction settings.');
          }
        },
      );
      if (saved != true || !mounted) return;

      await _refreshRoomTypeSnapshot();
      ZenoraReactionPolicyRefresh.notifyRoomChanged(_roomId);
      if (mounted) _showMessage('Reaction settings saved.');
    } catch (error) {
      debugPrint('[Zenora room editor] reaction settings failed: $error');
      if (mounted) {
        _showMessage(
          error is ZenoraApiException
              ? 'Could not save reaction settings: ${error.message}'
              : 'Could not load or save reaction settings. Check your connection and try again.',
        );
      }
    }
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


  Future<void> _refreshDiscussionGroupSnapshot({
    bool showError = true,
  }) async {
    if (!_canManageChannelDiscussion || _roomId <= 0) return;
    setState(() {
      _loadingDiscussionGroups = true;
      _discussionGroupError = null;
    });
    try {
      final snapshot = await _repository.fetchChannelGroupLinks(
        channelRoomId: _roomId,
      );
      if (!mounted) return;
      setState(() {
        _linkedDiscussionGroup = snapshot.linkedGroup;
        _availableDiscussionGroups = snapshot.groups;
        _linkedDiscussionGroupLoaded = true;
        _loadingDiscussionGroups = false;
        _discussionGroupError = null;
      });
    } catch (error) {
      if (!mounted) return;
      final code =
          error is ZenoraApiException ? error.message : error.toString();
      setState(() {
        _linkedDiscussionGroupLoaded = false;
        _loadingDiscussionGroups = false;
        _discussionGroupError = code;
      });
      if (showError) _showMessage(_discussionGroupErrorMessage(code));
    }
  }

  Future<void> _openDiscussionGroupPicker() async {
    if (!_canManageChannelDiscussion ||
        _savingDiscussionGroup ||
        _isSaving ||
        _deletingRoom) {
      return;
    }
    if (!_linkedDiscussionGroupLoaded) {
      await _refreshDiscussionGroupSnapshot();
    }
    if (!mounted || !_linkedDiscussionGroupLoaded) return;

    final currentId =
        int.tryParse((_linkedDiscussionGroup?['id'] ?? '').toString()) ?? 0;
    final groups = _availableDiscussionGroups;
    var selectedId = currentId;
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(sheetContext).size.height * 0.72,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Discussion Group',
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).primaryText,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            onPressed: () =>
                                Navigator.of(sheetContext).pop(),
                            icon: Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: Text(
                        'Choose one of your groups to link to this channel. Channel posts can then be discussed in the linked group.',
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).secondaryText,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ),
                    Divider(height: 1),
                    Expanded(
                      child: groups.isEmpty && currentId == 0
                          ? Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'You do not have an eligible group to link yet.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                                ),
                              ),
                            )
                          : ListView(
                              children: [
                                RadioListTile<int>(
                                  value: 0,
                                  groupValue: selectedId,
                                  onChanged: (value) {
                                    if (value != null) {
                                      setSheetState(
                                          () => selectedId = value);
                                    }
                                  },
                                  title: Text(
                                    'No discussion group',
                                    style: TextStyle(
                                        color: ZenoraThemeColors.of(context).primaryText),
                                  ),
                                  subtitle: Text(
                                    'Disconnect the current group',
                                    style: TextStyle(
                                        color: ZenoraThemeColors.of(context).secondaryText,
                                        fontSize: 12),
                                  ),
                                ),
                                if (currentId > 0 &&
                                    !groups.any((group) =>
                                        (int.tryParse(
                                            (group['id'] ?? '').toString()) ??
                                        0) == currentId))
                                  ListTile(
                                    leading: Icon(
                                      Icons.warning_amber_outlined,
                                      color: ZenoraThemeColors.of(context).secondaryText,
                                    ),
                                    title: Text(
                                      (_linkedDiscussionGroup?['name'] ??
                                              'Current linked group')
                                          .toString(),
                                      style: TextStyle(
                                          color: ZenoraThemeColors.of(context).primaryText),
                                    ),
                                    subtitle: Text(
                                      'This group is no longer eligible. Disconnect it to clear the link.',
                                      style: TextStyle(
                                        color: ZenoraThemeColors.of(context).secondaryText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ...groups.map((group) {
                                  final groupId = int.tryParse(
                                          (group['id'] ?? '').toString()) ??
                                      0;
                                  final name =
                                      (group['name'] ?? '').toString();
                                  final members = int.tryParse(
                                          (group['member_count'] ?? '0')
                                              .toString()) ??
                                      0;
                                  return RadioListTile<int>(
                                    value: groupId,
                                    groupValue: selectedId,
                                    onChanged: groupId <= 0
                                        ? null
                                        : (value) {
                                            if (value != null) {
                                              setSheetState(
                                                  () => selectedId = value);
                                            }
                                          },
                                    title: Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: ZenoraThemeColors.of(context).primaryText),
                                    ),
                                    subtitle: Text(
                                      '$members members',
                                      style: TextStyle(
                                        color: ZenoraThemeColors.of(context).secondaryText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                      child: FilledButton(
                        onPressed: () =>
                            Navigator.of(sheetContext).pop(selectedId),
                        child: Text('Save'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (result == null || !mounted || result == currentId) return;

    setState(() => _savingDiscussionGroup = true);
    try {
      await _repository.updateChannelGroupLink(
        channelRoomId: _roomId,
        groupRoomId: result,
      );
      await _refreshDiscussionGroupSnapshot(showError: false);
      if (mounted) {
        _showMessage(
          result == 0
              ? 'Discussion group disconnected.'
              : 'Discussion group linked.',
        );
      }
    } catch (error) {
      if (!mounted) return;
      final code =
          error is ZenoraApiException ? error.message : error.toString();
      _showMessage(_discussionGroupErrorMessage(code));
    } finally {
      if (mounted) setState(() => _savingDiscussionGroup = false);
    }
  }

  String _discussionGroupErrorMessage(String code) {
    switch (code) {
      case 'FORBIDDEN':
        return 'Only the channel owner can change its discussion group.';
      case 'GROUP_ALREADY_LINKED':
        return 'This group is already linked to another channel.';
      case 'GROUP_NOT_ELIGIBLE':
        return 'This group is not available for this channel.';
      case 'CHANNEL_NOT_FOUND':
        return 'The channel could not be found.';
      default:
        return 'Could not update the discussion group: $code';
    }
  }

  Future<void> _confirmDeleteRoom() async {
    if (!_canDeleteRoom || _isSaving || _deletingRoom) return;
    final serverName = _initialName.trim();
    if (serverName.isEmpty || _roomId <= 0) {
      _showMessage('The current room name could not be verified.');
      return;
    }
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        var matches = false;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: ZenoraThemeColors.of(context).surface,
              title: Text(
                'Delete ${_isGroup ? 'group' : 'channel'}?',
                style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'This permanently deletes the room, its messages, members, invite links and room media. This action cannot be undone.',
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).secondaryText,
                      height: 1.4,
                    ),
                  ),
                  SizedBox(height: 14),
                  Text(
                    'Type "$serverName" to confirm.',
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).primaryText,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    onChanged: (value) =>
                        setDialogState(() => matches = value.trim() == serverName),
                    decoration: InputDecoration(
                      hintText: 'Room name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text('Cancel'),
                ),
                TextButton(
                  onPressed: matches
                      ? () => Navigator.of(dialogContext).pop(true)
                      : null,
                  child: Text(
                    'Delete permanently',
                    style: TextStyle(color: Colors.redAccent),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _deletingRoom = true);
    try {
      await _repository.deleteRoom(
        roomId: _roomId,
        confirmationName: serverName,
      );
      try {
        await ref.read(chattingControllerProvider).getUserChats();
      } catch (error) {
        debugPrint('[Zenora room delete] chat list refresh failed: $error');
      }
      if (!mounted) return;
      showToastMessage('${_isGroup ? 'Group' : 'Channel'} deleted.');
      context.go(Routes.home);
    } catch (error) {
      if (!mounted) return;
      final code =
          error is ZenoraApiException ? error.message : error.toString();
      _showMessage(_deleteRoomErrorMessage(code));
    } finally {
      if (mounted) setState(() => _deletingRoom = false);
    }
  }

  String _deleteRoomErrorMessage(String code) {
    switch (code) {
      case 'FORBIDDEN':
        return 'Only the room owner or main site administrator can delete this room.';
      case 'ROOM_CONFIRMATION_MISMATCH':
        return 'The room name changed. Reload the page and confirm the current name.';
      case 'ROOM_NOT_FOUND':
        return 'This room no longer exists.';
      case 'MEDIA_SCHEMA_UNAVAILABLE':
      case 'MEDIA_UPLOAD_SCHEMA_UNAVAILABLE':
        return 'Room deletion is temporarily unavailable because media storage is not ready.';
      default:
        return 'Could not delete the room: $code';
    }
  }

  Future<void> _confirmDiscard() async {
    if (_discardDialogOpen || _isSaving || !_hasUnsavedChanges) return;
    _discardDialogOpen = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Discard changes?'),
        content: Text('Your unsaved room changes will be lost.'),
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
      color: ZenoraThemeColors.of(context).surface,
      child: Column(
        children: [
          ListTile(
            minVerticalPadding: 8,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            leading: Icon(icon, size: 23, color: ZenoraThemeColors.of(context).secondaryText),
            title: Text(
              title,
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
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
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).secondaryText,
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
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).secondaryText,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    if (onTap != null)
                      Icon(
                        Icons.chevron_right,
                        color: ZenoraThemeColors.of(context).secondaryText,
                      ),
                  ],
                ),
            onTap: _isSaving ? null : onTap,
          ),
          if (showDivider)
            Padding(
              padding: EdgeInsetsDirectional.only(start: 56),
              child: Divider(height: 1, thickness: 0.5, color: ZenoraThemeColors.of(context).surfaceSecondary),
            ),
        ],
      ),
    );
  }

  Widget _profileHeader() {
    final title = _isGroup ? 'Group name' : 'Channel name';
    return Container(
      color: ZenoraThemeColors.of(context).surface,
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
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).primaryText,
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
                          backgroundColor: ZenoraThemeColors.of(context).primaryAccent,
                          child: Icon(
                            Icons.camera_alt,
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: 17),
              Expanded(
                child: TextField(
                  controller: _nameController,
                  enabled: !_isSaving && _canEditInfo,
                  maxLength: 128,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).primaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    hintText: title,
                    hintStyle: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                    counterText: '',
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    enabledBorder: const UnderlineInputBorder(
                      borderSide: BorderSide(color: ZenoraThemeColors.of(context).primaryAccent),
                    ),
                    focusedBorder: const UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: ZenoraThemeColors.of(context).primaryAccent,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          TextField(
            controller: _descriptionController,
            enabled: !_isSaving && _canEditInfo,
            minLines: 2,
            maxLines: 5,
            maxLength: 255,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText,
              fontSize: 15,
              height: 1.35,
            ),
            decoration: InputDecoration(
              hintText: 'Description',
              hintStyle: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
              counterStyle: TextStyle(
                color: ZenoraThemeColors.of(context).secondaryText,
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
                onPressed: (_isSaving || _deletingRoom) ? null : _pickRoomPhoto,
                icon: Icon(Icons.photo_camera_outlined, size: 18),
                label: Text('Set profile photo'),
                style: TextButton.styleFrom(
                  foregroundColor: ZenoraThemeColors.of(context).primaryAccent,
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
          _sectionCaption(_isGroup ? 'Group Settings' : 'Channel Settings'),
          _managementRow(
            icon: _isPublic ? Icons.public : Icons.lock_outline,
            title: _isGroup ? 'Group Type' : 'Channel Type',
            subtitle: _isPublic
                ? 'Anyone can find this ' + _roomLabel
                : 'Private ' + _roomLabel,
            value: _isPublic ? 'Public' : 'Private',
            onTap: _openRoomTypePage,
            showDivider: true,
          ),
          if (_isGroup)
            _managementRow(
              icon: Icons.tune_rounded,
              title: 'Permissions',
              subtitle: 'Manage what members can send and do',
              onTap: _openGroupPermissionsPage,
              showDivider: true,
            ),
          _managementRow(
            icon: Icons.add_reaction_outlined,
            title: 'Reactions',
            subtitle: 'Choose which emoji reactions members can use',
            onTap: _openReactionSettings,
            showDivider: _canManageChannelDiscussion,
          ),
          if (_canManageChannelDiscussion)
            _managementRow(
              icon: Icons.forum_outlined,
              title: 'Discussion Group',
              subtitle: _loadingDiscussionGroups
                  ? 'Loading linked group…'
                  : (_linkedDiscussionGroup?['name'] ??
                          (_discussionGroupError == null
                              ? 'Link a discussion group'
                              : 'Tap to retry loading'))
                      .toString(),
              value: _savingDiscussionGroup
                  ? 'Saving'
                  : (_linkedDiscussionGroup == null ? 'Set' : 'Linked'),
              onTap: _savingDiscussionGroup
                  ? null
                  : _openDiscussionGroupPicker,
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
        if (_canDeleteRoom) ...[
          _sectionCaption('Danger Zone'),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            decoration: BoxDecoration(
              color: ZenoraThemeColors.of(context).surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: Icon(
                Icons.delete_forever_outlined,
                color: Colors.redAccent,
              ),
              title: Text(
                'Delete ${_isGroup ? 'Group' : 'Channel'}',
                style: TextStyle(
                  color: Colors.redAccent,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Permanently remove this room and its content',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).secondaryText,
                  fontSize: 12,
                ),
              ),
              trailing: Icon(
                Icons.chevron_right,
                color: ZenoraThemeColors.of(context).secondaryText,
              ),
              enabled: !_deletingRoom && !_isSaving,
              onTap: _confirmDeleteRoom,
            ),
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
      canPop: !_hasUnsavedChanges && !_isSaving && !_deletingRoom,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_isSaving && !_deletingRoom) {
          _confirmDiscard();
        }
      },
      child: Scaffold(
        backgroundColor: ZenoraThemeColors.of(context).appBackground,
        appBar: AppBar(
          backgroundColor: ZenoraThemeColors.of(context).surface,
          elevation: 0,
          leading: IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back),
            onPressed: (_isSaving || _deletingRoom)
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
            style: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w500,
            ),
          ),
          actions: [
            if (_hasUnsavedChanges)
              TextButton(
                onPressed: (_isSaving || _deletingRoom) ? null : _saveProfile,
                style: TextButton.styleFrom(
                  foregroundColor: ZenoraThemeColors.of(context).primaryAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: _isSaving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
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
            ? Center(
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
                            Icons.cloud_off_outlined,
                            color: ZenoraThemeColors.of(context).secondaryText,
                            size: 36,
                          ),
                          SizedBox(height: 12),
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: ZenoraThemeColors.of(context).primaryText,
                            ),
                          ),
                          SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: _loadRoomProfile,
                            icon: Icon(Icons.refresh),
                            label: Text('Try Again'),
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
