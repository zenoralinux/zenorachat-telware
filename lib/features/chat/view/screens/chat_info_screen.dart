
import 'package:flutter/material.dart';
import 'package:flutter_cupertino_datetime_picker/flutter_cupertino_datetime_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/tab_bar_widget.dart';
import 'package:telware_cross_platform/core/view/widget/popup_menu_widget.dart';
import 'package:telware_cross_platform/features/chat/providers/call_provider.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_header_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_toggle_switch_widget.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_activity_repository.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_shared_content_tab.dart';
import 'package:telware_cross_platform/features/user/view/widget/zenora_profile_photo_viewer.dart';

class ChatInfoScreen extends ConsumerStatefulWidget {
  static const String route = '/chat-info';
  final ChatModel chatModel;

  const ChatInfoScreen({super.key, required this.chatModel});

  @override
  ConsumerState<ChatInfoScreen> createState() => _ChatInfoScreen();
}

class _ChatInfoScreen extends ConsumerState<ChatInfoScreen>
    with SingleTickerProviderStateMixin {
  late ChatModel chat = widget.chatModel;
  late TabController _tabController;
  final ZenoraProfileRepository _profileRepository =
      ZenoraProfileRepository.instance;
  bool showAutoDeleteOptions = false;
  bool _canAddMembers = false;
  bool _canViewMembers = false;
  bool _canEditRoomInfo = false;
  bool _canManageRoom = false;
  bool _canManageAdmins = false;
  bool _canViewRecentActions = false;
  bool _isOpeningRoomEditor = false;
  Map<String, dynamic> _roomProfile = <String, dynamic>{};

  String _chatProfileAvatarIdentity() {
    if (chat.type == ChatType.private && !chat.isSavedMessages) {
      final currentUserId = ref.read(userProvider)?.id?.trim() ?? '';
      return chat.userIds
          .map((id) => id.trim())
          .firstWhere(
            (id) => id.isNotEmpty && id != currentUserId,
            orElse: () => '',
          );
    }
    final roomId = chat.id?.trim() ?? '';
    return roomId.isEmpty ? '' : '${chat.type.type}:$roomId';
  }

  bool get _canOpenRoomManagement =>
      _canEditRoomInfo ||
      _canManageRoom ||
      _canManageAdmins ||
      _canViewRecentActions;
  final ZenoraRoomProfileRepository _roomProfileRepository =
      ZenoraRoomProfileRepository.instance;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _refreshRoomCapabilities();
  }

  Future<void> _refreshRoomCapabilities() async {
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0 ||
        !const {'group', 'channel'}.contains(chat.getChatTypeString())) {
      return;
    }
    try {
      final profile =
          await _roomProfileRepository.fetchRoomProfile(roomId: roomId);
      if (!mounted) return;
      setState(() {
        _roomProfile = Map<String, dynamic>.from(profile);
        _canEditRoomInfo =
            ZenoraRoomProfileRepository.canEditRoomInfo(profile);
        _canManageRoom =
            ZenoraRoomProfileRepository.canManageRoom(profile);
        _canManageAdmins =
            ZenoraRoomProfileRepository.canManageAdmins(profile);
        _canViewRecentActions =
            ZenoraRoomActivityRepository.canViewRecentActions(profile);
        _canAddMembers =
            ZenoraRoomProfileRepository.canAddMembers(profile);
        _canViewMembers =
            ZenoraRoomMembersRepository.canViewMembers(profile);
      });
    } catch (error) {
      debugPrint('[Zenora room management] permission refresh failed: $error');
      if (mounted) {
        setState(() {
          _canEditRoomInfo = false;
          _canManageRoom = false;
          _canManageAdmins = false;
          _canViewRecentActions = false;
          _canAddMembers = false;
          _canViewMembers = false;
        });
      }
    }
  }

  Future<void> _openRoomProfileEditor() async {
    if (!_canOpenRoomManagement || _isOpeningRoomEditor) return;

    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0) {
      showToastMessage('This room cannot be managed right now.');
      return;
    }

    // Open the editor immediately. EditGroup loads the latest server profile
    // and independently enforces the Web Change Info capability.
    setState(() => _isOpeningRoomEditor = true);
    try {
      await context.push<bool>(
        Routes.editGroupScreen,
        extra: chat,
      );
      // A child page such as Group Type can persist data independently from the
      // profile editor. Refresh on return even when the editor itself returns
      // false or null, so the header and capability summary cannot stay stale.
      if (mounted) {
        await _refreshRoomProfileInView();
      }
    } catch (error) {
      debugPrint('[Zenora room management] editor navigation failed: $error');
      if (mounted) {
        showToastMessage('Could not open room management. Please try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _isOpeningRoomEditor = false);
      }
    }
  }

  Future<void> _refreshRoomProfileInView() async {
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0) return;
    try {
      final profile =
          await _roomProfileRepository.fetchRoomProfile(roomId: roomId);
      final rawAvatar = (profile['avatar_path'] ?? '').toString();
      final client = ZenoraApiClient.instance;
      final photoBytes = rawAvatar.isEmpty
          ? null
          : await client.downloadAvatarBytes(rawAvatar);
      if (!mounted) return;
      setState(() {
        _roomProfile = Map<String, dynamic>.from(profile);
        chat = chat.copyWith(
          title: (profile['name'] ?? chat.title).toString(),
          description: (profile['bio'] ?? chat.description ?? '').toString(),
          photo: rawAvatar.isEmpty ? chat.photo : client.resolvePublicUrl(rawAvatar),
          photoBytes: photoBytes ?? chat.photoBytes,
        );
      });
      await ref.read(chattingControllerProvider).getUserChats();
      await _refreshRoomCapabilities();
    } catch (error) {
      debugPrint('[Zenora room management] refreshed room profile failed: $error');
      if (mounted) showToastMessage('Room was saved, but its latest profile could not be refreshed.');
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _toggleMute(bool isMuted) {
    if (!isMuted) {
      ref.read(chattingControllerProvider).muteChat(chat, null).then((_) => {
            setState(() {
              chat = chat.copyWith(isMuted: true, muteUntil: null);
            })
          });
    } else {
      ref.read(chattingControllerProvider).unmuteChat(chat).then((_) => {
            setState(() {
              chat = chat.copyWith(isMuted: false, muteUntil: null);
            })
          });
    }
  }

  void _setChatMute(bool mute, DateTime? muteUntil) async {
    if (!mute) {
      ref.read(chattingControllerProvider).unmuteChat(chat).then((_) {
        setState(() {
          chat = chat.copyWith(isMuted: false, muteUntil: null);
        });
      });
    } else {
      ref.read(chattingControllerProvider).muteChat(chat, muteUntil).then((_) {
        setState(() {
          chat = chat.copyWith(isMuted: true, muteUntil: muteUntil);
        });
      });
    }
  }

  bool get _isGroupOrChannel {
    final type = chat.getChatTypeString().toLowerCase();
    return type == 'group' || type == 'channel';
  }

  String get _roomKindLabel =>
      chat.getChatTypeString().toLowerCase() == 'channel' ? 'Channel' : 'Group';

  bool get _canDeleteCurrentRoom =>
      chat.isOwner ||
      _canManageRoom ||
      ZenoraRoomProfileRepository.canDeleteRoom(_roomProfile);

  String _roomActionErrorMessage(Object error, {required bool deleting}) {
    final code = error is ZenoraApiException ? error.message : error.toString();
    return switch (code) {
      'ROOM_OWNER_CANNOT_LEAVE' =>
        'The owner cannot leave this room. Delete it or transfer ownership first.',
      'FORBIDDEN' =>
        'You do not have permission to perform this operation.',
      'ROOM_NOT_FOUND' =>
        'This group or channel no longer exists.',
      'ROOM_CONFIRMATION_MISMATCH' =>
        'The room name did not match. Nothing was deleted.',
      'ROOM_CONFIRMATION_REQUIRED' =>
        'The room name is required to confirm deletion.',
      _ => deleting
          ? 'Could not delete this $_roomKindLabel. Please try again.'
          : 'Could not leave this $_roomKindLabel. Please try again.',
    };
  }

  Future<void> _confirmLeaveRoom() async {
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0 || !_isGroupOrChannel) {
      showToastMessage('This room cannot be left right now.');
      return;
    }

    final kind = _roomKindLabel;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: ZenoraThemeColors.of(context).surface,
        title: Text(
          'Leave $kind?',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).primaryText,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          'You will leave this $kind and it will be removed from your chat list.',
          style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('Cancel', style: TextStyle(color: ZenoraThemeColors.of(context).primaryAccent)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Leave', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    try {
      await _roomProfileRepository.leaveRoom(roomId: roomId);
    } catch (error) {
      if (mounted) {
        showToastMessage(_roomActionErrorMessage(error, deleting: false));
      }
      return;
    }

    var refreshed = false;
    try {
      refreshed = await ref.read(chattingControllerProvider).refreshRoomsConfirmed();
    } catch (error) {
      debugPrint('[Zenora room leave] chat list refresh failed: $error');
    }
    if (!mounted) return;
    if (!refreshed) {
      showToastMessage('You left the $kind, but the chat list could not be refreshed.');
    }
    context.go(Routes.home);
  }

  Future<void> _confirmDeleteRoom() async {
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0 || !_isGroupOrChannel) {
      showToastMessage('This room cannot be deleted right now.');
      return;
    }

    late final Map<String, dynamic> profile;
    try {
      profile = await _roomProfileRepository.fetchRoomProfile(roomId: roomId);
    } catch (error) {
      if (mounted) {
        showToastMessage(_roomActionErrorMessage(error, deleting: true));
      }
      return;
    }
    if (!mounted) return;

    if (!ZenoraRoomProfileRepository.canDeleteRoom(profile)) {
      showToastMessage('Only the room owner or an authorized manager can delete this $_roomKindLabel.');
      return;
    }

    final roomName = (profile['name'] ?? '').toString().trim();
    if (roomName.isEmpty) {
      showToastMessage('The current room name could not be verified.');
      return;
    }

    final nameController = TextEditingController();
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            backgroundColor: ZenoraThemeColors.of(context).surface,
            title: Text(
              'Delete $_roomKindLabel',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
                fontWeight: FontWeight.w600,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This permanently deletes this $_roomKindLabel and its content for everyone. This cannot be undone.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
                ),
                const SizedBox(height: 12),
                Text(
                  'Type "$roomName" to confirm.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameController,
                  autofocus: false,
                  textCapitalization: TextCapitalization.none,
                  style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    hintText: roomName,
                    filled: true,
                    fillColor: ZenoraThemeColors.of(context).appBackground,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text('Cancel', style: TextStyle(color: ZenoraThemeColors.of(context).primaryAccent)),
              ),
              TextButton(
                onPressed: nameController.text.trim() == roomName
                    ? () => Navigator.of(dialogContext).pop(true)
                    : null,
                child: Text('Delete for Everyone', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ),
      );
    } finally {
      nameController.dispose();
    }
    if (!mounted || confirmed != true) return;

    try {
      await _roomProfileRepository.deleteRoom(
        roomId: roomId,
        confirmationName: roomName,
      );
    } catch (error) {
      if (mounted) {
        showToastMessage(_roomActionErrorMessage(error, deleting: true));
      }
      return;
    }

    var refreshed = false;
    try {
      refreshed = await ref.read(chattingControllerProvider).refreshRoomsConfirmed();
    } catch (error) {
      debugPrint('[Zenora room delete] chat list refresh failed: $error');
    }
    if (!mounted) return;
    if (!refreshed) {
      showToastMessage('The $_roomKindLabel was deleted, but the chat list could not be refreshed.');
    }
    context.go(Routes.home);
  }

  void _showMoreSettings() {
    var items = [];
    if (showAutoDeleteOptions) {
      items.addAll([
        {'icon': Icons.arrow_back, 'text': 'Back', 'value': 'no-close'},
        {'icon': Icons.timer_sharp, 'text': '1 day', 'value': 'auto-1d'},
        {'icon': Icons.access_time_rounded, 'text': '1 week', 'value': 'auto-1w'},
        {'icon': Icons.share_arrival_time_outlined, 'text': '1 month', 'value': 'auto-1m'},
        {'icon': Icons.tune_outlined, 'text': 'Customize', 'value': 'customize'},
        {'icon': Icons.do_disturb_alt, 'text': 'Disable', 'value': 'disable-auto', 'color': ZenoraThemeColors.of(context).error},
      ]);
    } else {
      items.addAll([
        {'icon': Icons.more_time, 'text': 'Auto-Delete', 'value': 'no-close',
          'trailing': Icon(Icons.arrow_forward_ios, color: ZenoraThemeColors.of(context).secondaryText, size: 16)},
        {'icon': Icons.voice_chat_outlined, 'text': 'Start Video chat', 'value': 'video-call'},
        {'icon': Icons.search, 'text': 'Search Members', 'value': 'search'},
        {'icon': Icons.add_home_outlined, 'text': 'Add to Home Screen', 'value': 'add-home'},
      ]);
      if (_isGroupOrChannel) {
        final canDelete = _canDeleteCurrentRoom;
        items.add({
          'icon': canDelete ? Icons.delete_outline : Icons.logout_outlined,
          'text': '${canDelete ? 'Delete' : 'Leave'} $_roomKindLabel',
          'value': canDelete ? 'delete-room' : 'leave-room',
          'color': canDelete ? Colors.red : null,
        });
      }
    }

    final renderBox = context.findRenderObject() as RenderBox;
    final position = Offset(renderBox.size.width, -350);

    PopupMenuWidget.showPopupMenu(
        context: context,
        position: position,
        items: items,
        onSelected: _handlePopupMenuSelection
    );
  }

  void _showNotificationSettings(BuildContext context) {
    var items = !chat.isMuted ? [
      {'icon': Icons.music_off_outlined, 'text': 'Disable sound', 'value': 'disable-sound'},
      {'icon': Icons.access_time_rounded, 'text': 'Mute for 30m', 'value': 'mute-30m'},
      {'icon': Icons.notifications_paused_outlined, 'text': 'Mute for...', 'value': 'mute-custom'},
      {'icon': Icons.tune_outlined, 'text': 'Customize', 'value': 'customize'},
      {'icon': Icons.volume_off_outlined, 'text': 'Mute Forever', 'value': 'mute-forever', 'color': ZenoraThemeColors.of(context).error},
    ] : [
      {'icon': Icons.notifications_paused_outlined, 'text': 'Mute for...', 'value': 'mute-custom'},
      {'icon': Icons.tune_outlined, 'text': 'Customize', 'value': 'customize'},
      {'icon': Icons.volume_up_outlined, 'text': 'Unmute', 'value': 'unmute', 'color': ZenoraThemeColors.of(context).success},
    ];

    PopupMenuWidget.showPopupMenu(
        context: context,
        items: items,
        onSelected: _handlePopupMenuSelection
    );
  }

  void _handlePopupMenuSelection(dynamic value) {
    switch (value) {
      case 'no-close':
        showAutoDeleteOptions = !showAutoDeleteOptions;
        break;
      case 'mute-30m':
        _setChatMute(true, DateTime.now().add(const Duration(minutes: 30)));
        break;
      case 'mute-custom':
        DatePicker.showDatePicker(
          context,
          pickerTheme: const DateTimePickerTheme(
            backgroundColor: ZenoraThemeColors.of(context).surface,
            itemTextStyle: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
            confirm: Text(
              'Confirm',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryAccent,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          pickerMode: DateTimePickerMode.time,
          minDateTime: DateTime.now(),
          maxDateTime: DateTime.now().add(const Duration(days: 365)),
          initialDateTime: DateTime.now(),
          dateFormat: 'dd-MMMM-yyyy',
          locale: DateTimePickerLocale.en_us,
          onConfirm: (date, time) {
            _setChatMute(true, date);
          },
        );
        break;
      case 'mute-forever':
        _setChatMute(true, null);
        break;
      case 'unmute':
        _setChatMute(false, null);
        break;
      case 'leave-room':
        _confirmLeaveRoom();
        break;
      case 'delete-room':
        _confirmDeleteRoom();
        break;
      case 'video-call':
        _createGroupCall();
        break;
      default:
        showToastMessage('Coming soon');
    }
  }

  void _createGroupCall() {
    if (ref.read(callStateProvider).voiceCallId == null) {
      ref.read(callStateProvider.notifier).setCaller(true);
      context.push(Routes.callScreen, extra: {
        'chatId': chat.id,
      });
    } else {
      showToastMessage('You are already in a call');
    }
  }

  void _addMembers() {
    context.push(Routes.addMembersScreen, extra: chat.id ?? '');
  }

  Future<void> _openRoomPhotoGallery() async {
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0 || !_isGroupOrChannel || !mounted) return;
    await showZenoraProfilePhotoViewer(
      context: context,
      photos: const <Map<String, dynamic>>[],
      initialIndex: 0,
      title: chat.title,
      ownerId: roomId,
      isOwnProfile: false,
      canManagePhotos: _canEditRoomInfo,
      initialPreviewBytes: chat.photoBytes,
      loadPhotos: () =>
          _roomProfileRepository.fetchRoomProfilePhotos(roomId),
      uploadPhoto: (file) =>
          _roomProfileRepository.uploadRoomProfilePhoto(roomId, file),
      setCurrentPhoto: (photoId) =>
          _roomProfileRepository.setRoomProfilePhotoAsCurrent(roomId, photoId),
      deletePhoto: (photoId) =>
          _roomProfileRepository.deleteRoomProfilePhoto(roomId, photoId),
      onChanged: _refreshRoomProfileInView,
    );
  }

  Future<void> _openMemberProfile(Map<String, dynamic> member) async {
    final userId = (member['id'] ?? '').toString().trim();
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (userId.isEmpty || roomId <= 0 || !mounted) return;
    await context.push<void>(
      Routes.userProfile,
      extra: <String, dynamic>{
        'userId': userId,
        'presenceRoomId': roomId,
      },
    );
  }

  Future<void> _openSharedMedia(Map<String, dynamic> item) async {
    final roomId = int.tryParse(chat.id ?? '') ?? 0;
    if (roomId <= 0 || !mounted) return;
    try {
      final localPath = await _profileRepository.downloadSharedMedia(
        item,
        roomId: roomId,
      );
      if (!mounted) return;
      final mime = (item['mime'] ?? item['mime_type'] ?? '')
          .toString()
          .toLowerCase();
      final mediaKind = (item['media_kind'] ?? '').toString().toLowerCase();
      final isVideo = mime.startsWith('video/') ||
          mediaKind == 'video' ||
          mediaKind == 'video_note';
      final downloadUrl =
          _profileRepository.protectedDownloadUrl(item['file_url']);
      final viewerItem = <String, dynamic>{
        ...item,
        'filePath': localPath,
        'mediaKind': isVideo ? 'video' : 'photo',
        'fileName': item['original_name'] ?? 'shared-media',
        'downloadUrl': downloadUrl,
        'thumbnailUrl': _profileRepository.protectedDownloadUrl(
          item['thumbnail_url'],
        ),
      };
      final messageId =
          int.tryParse((item['message_id'] ?? '').toString()) ?? 0;
      final uploadId =
          int.tryParse((item['upload_id'] ?? '').toString()) ?? 0;
      await showZenoraMediaViewer(
        context: context,
        items: <Map<String, dynamic>>[viewerItem],
        initialIndex: 0,
        caption: (item['caption'] ?? '').toString(),
        senderName: (item['sender_display_name'] ??
                item['sender_username'] ??
                chat.title)
            .toString(),
        timestamp: DateTime.tryParse((item['created_at'] ?? '').toString()) ??
            DateTime.now(),
        messageKey: 'room_profile_' +
            roomId.toString() +
            '_' +
            messageId.toString() +
            '_' +
            uploadId.toString(),
        roomId: roomId,
        messageId: messageId,
        uploadId: uploadId,
      );
    } catch (error) {
      if (mounted) showToastMessage('Could not open this media');
      debugPrint('[Zenora room profile] media viewer failed: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    print("Chat: $chat");
    final roomPublicUsername =
        ZenoraRoomProfileRepository.roomPublicUsername(_roomProfile);
    final roomBio = ZenoraRoomProfileRepository.roomBio(_roomProfile);
    final roomMemberCount = ZenoraRoomProfileRepository.roomMemberCount(
      _roomProfile,
      fallback: chat.userIds.length,
    );
    final hasRoomInfo =
        roomPublicUsername.isNotEmpty || roomBio.isNotEmpty;
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).appBackground,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            backgroundColor: ZenoraThemeColors.of(context).surfaceSecondary,
            expandedHeight: 145.0,
            toolbarHeight: 80,
            floating: false,
            pinned: true,
            leading: IconButton(
                icon: Icon(Icons.arrow_back),
                onPressed: () => context.pop()),
            actions: [
              if (_canOpenRoomManagement) ...[
                IconButton(
                  tooltip: 'Manage group or channel',
                  icon: _isOpeningRoomEditor
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.edit),
                  onPressed:
                      _isOpeningRoomEditor ? null : _openRoomProfileEditor,
                ),
                const SizedBox(width: 16),
              ],
              IconButton(
                  onPressed: _showMoreSettings,
                  icon: Icon(Icons.more_vert)),
            ],
            flexibleSpace: LayoutBuilder(
              builder: (context, constraints) {
                return FlexibleSpaceBar(
                  title: ProfileHeader(
                    constraints: constraints,
                    photoBytes: chat.photoBytes,
                    displayName: chat.title,
                    substring: '$roomMemberCount members',
                    avatarIdentity: _chatProfileAvatarIdentity(),
                    onPhotoTap:
                        _isGroupOrChannel ? _openRoomPhotoGallery : null,
                  ),
                  centerTitle: true,
                  background: Container(
                    alignment: Alignment.topLeft,
                    color: ZenoraThemeColors.of(context).surfaceSecondary,
                    padding: EdgeInsets.zero,
                  ),
                );
              },
            ),
          ),
          if (hasRoomInfo)
            SliverToBoxAdapter(
              child: SettingsSection(
                title: 'Info',
                settingsOptions: [],
                actions: [
                  if (roomPublicUsername.isNotEmpty)
                    SettingsOptionWidget(
                      icon: null,
                      text: '@$roomPublicUsername',
                      subtext: 'Username',
                      showDivider: roomBio.isNotEmpty,
                    ),
                  if (roomBio.isNotEmpty)
                    SettingsOptionWidget(
                      icon: null,
                      text: roomBio,
                      subtext: 'Bio',
                      showDivider: false,
                    ),
                ],
              ),
            ),
          SliverToBoxAdapter(
              child: Container(
            color: ZenoraThemeColors.of(context).surface,
            child: SettingsToggleSwitchWidget(
              text: 'Notifications',
              subtext: 'Custom', // TODO: Update this to be dynamic
              isChecked: !chat.isMuted,
              onToggle: _toggleMute,
              onTap: _showNotificationSettings,
              oneFunction: false,
              showDivider: false,
            ),
          )),
          SliverToBoxAdapter(
            child: Container(
              color: ZenoraThemeColors.of(context).appBackground,
              height: Dimensions.sectionGaps,
            ),
          ),
          SliverToBoxAdapter(
            child: Container(
              color: ZenoraThemeColors.of(context).surface,
              child: Column(
                children: [
                  if (_canViewMembers)
                    ListTile(
                      contentPadding: const EdgeInsetsDirectional.fromSTEB(22, 0, 16, 0),
                      leading: Icon(
                        Icons.people_outline,
                        color: ZenoraThemeColors.of(context).primaryAccent,
                      ),
                      title: Text(
                        'Members',
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).primaryAccent,
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      subtitle: Text(
                        'View members and administrator permissions',
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).secondaryText,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () => context.push(Routes.membersScreen, extra: chat),
                    ),
                  if (_canAddMembers)
                    ListTile(
                      contentPadding: const EdgeInsetsDirectional.fromSTEB(22, 0, 16, 0),
                      leading: Icon(
                        Icons.person_add_outlined,
                        color: ZenoraThemeColors.of(context).primaryAccent,
                      ),
                      title: Text(
                        'Add Members',
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).primaryAccent,
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      onTap: _addMembers,
                    ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Material(
              child: Container(
                color: ZenoraThemeColors.of(context).appBackground,
                height: Dimensions.sectionGaps,
              ),
            ),
          ),
          SliverToBoxAdapter(
              child: Container(
            color: ZenoraThemeColors.of(context).surface,
            child: Column(children: [
              TabBarWidget(
                controller: _tabController,
                isScrollable: true,
                tabs: [
                  Tab(text: 'Media'),
                  Tab(text: 'Files'),
                  Tab(text: 'Music'),
                  Tab(text: 'Voice'),
                  Tab(text: 'GIFs'),
                  Tab(text: 'Members'),
                ],
              ),
              SizedBox(
                height: 390,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    ProfileSharedContentTab(
                      type: 'media',
                      roomId: int.tryParse(chat.id ?? '') ?? 0,
                      profileUserId: 0,
                      onOpenMedia: _openSharedMedia,
                    ),
                    ProfileSharedContentTab(
                      type: 'files',
                      roomId: int.tryParse(chat.id ?? '') ?? 0,
                      profileUserId: 0,
                    ),
                    ProfileSharedContentTab(
                      type: 'music',
                      roomId: int.tryParse(chat.id ?? '') ?? 0,
                      profileUserId: 0,
                    ),
                    ProfileSharedContentTab(
                      type: 'voice',
                      roomId: int.tryParse(chat.id ?? '') ?? 0,
                      profileUserId: 0,
                      onOpenMedia: _openSharedMedia,
                    ),
                    ProfileSharedContentTab(
                      type: 'gifs',
                      roomId: int.tryParse(chat.id ?? '') ?? 0,
                      profileUserId: 0,
                      onOpenMedia: _openSharedMedia,
                    ),
                    ProfileSharedContentTab(
                      type: 'members',
                      roomId: int.tryParse(chat.id ?? '') ?? 0,
                      profileUserId: 0,
                      onOpenUser: _openMemberProfile,
                    ),
                  ],
                ),
              )
            ]),
          )),
        ],
      ),
    );
  }
}
