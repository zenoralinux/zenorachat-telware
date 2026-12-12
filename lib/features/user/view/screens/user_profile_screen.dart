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
    if (mounted) setState(() => _profileBusy = true);
    try {
      // Resolve the private conversation before requesting the profile. The
      // participant API is the authoritative, privacy-filtered presence source.
      if (!_isCurrentUser && _roomId <= 0) {
        _roomId = await _profileRepository.findPrivateRoomId(targetId);
      }
      if (!_isCurrentUser && _presenceRoomId <= 0) {
        _presenceRoomId = _roomId;
      }
      var profile = await _profileRepository.fetchUserProfile(
        userId: targetId,
        isCurrentUser: _isCurrentUser,
        roomId: _presenceRoomId,
      );
      // The public users list intentionally hides avatars from users who
      // blocked the viewer. Keep the avatar supplied by blocked_users_list.php
      // when this profile was opened from the Blocked Users screen.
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
      final results = await Future.wait<dynamic>([
        _profileRepository.fetchPersonalChannel(targetId),
        _profileRepository.fetchProfilePhotos(targetId),
      ]);
      if (!mounted) return;
      if (_isCurrentUser && profile != null) {
        await ref.read(userLocalRepositoryProvider).setUser(profile);
        ref.read(userProvider.notifier).update((_) => profile);
      }
      setState(() {
        if (profile != null) _user = profile;
        _personalChannel = results[0] as Map<String, dynamic>?;
        _profilePhotos = (results[1] as List<Map<String, dynamic>>?) ??
            <Map<String, dynamic>>[];
        _profileBusy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _profileBusy = false);
      debugPrint('[Zenora profile] profile refresh failed: ' + error.toString());
    }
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
            description: '',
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

  Widget _buildPersonalChannelLatestPost(Map<String, dynamic>? latestPost) {
    final text = (latestPost?['text'] ?? '').toString().trim();
    final rawMedia = latestPost?['media_items'];
    final mediaItems = rawMedia is List
        ? rawMedia.whereType<Map>().map((item) =>
            Map<String, dynamic>.from(item)).take(4).toList()
        : <Map<String, dynamic>>[];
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Material(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _openPersonalChannel,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.campaign_outlined, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Latest post',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (dateLabel.isNotEmpty)
                      Text(
                        dateLabel,
                        style: TextStyle(
                          color: Palette.accentText,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    text,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                ],
                if (mediaItems.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final spacing = 6.0;
                      final tileWidth = mediaItems.length == 1
                          ? constraints.maxWidth
                          : (constraints.maxWidth - spacing) / 2;
                      return Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: mediaItems.map((item) {
                          final visualType =
                              (item['visual_type'] ?? 'icon').toString();
                          final rawUrl =
                              (item['preview_url'] ?? item['file_url'] ?? '')
                                  .toString();
                          final url = _profileRepository.publicMediaUrl(rawUrl);
                          final label =
                              (item['label'] ?? item['name'] ?? 'Media')
                                  .toString();
                          Widget visual;
                          if (visualType == 'image' && url.isNotEmpty) {
                            visual = Image.network(
                              url,
                              width: tileWidth,
                              height: 116,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                width: tileWidth,
                                height: 116,
                                color: Palette.trinary,
                                alignment: Alignment.center,
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            );
                          } else {
                            final kind = (item['kind'] ?? '').toString();
                            final icon = kind == 'video' || kind == 'video_note'
                                ? Icons.play_circle_outline
                                : kind == 'voice'
                                    ? Icons.mic_none
                                    : kind == 'audio'
                                        ? Icons.music_note
                                        : kind == 'sticker'
                                            ? Icons.emoji_emotions_outlined
                                            : Icons.insert_drive_file_outlined;
                            visual = Container(
                              width: tileWidth,
                              height: 76,
                              color: Palette.trinary,
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(icon, size: 25),
                                  const SizedBox(height: 4),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: visual,
                          );
                        }).toList(),
                      );
                    },
                  ),
                  if ((latestPost?['media_count'] ?? mediaItems.length)
                          .toString() !=
                      mediaItems.length.toString())
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${latestPost?['media_count']} media items',
                        style: TextStyle(
                          color: Palette.accentText,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
                if (latestPost == null)
                  Text(
                    'No posts in this channel yet.',
                    style: TextStyle(color: Palette.accentText, fontSize: 13),
                  )
                else if (text.isEmpty && mediaItems.isEmpty)
                  Text(
                    'Post content',
                    style: TextStyle(color: Palette.accentText, fontSize: 13),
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
    final username = user.username.trim();
    final bio = user.bio.trim();
    final channelName = (_personalChannel?['name'] ?? '').toString();
    final channelHandle = (_personalChannel?['chat_id'] ?? '').toString();
    final channelMembers = (_personalChannel?['member_count'] ?? '').toString();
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
                            showDivider: bio.isNotEmpty || username.isNotEmpty,
                          ),
                        if (bio.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: bio,
                            subtext: 'Bio',
                            showDivider: username.isNotEmpty,
                          ),
                        if (username.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: '@' + username,
                            subtext: 'Username',
                            showDivider: false,
                          ),
                      ],
                    ),
                    if (_personalChannel != null)
                      SettingsSection(
                        title: 'Personal channel',
                        settingsOptions: const [],
                        actions: [
                          SettingsOptionWidget(
                            icon: Icons.campaign_outlined,
                            text: channelName.isEmpty
                                ? 'Personal channel'
                                : channelName,
                            subtext: [
                              if (channelHandle.isNotEmpty) '@' + channelHandle,
                              if (channelMembers.isNotEmpty)
                                channelMembers + ' members',
                            ].join(' · '),
                            trailingIcon: Icons.chevron_right_rounded,
                            trailingIconAction: _openPersonalChannel,
                            onTap: _openPersonalChannel,
                            showDivider: false,
                          ),
                        ],
                      ),
                    if (_personalChannel != null)
                      _buildPersonalChannelLatestPost(latestPost),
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
