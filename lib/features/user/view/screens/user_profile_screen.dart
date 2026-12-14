import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/tab_bar_widget.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/auth/view/widget/title_element.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/providers/call_provider.dart';
import 'package:telware_cross_platform/features/chat/view/screens/chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_header_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_shared_content_tab.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/zenora_profile_photo_viewer.dart';
import 'package:telware_cross_platform/features/user/view_model/user_state.dart';

import '../../view_model/user_view_model.dart';

class UserProfileScreen extends ConsumerStatefulWidget {
  static const String route = '/user-profile';
  final String? userId;
  final UserModel? initialUser;
  final int? roomId;
  final int? presenceRoomId;

  const UserProfileScreen({
    super.key,
    this.userId,
    this.initialUser,
    this.roomId,
    this.presenceRoomId,
  });

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreen();
}

class _UserProfileScreen extends ConsumerState<UserProfileScreen>
    with SingleTickerProviderStateMixin {
  late UserModel? _user;
  late final bool _isCurrentUser;
  late final TabController _tabController;
  final ZenoraProfileRepository _profileRepository =
      ZenoraProfileRepository.instance;

  int _roomId = 0;
  int _presenceRoomId = 0;
  List<Map<String, dynamic>> _profilePhotos = <Map<String, dynamic>>[];
  Map<String, dynamic>? _personalChannel;
  bool _identitySnapshotLoaded = false;
  bool _profileBusy = false;
  int _activeProfileTabIndex = 0;

  @override
  void initState() {
    super.initState();
    final localUser = ref.read(userLocalRepositoryProvider).getUser()!;
    final targetUserId = widget.userId ?? widget.initialUser?.id;
    _isCurrentUser = targetUserId == null || targetUserId == localUser.id;
    _tabController = TabController(length: _isCurrentUser ? 2 : 6, vsync: this);
    _tabController.addListener(_handleProfileTabChanged);
    _user = _isCurrentUser
        ? localUser
        : widget.initialUser ??
            ref.read(chatsViewModelProvider.notifier)
                .getOtherUsers()[targetUserId];
    _roomId = widget.roomId ?? 0;
    _presenceRoomId = widget.presenceRoomId ?? 0;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadProfileData();
    });
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleProfileTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  void _handleProfileTabChanged() {
    if (_isCurrentUser || _tabController.indexIsChanging) return;
    final nextIndex = _tabController.index;
    if (nextIndex == _activeProfileTabIndex || !mounted) return;
    setState(() => _activeProfileTabIndex = nextIndex);
  }

  int _profileUserId() {
    return int.tryParse(widget.userId ?? widget.initialUser?.id ?? _user?.id ?? '') ?? 0;
  }

  void _resolvePrivateRoom(UserModel profile) {
    if (_roomId > 0 || _isCurrentUser) return;
    final myUser = ref.read(userLocalRepositoryProvider).getUser();
    if (myUser == null) return;
    final chat = ref.read(chatsViewModelProvider.notifier).getChat(
          myUser,
          profile,
          ChatType.private,
        );
    _roomId = int.tryParse(chat.id ?? '') ?? 0;
  }

  Future<void> _loadProfileData() async {
    final targetId = _profileUserId();
    if (targetId <= 0) return;
    if (mounted) {
      setState(() {
        _profileBusy = true;
        if (!_isCurrentUser) _identitySnapshotLoaded = false;
      });
    }

    UserModel? profile;
    Map<String, dynamic>? personalChannel;
    var personalChannelLoaded = false;
    List<Map<String, dynamic>>? profilePhotos;

    // A failure in one profile surface must not prevent the others from loading.
    // In particular, a privacy-filtered identity request must not suppress the
    // public personal-channel card or the profile-photo gallery.
    if (!_isCurrentUser && _roomId <= 0) {
      try {
        _roomId = await _profileRepository.findPrivateRoomId(targetId);
      } catch (error) {
        debugPrint('[Zenora profile] private room lookup failed: $error');
      }
    }
    if (!_isCurrentUser && _presenceRoomId <= 0) {
      _presenceRoomId = _roomId;
    }

    try {
      profile = await _profileRepository.fetchUserProfile(
        userId: targetId,
        isCurrentUser: _isCurrentUser,
        roomId: _presenceRoomId,
      );
      if (profile != null && widget.initialUser != null) {
        final initial = widget.initialUser!;
        if (profile.photo == null && initial.photo != null) {
          profile = profile.copyWith(
            photo: initial.photo,
            photoBytes: initial.photoBytes,
          );
        }
      }
      if (profile != null && _roomId <= 0) {
        _resolvePrivateRoom(profile);
      }
    } catch (error) {
      debugPrint('[Zenora profile] identity snapshot failed: $error');
    }

    try {
      personalChannel = await _profileRepository.fetchPersonalChannel(targetId);
      personalChannelLoaded = true;
    } catch (error) {
      debugPrint('[Zenora profile] personal channel refresh failed: $error');
    }

    try {
      profilePhotos = await _profileRepository.fetchProfilePhotos(targetId);
    } catch (error) {
      debugPrint('[Zenora profile] profile photo list failed: $error');
    }

    if (!mounted) return;
    if (_isCurrentUser && profile != null) {
      try {
        await ref.read(userLocalRepositoryProvider).setUser(profile);
        ref.read(userProvider.notifier).update((_) => profile);
      } catch (error) {
        debugPrint('[Zenora profile] local profile cache update failed: $error');
      }
    }
    if (!mounted) return;
    setState(() {
      if (profile != null) _user = profile;
      if (!_isCurrentUser && profile != null) _identitySnapshotLoaded = true;
      if (personalChannelLoaded) _personalChannel = personalChannel;
      if (profilePhotos != null) {
        _profilePhotos = profilePhotos;
      }
      _profileBusy = false;
    });
  }

  void _createChat() {
    if (_user == null) return;
    final myUser = ref.read(userLocalRepositoryProvider).getUser()!;
    final ChatModel chat = ref.read(chatsViewModelProvider.notifier).getChat(
          myUser,
          _user!,
          ChatType.private,
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.go(Routes.home);
      context.push(ChatScreen.route, extra: chat);
    });
  }

  Future<void> _openProfilePhotoGallery() async {
    final ownerId = _profileUserId();
    if (ownerId <= 0 || _profileBusy) return;
    try {
      final photos = await _profileRepository.fetchProfilePhotos(ownerId);
      if (!mounted) return;
      if (!_isCurrentUser && photos.isEmpty) return;
      var currentIndex = photos.indexWhere((photo) {
        final value = photo['is_current'];
        return value == true || value == 1 || value == '1';
      });
      if (currentIndex < 0) currentIndex = 0;
      await showZenoraProfilePhotoViewer(
        context: context,
        photos: photos,
        initialIndex: currentIndex,
        title: _displayName(),
        ownerId: ownerId,
        isOwnProfile: _isCurrentUser,
        onChanged: _loadProfileData,
      );
    } catch (error) {
      if (mounted) showToastMessage('Could not open profile photos');
      debugPrint('[Zenora profile] gallery open failed: ' + error.toString());
    }
  }

  String _displayName() {
    final user = _user;
    if (user == null) return 'Profile';
    final fullName = user.screenFirstName + ' ' + user.screenLastName;
    final trimmedName = fullName.trim();
    return trimmedName.isEmpty ? 'ZenoraChat user' : trimmedName;
  }

  Future<void> _deleteCurrentPhoto() async {
    if (!_isCurrentUser || _profilePhotos.isEmpty) return;
    final current = _profilePhotos.where((photo) {
      final value = photo['is_current'];
      return value == true || value == 1 || value == '1';
    }).toList();
    final target = current.isNotEmpty ? current.first : _profilePhotos.first;
    final photoId = int.tryParse((target['id'] ?? '').toString()) ?? 0;
    if (photoId <= 0) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete profile photo?'),
        content: const Text('This photo will be removed from your profile.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    try {
      await _profileRepository.deleteProfilePhoto(photoId);
      await _loadProfileData();
    } catch (error) {
      if (mounted) showToastMessage('Could not delete profile photo');
      debugPrint('[Zenora profile] photo delete failed: ' + error.toString());
    }
  }

  Future<void> _openPersonalChannel() async {
    final channel = _personalChannel;
    if (channel == null || !mounted) return;
    final channelId = int.tryParse((channel['id'] ?? '').toString()) ?? 0;
    if (channelId <= 0) return;

    final existing = ref.read(chatsViewModelProvider).where(
          (chat) => chat.id == channelId.toString(),
        );
    final chat = existing.isNotEmpty
        ? existing.first
        : ChatModel(
            id: channelId.toString(),
            title: (channel['name'] ?? 'Personal channel').toString(),
            userIds: <String>[],
            admins: <String>[],
            creators: <String>[],
            type: ChatType.channel,
            messages: <MessageModel>[],
            photo: ZenoraApiClient.instance.avatarThumbnailUrl(
              channel['avatar_path'],
            ),
            description: (channel['bio'] ?? '').toString(),
            memberCount:
                int.tryParse((channel['member_count'] ?? '').toString()) ?? 0,
            isVerified: channel['is_verified'] == true ||
                channel['is_verified'] == 1,
          );
    context.push(ChatScreen.route, extra: chat);
  }

  Future<void> _editCurrentProfile() async {
    await context.push(Routes.profileInfo);
    if (mounted) await _loadProfileData();
  }

  Widget _buildPersonalChannelCard(
    Map<String, dynamic> channel,
    Map<String, dynamic>? latestPost,
  ) {
    final name = (channel['name'] ?? 'Personal channel').toString().trim();
    final handle = (channel['chat_id'] ?? '').toString().trim();
    final bio = (channel['bio'] ?? '').toString().trim();
    final avatarPath = (channel['avatar_path'] ?? '').toString().trim();
    final avatarUrl = _profileRepository.publicMediaUrl(avatarPath);
    final memberCount =
        int.tryParse((channel['member_count'] ?? '').toString()) ?? 0;
    final isVerified = channel['is_verified'] == true ||
        channel['is_verified'].toString() == '1';

    final postText = (latestPost?['text'] ?? '').toString().trim();
    final rawMedia = latestPost?['media_items'];
    final mediaItems = rawMedia is List
        ? rawMedia
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false)
        : <Map<String, dynamic>>[];
    final firstMedia = mediaItems.isEmpty ? null : mediaItems.first;
    final rawDate = (latestPost?['created_at'] ?? '').toString();
    final parsedDate =
        DateTime.tryParse(rawDate.replaceFirst(' ', 'T'))?.toLocal();
    final dateLabel = parsedDate == null
        ? rawDate
        : '${parsedDate.year.toString().padLeft(4, '0')}/'
            '${parsedDate.month.toString().padLeft(2, '0')}/'
            '${parsedDate.day.toString().padLeft(2, '0')} '
            '${parsedDate.hour.toString().padLeft(2, '0')}:'
            '${parsedDate.minute.toString().padLeft(2, '0')}';

    Widget? mediaPreview;
    if (firstMedia != null) {
      final visualType = (firstMedia['visual_type'] ?? 'icon').toString();
      final rawPreview =
          (firstMedia['preview_url'] ?? firstMedia['file_url'] ?? '')
              .toString();
      final previewUrl = _profileRepository.publicMediaUrl(rawPreview);
      final kind = (firstMedia['kind'] ?? '').toString();
      if (visualType == 'image' && previewUrl.isNotEmpty) {
        mediaPreview = Image.network(
          previewUrl,
          width: 76,
          height: 68,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            width: 76,
            height: 68,
            color: Palette.trinary,
            alignment: Alignment.center,
            child: const Icon(Icons.broken_image_outlined),
          ),
        );
      } else {
        final icon = kind == 'video' || kind == 'video_note'
            ? Icons.play_circle_outline
            : kind == 'voice'
                ? Icons.mic_none
                : kind == 'audio'
                    ? Icons.music_note
                    : kind == 'sticker'
                        ? Icons.emoji_emotions_outlined
                        : Icons.insert_drive_file_outlined;
        mediaPreview = Container(
          width: 76,
          height: 68,
          color: Palette.trinary,
          alignment: Alignment.center,
          child: Icon(icon, size: 26, color: Palette.accentText),
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Material(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _openPersonalChannel,
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 25,
                      backgroundColor: Palette.trinary,
                      backgroundImage:
                          avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                      child: avatarUrl.isEmpty
                          ? const Icon(Icons.campaign_outlined, size: 23)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name.isEmpty ? 'Personal channel' : name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (isVerified) ...[
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.verified,
                                  size: 16,
                                  color: Palette.primary,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (handle.isNotEmpty) '@$handle',
                              '$memberCount subscribers',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Palette.accentText,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Palette.accentText,
                    ),
                  ],
                ),
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    bio,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
                const SizedBox(height: 13),
                const Divider(height: 1, color: Palette.trinary),
                const SizedBox(height: 11),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Latest post',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (dateLabel.isNotEmpty)
                      Text(
                        dateLabel,
                        style: TextStyle(
                          color: Palette.accentText,
                          fontSize: 10,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                if (latestPost == null)
                  Text(
                    'No posts in this channel yet.',
                    style: TextStyle(color: Palette.accentText, fontSize: 13),
                  )
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (mediaPreview != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: mediaPreview,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          postText.isNotEmpty
                              ? postText
                              : (firstMedia == null
                                  ? 'Post content'
                                  : (firstMedia['label'] ??
                                          firstMedia['name'] ??
                                          'Media')
                                      .toString()),
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: postText.isEmpty
                                ? Palette.accentText
                                : Palette.primaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (mediaItems.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${mediaItems.length} media items',
                      style: TextStyle(
                        color: Palette.accentText,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSharedMedia(Map<String, dynamic> item) async {
    if (_roomId <= 0 || !mounted) return;
    try {
      final localPath = await _profileRepository.downloadSharedMedia(
        item,
        roomId: _roomId,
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
                _displayName())
            .toString(),
        timestamp: DateTime.tryParse((item['created_at'] ?? '').toString()) ??
            DateTime.now(),
        messageKey: 'profile_' +
            _roomId.toString() +
            '_' +
            messageId.toString() +
            '_' +
            uploadId.toString(),
        roomId: _roomId,
        messageId: messageId,
        uploadId: uploadId,
      );
    } catch (error) {
      if (mounted) showToastMessage('Could not open this media');
      debugPrint('[Zenora profile] media viewer failed: ' + error.toString());
    }
  }

  Future<void> _openCommonGroup(Map<String, dynamic> group) async {
    final id = int.tryParse((group['id'] ?? '').toString()) ?? 0;
    if (id <= 0) return;
    final groupChat = ChatModel(
      id: id.toString(),
      title: (group['name'] ?? 'Group').toString(),
      userIds: <String>[],
      admins: <String>[],
      creators: <String>[],
      type: ChatType.group,
      messages: <MessageModel>[],
      photo: ZenoraApiClient.instance.avatarThumbnailUrl(
        group['avatar_path'],
      ),
      memberCount: int.tryParse((group['member_count'] ?? '').toString()) ?? 0,
    );
    context.push(ChatScreen.route, extra: groupChat);
  }

  Widget _ownProfilePlaceholder() {
    return const Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        LottieViewer(
          path: 'assets/tgs/EasterDuck.tgs',
          width: 100,
          height: 100,
        ),
        TitleElement(
          name: 'To be implemented',
          color: Palette.primaryText,
          fontSize: Sizes.primaryText - 2,
          fontWeight: FontWeight.bold,
          padding: EdgeInsets.only(bottom: 0, top: 10),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UserState>(userViewModelProvider, (previous, next) {
      if (next.type == UserStateType.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.message ?? 'Profile updated successfully')),
        );
      } else if (next.type == UserStateType.fail) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.message ?? 'Failed to update profile')),
        );
      }
    });

    final user = _user;
    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final displayName = _displayName();
    final phone = user.phone.trim();
    final publicUsername = (user.publicUsername ?? '').trim();
    // The API returns this field only when the viewer is permitted to see the
    // private login identity. Never substitute it for the public username.
    final privateUsername =
        (_isCurrentUser || _identitySnapshotLoaded) ? user.username.trim() : '';
    final bio = user.bio.trim();
    final rawLatestPost = _personalChannel?['latest_post'];
    final latestPost = rawLatestPost is Map
        ? Map<String, dynamic>.from(rawLatestPost)
        : null;

    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: 145.0,
                toolbarHeight: 80,
                floating: false,
                pinned: true,
                leading: const BackButton(),
                actions: [
                  if (_isCurrentUser) ...[
                    IconButton(
                      icon: const Icon(Icons.edit),
                      onPressed: _editCurrentProfile,
                    ),
                  ] else ...[
                    IconButton(
                      key: CallKeys.startCallButton,
                      icon: const Icon(Icons.call),
                      onPressed: () {
                        if (ref.read(callStateProvider).voiceCallId != null) {
                          showToastMessage('You are already in a call');
                          return;
                        }
                        ref.read(callStateProvider.notifier).setCaller(true);
                        context.push(
                          Routes.callScreen,
                          extra: {'user': _user, 'voiceCallId': null},
                        );
                      },
                    )
                  ],
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    color: Palette.secondary,
                    icon: const Icon(Icons.more_vert),
                    onSelected: (String result) {
                      if (result == 'delete') _deleteCurrentPhoto();
                    },
                    itemBuilder: (BuildContext context) => [
                      if (_isCurrentUser && _profilePhotos.isNotEmpty)
                        const PopupMenuItem<String>(
                          value: 'delete',
                          child: Text('Delete'),
                        ),
                    ],
                  )
                ],
                flexibleSpace: LayoutBuilder(
                  builder: (context, constraints) {
                    return FlexibleSpaceBar(
                      title: ProfileHeader(
                        constraints: constraints,
                        photoBytes: user.photoBytes,
                        displayName: displayName,
                        substring: user.status,
                        onPhotoTap: _openProfilePhotoGallery,
                      ),
                      centerTitle: true,
                      background: Container(
                        alignment: Alignment.topLeft,
                        color: Palette.trinary,
                        padding: EdgeInsets.zero,
                      ),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    SettingsSection(
                      title: 'Info',
                      settingsOptions: const [],
                      actions: [
                        if (phone.isNotEmpty)
                          SettingsOptionWidget(
                            text: phone,
                            icon: null,
                            subtext: 'Mobile',
                            showDivider: bio.isNotEmpty ||
                                publicUsername.isNotEmpty ||
                                privateUsername.isNotEmpty,
                          ),
                        if (bio.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: bio,
                            subtext: 'Bio',
                            showDivider: publicUsername.isNotEmpty ||
                                privateUsername.isNotEmpty,
                          ),
                        if (publicUsername.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: '@' + publicUsername,
                            subtext: 'Username',
                            showDivider: privateUsername.isNotEmpty,
                          ),
                        if (privateUsername.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: '@' + privateUsername,
                            subtext: 'Private username',
                            showDivider: false,
                          ),
                      ],
                    ),
                    if (_personalChannel != null)
                      _buildPersonalChannelCard(_personalChannel!, latestPost),
                    if (_profileBusy)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                ),
              ),
              const SliverToBoxAdapter(
                child: SizedBox(height: Dimensions.sectionGaps),
              ),
              SliverToBoxAdapter(
                child: Container(
                  color: Palette.secondary,
                  child: Column(
                    children: [
                      TabBarWidget(
                        controller: _tabController,
                        tabs: _isCurrentUser
                            ? const [
                                Tab(text: 'Posts'),
                                Tab(text: 'Archived Posts'),
                              ]
                            : const [
                                Tab(text: 'Media'),
                                Tab(text: 'Files'),
                                Tab(text: 'Music'),
                                Tab(text: 'Voice'),
                                Tab(text: 'GIFs'),
                                Tab(text: 'Groups'),
                              ],
                        isScrollable: !_isCurrentUser,
                      ),
                      const CallOverlay(showDetails: false),
                    ],
                  ),
                ),
              ),
              SliverFillRemaining(
                child: Container(
                  color: Palette.secondary,
                  child: TabBarView(
                    controller: _tabController,
                    children: _isCurrentUser
                        ? List<Widget>.generate(
                            2,
                            (index) => _ownProfilePlaceholder(),
                          )
                        : <Widget>[
                            ProfileSharedContentTab(
                              type: 'media',
                              enabled: _activeProfileTabIndex == 0,
                              roomId: _roomId,
                              profileUserId: _profileUserId(),
                              onOpenMedia: _openSharedMedia,
                            ),
                            ProfileSharedContentTab(
                              type: 'files',
                              enabled: _activeProfileTabIndex == 1,
                              roomId: _roomId,
                              profileUserId: _profileUserId(),
                            ),
                            ProfileSharedContentTab(
                              type: 'music',
                              enabled: _activeProfileTabIndex == 2,
                              roomId: _roomId,
                              profileUserId: _profileUserId(),
                            ),
                            ProfileSharedContentTab(
                              type: 'voice',
                              enabled: _activeProfileTabIndex == 3,
                              roomId: _roomId,
                              profileUserId: _profileUserId(),
                              onOpenMedia: _openSharedMedia,
                            ),
                            ProfileSharedContentTab(
                              type: 'gifs',
                              enabled: _activeProfileTabIndex == 4,
                              roomId: _roomId,
                              profileUserId: _profileUserId(),
                              onOpenMedia: _openSharedMedia,
                            ),
                            ProfileSharedContentTab(
                              type: 'groups',
                              enabled: _activeProfileTabIndex == 5,
                              roomId: 0,
                              profileUserId: _profileUserId(),
                              onOpenGroup: _openCommonGroup,
                            ),
                          ],
                  ),
                ),
              )
            ],
          ),
          Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.only(top: 155.0, right: 16.0),
              child: FloatingActionButton(
                backgroundColor: Palette.primary,
                shape: const CircleBorder(),
                onPressed: () {
                  _isCurrentUser
                      ? context.push(Routes.addMyStory, extra: 'user-profile')
                      : _createChat();
                },
                child: Icon(
                  _isCurrentUser ? Icons.add : Icons.chat_outlined,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
