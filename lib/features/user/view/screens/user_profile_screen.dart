import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/tab_bar_widget.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/providers/call_provider.dart';
import 'package:telware_cross_platform/features/chat/view/screens/chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_header_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/zenora_profile_content_tab.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

import '../../../stories/view/screens/add_my_image_screen.dart';
import '../../view_model/user_view_model.dart';

class UserProfileScreen extends ConsumerStatefulWidget {
  static const String route = '/user-profile';
  final String? userId;

  const UserProfileScreen({super.key, this.userId});

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreen();
}

class _UserProfileScreen extends ConsumerState<UserProfileScreen>
    with SingleTickerProviderStateMixin {
  UserModel? _user;
  late final bool _isCurrentUser;
  late final TabController _tabController;
  Map<String, dynamic> _profileData = <String, dynamic>{};
  Map<String, dynamic> _personalChannel = <String, dynamic>{};
  List<Map<String, dynamic>> _profilePhotos = <Map<String, dynamic>>[];
  Uint8List? _personalChannelAvatarBytes;
  int _privateRoomId = 0;
  bool _profileLoading = true;
  bool _profilePhotosHidden = false;
  Object? _profileLoadError;

  ZenoraProfileRepository get _profileRepository =>
      ref.read(zenoraProfileRepositoryProvider);

  @override
  void initState() {
    super.initState();
    final localMe = ref.read(userLocalRepositoryProvider).getUser();
    _isCurrentUser = widget.userId == null || widget.userId == localMe?.id;
    _tabController = TabController(length: _isCurrentUser ? 2 : 5, vsync: this);
    _user = _isCurrentUser
        ? localMe
        : ref.read(chatsViewModelProvider.notifier).getOtherUsers()[widget.userId];
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadProfile());
  }

  Future<void> _loadProfile() async {
    final localMe = ref.read(userLocalRepositoryProvider).getUser();
    final userId = (_isCurrentUser ? localMe?.id : widget.userId)?.trim() ?? '';
    if (userId.isEmpty) {
      if (mounted) setState(() {
        _profileLoading = false;
        _profileLoadError = 'User identifier is unavailable.';
      });
      return;
    }
    if (mounted) setState(() {
      _profileLoading = true;
      _profileLoadError = null;
    });
    try {
      final seed = _user;
      final data = await _profileRepository.fetchProfile(
        userId: userId,
        username: seed?.username ?? '',
        fallback: seed == null
            ? null
            : <String, dynamic>{
                'id': seed.id,
                'username': seed.username,
                'display_name': '${seed.screenFirstName} ${seed.screenLastName}'.trim(),
                'bio': seed.bio,
                'avatar_path': seed.photo ?? '',
                'role': seed.isAdmin ? 'admin' : 'user',
              },
      );
      final numericId = int.tryParse(userId) ?? 0;
      final results = await Future.wait<dynamic>([
        _profileRepository.fetchPhotos(userId: _isCurrentUser ? null : numericId),
        numericId > 0
            ? _profileRepository.fetchPersonalChannel(numericId)
            : Future<Map<String, dynamic>>.value(<String, dynamic>{}),
        _isCurrentUser
            ? Future<int>.value(0)
            : _profileRepository.findPrivateRoomId(
                otherUserId: userId,
                localChats: ref.read(chatsViewModelProvider),
              ),
      ]);
      if (!mounted) return;
      final photoPayload = results[0] as Map<String, dynamic>;
      final hiddenPhotos = photoPayload['hidden'] == true ||
          (photoPayload['hidden'] ?? 0).toString() == '1';
      if (hiddenPhotos) data['avatar_path'] = '';
      final loadedUser = await _profileRepository.toUserModel(data);
      final channel = results[1] as Map<String, dynamic>;
      Uint8List? channelAvatar;
      final avatarPath = (channel['avatar_path'] ?? '').toString();
      if (avatarPath.isNotEmpty) {
        try {
          channelAvatar = await ZenoraApiClient.instance.downloadAvatarBytes(avatarPath);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _profileData = data;
        _profilePhotosHidden = hiddenPhotos;
        _user = loadedUser;
        _profilePhotos = photoPayload['photos'] is List
            ? (photoPayload['photos'] as List)
                .whereType<Map>()
                .map((entry) => Map<String, dynamic>.from(entry))
                .toList()
            : <Map<String, dynamic>>[];
        _personalChannel = channel;
        _personalChannelAvatarBytes = channelAvatar;
        _privateRoomId = results[2] as int;
        _profileLoading = false;
      });
      if (_isCurrentUser) {
        await ref.read(userLocalRepositoryProvider).setUser(loadedUser);
        ref.read(userProvider.notifier).update((_) => loadedUser);
      } else {
        ref.read(chatsViewModelProvider.notifier).setOtherUserProfile(loadedUser);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _profileLoadError = error;
        _profileLoading = false;
      });
    }
  }

  Future<void> _openProfilePhotoViewer() async {
    if (_profilePhotosHidden) return;
    final client = ZenoraApiClient.instance;
    var photos = List<Map<String, dynamic>>.from(_profilePhotos);
    if (photos.isEmpty && (_profileData['avatar_path'] ?? '').toString().isNotEmpty) {
      final rawAvatar = (_profileData['avatar_path'] ?? '').toString();
      photos = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 0,
          'is_current': true,
          'thumbnail_url': client.avatarThumbnailUrl(rawAvatar),
          'full_url': client.mediaDownloadUrl(rawAvatar),
          'created_at': '',
        },
      ];
    }
    if (photos.isEmpty) {
      if (_isCurrentUser && mounted) await _openAddProfilePhoto();
      return;
    }
    final items = photos.map((photo) => <String, dynamic>{
      'uploadId': photo['id'] ?? 0,
      'profilePhotoId': photo['id'] ?? 0,
      'isCurrentProfilePhoto': photo['is_current'] == true ||
          (photo['is_current'] ?? 0).toString() == '1',
      'mediaKind': 'photo',
      'mime': 'image/jpeg',
      'fileName': 'profile-photo-${photo['id'] ?? 'image'}.jpg',
      'thumbnailUrl': client.resolvePublicUrl(photo['thumbnail_url']),
      'downloadUrl': client.resolvePublicUrl(photo['full_url']),
      'created_at': photo['created_at'] ?? '',
    }).toList();
    final currentIndex = photos.indexWhere((photo) =>
        photo['is_current'] == true ||
        (photo['is_current'] ?? 0).toString() == '1');
    await showZenoraMediaViewer(
      context: context,
      items: items,
      initialIndex: currentIndex < 0 ? 0 : currentIndex,
      caption: '',
      senderName: _user?.screenFirstName ?? 'Profile photo',
      timestamp: DateTime.now(),
      messageKey: 'profile-gallery-${_user?.id ?? 'me'}',
      profileGalleryOwnerId: int.tryParse(_user?.id ?? '') ?? 0,
      isOwnProfileGallery: _isCurrentUser,
      onSetCurrentProfilePhoto: _isCurrentUser
          ? (photoId) async {
              final result = await _profileRepository.setCurrentPhoto(photoId);
              _syncProfilePhotos(result['photos']);
              await _loadProfile();
            }
          : null,
      onDeleteProfilePhoto: _isCurrentUser
          ? (photoId) async {
              final result = await _profileRepository.deletePhoto(photoId);
              _syncProfilePhotos(result['photos']);
              await _loadProfile();
            }
          : null,
      onAddProfilePhoto: _isCurrentUser ? _openAddProfilePhoto : null,
      onReorderProfilePhotos: _isCurrentUser
          ? (ids) async {
              final result = await _profileRepository.reorderPhotos(ids);
              _syncProfilePhotos(result['photos']);
              await _loadProfile();
            }
          : null,
    );
  }

  void _syncProfilePhotos(dynamic photos) {
    if (!mounted || photos is! List) return;
    setState(() {
      _profilePhotos = photos.whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry)).toList();
    });
  }

  Future<void> _openAddProfilePhoto() async {
    if (!_isCurrentUser || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const AddMyImageScreen(destination: 'user-profile'),
      ),
    );
    if (mounted) await _loadProfile();
  }

  void _openPersonalChannel() {
    final channelId = int.tryParse((_personalChannel['id'] ?? '').toString()) ?? 0;
    if (channelId <= 0) {
      showToastMessage('Linked channel is unavailable.');
      return;
    }
    final notifier = ref.read(chatsViewModelProvider.notifier);
    final existing = notifier.getChatById(channelId.toString());
    if (existing != null && existing.type == ChatType.channel) {
      context.push(ChatScreen.route, extra: existing);
      return;
    }

    // Public linked channels may not yet be part of this account's dialog
    // snapshot. Seed the existing conversation model and open the same native
    // chat screen; messages_fetch.php remains the authority for read access.
    if ((_personalChannel['chat_id'] ?? '').toString().trim().isEmpty) {
      showToastMessage('This channel is private or unavailable to this account.');
      return;
    }
    final avatarPath = (_personalChannel['avatar_path'] ?? '').toString();
    final ownerId = (_profileData['id'] ?? _user?.id ?? '').toString();
    final chat = ChatModel(
      title: (_personalChannel['name'] ?? 'Channel').toString(),
      userIds: ownerId.isEmpty ? <String>[] : <String>[ownerId],
      type: ChatType.channel,
      id: channelId.toString(),
      photo: avatarPath.isEmpty
          ? null
          : ZenoraApiClient.instance.avatarThumbnailUrl(avatarPath),
      photoBytes: _personalChannelAvatarBytes,
      description: (_personalChannel['bio'] ?? '').toString(),
      messages: [],
      memberCount: int.tryParse((_personalChannel['member_count'] ?? 0).toString()) ?? 0,
      isVerified: _personalChannel['is_verified'] == true ||
          (_personalChannel['is_verified'] ?? 0).toString() == '1',
      canSendMessages: _isCurrentUser,
    );
    notifier.addChat(chat);
    context.push(ChatScreen.route, extra: chat);
  }

  Widget _personalChannelCard() {
    if (_personalChannel.isEmpty) return const SizedBox.shrink();
    final channelId = int.tryParse((_personalChannel['id'] ?? '').toString()) ?? 0;
    final latest = _personalChannel['latest_post'] is Map
        ? Map<String, dynamic>.from(_personalChannel['latest_post'] as Map)
        : <String, dynamic>{};
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SettingsSection(
        title: 'Personal Channel',
        settingsOptions: const [],
        actions: [
          SettingsOptionWidget(
            icon: _personalChannelAvatarBytes == null ? Icons.campaign_outlined : null,
            imageMemory: _personalChannelAvatarBytes,
            avatar: _personalChannelAvatarBytes == null ? true : null,
            imageWidth: 44,
            imageHeight: 44,
            text: (_personalChannel['name'] ?? 'Channel').toString(),
            subtext: '@${(_personalChannel['chat_id'] ?? '').toString()} · ${(_personalChannel['member_count'] ?? 0)} members',
            showDivider: latest.isNotEmpty,
            onTap: _openPersonalChannel,
          ),
          if (latest.isNotEmpty)
            SettingsOptionWidget(
              icon: Icons.push_pin_outlined,
              text: (latest['text'] ?? 'Latest channel post').toString().isEmpty
                  ? 'Latest channel post'
                  : (latest['text'] ?? '').toString(),
              subtext: (latest['created_at'] ?? '').toString(),
              showDivider: false,
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _createChat() {
    UserModel myUser = ref.read(userLocalRepositoryProvider).getUser()!;
    // Check if a chat already exists between the two users
    final ChatModel chat = ref.read(chatsViewModelProvider.notifier).getChat(
        myUser, _user!, ChatType.private);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.go(Routes.home);
      context.push(ChatScreen.route, extra: chat);
    });
  }

  Widget _buildOwnPostsTab() {
    final latest = _personalChannel['latest_post'];
    if (latest is! Map) {
      return const Center(child: Text('No posts available.'));
    }
    final post = Map<String, dynamic>.from(latest);
    final rawMedia = post['media_items'];
    final media = rawMedia is List
        ? rawMedia.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
        : <Map<String, dynamic>>[];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if ((post['text'] ?? '').toString().isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text((post['text'] ?? '').toString()),
            ),
          ),
        for (final item in media)
          ListTile(
            leading: const Icon(Icons.perm_media_outlined),
            title: Text((item['name'] ?? item['label'] ?? 'Post media').toString()),
            subtitle: Text((post['created_at'] ?? '').toString()),
            onTap: () {
              final mediaItems = <Map<String, dynamic>>[
                <String, dynamic>{
                  'uploadId': 0,
                  'fileName': item['name'] ?? 'post-media',
                  'mime': item['mime'] ?? 'application/octet-stream',
                  'mediaKind': item['kind'] ?? '',
                  'thumbnailUrl': item['preview_url'] ?? '',
                  'downloadUrl': _profileRepository.secureMediaUrl(item['file_url']),
                  'caption': post['text'] ?? '',
                },
              ];
              showZenoraMediaViewer(
                context: context,
                items: mediaItems,
                initialIndex: 0,
                caption: (post['text'] ?? '').toString(),
                senderName: _user?.screenFirstName ?? 'Profile',
                timestamp: DateTime.tryParse((post['created_at'] ?? '').toString()) ?? DateTime.now(),
                messageKey: 'profile-post-${post['id'] ?? 'latest'}',
              );
            },
          ),
        if ((post['text'] ?? '').toString().isEmpty && media.isEmpty)
          const Center(child: Text('No posts available.')),
      ],
    );
  }

  Widget _buildArchivedPostsTab() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.archive_outlined, size: 40),
          SizedBox(height: 10),
          Text('No archived posts available.'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _user == null
          ? Center(
              child: _profileLoading
                  ? const CircularProgressIndicator()
                  : Text(_profileLoadError?.toString() ?? 'Profile is unavailable.'),
            )
          :
      Stack(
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
                        onPressed: () => context.push(Routes.profileInfo)),
                  ]
                  else ...[
                    IconButton(
                      key: CallKeys.startCallButton,
                      icon: const Icon(Icons.call),
                      onPressed: () {
                        // if user is in call, show dialog instead
                        if (ref.read(callStateProvider).voiceCallId != null) {
                          showToastMessage("You are already in a call");
                          return;
                        }
                        ref.read(callStateProvider.notifier).setCaller(true);
                        debugPrint("Sending user: $_user");
                        context.push(Routes.callScreen, extra: {"user": _user, "voiceCallId": null});
                      },
                    )
                  ],
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    color: Palette.secondary,
                    icon: const Icon(
                        Icons.more_vert),
                    onSelected: (String result) {
                      if (result == 'delete') {
                        showDialog(
                          context: context,
                          builder: (BuildContext context) {
                            return AlertDialog(
                              title:
                              const Text("Confirm Deletion"),
                              content: const Text(
                                  "Are you sure you want to delete this?"),
                              actions: [
                                TextButton(
                                  onPressed: (){
                                    Navigator.pop(
                                        context);
                                  },
                                  child: const Text("Cancel"),
                                ),
                                TextButton(
                                  onPressed: () {
                                    ref.read(userViewModelProvider.notifier).deleteProfilePicture();
                                    Navigator.pop(
                                        context);
                                  },
                                  child: const Text(
                                    "Delete",
                                    style: TextStyle(
                                        color: Colors.white),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      }
                    },
                    itemBuilder: (BuildContext context) {
                      return [
                        const PopupMenuItem<String>(
                          value: 'delete',
                          child: Text('Delete'),
                        ),
                      ];
                    },
                  )
                ],
                flexibleSpace: LayoutBuilder(
                  builder: (context, constraints) {
                    UserModel user = _user!;
                    return FlexibleSpaceBar(
                      title: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _openProfilePhotoViewer,
                        child: ProfileHeader(
                          constraints: constraints,
                          photoBytes: user.photoBytes,
                          displayName: '${user.screenFirstName} ${user.screenLastName}',
                          substring: user.status,
                        ),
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
                      title: "Info",
                      settingsOptions: const [],
                      actions: [
                        if (_user!.phone.isNotEmpty)
                          SettingsOptionWidget(
                            text: _user!.phone,
                            icon: null,
                            subtext: "Mobile",
                            showDivider: true,
                          ),
                        if ((_profileData['chat_id'] ?? '').toString().isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: (_profileData['chat_id'] ?? '').toString(),
                            subtext: "Public ID",
                            showDivider: _user!.bio.isNotEmpty || _user!.username.isNotEmpty,
                          ),
                        if (_user!.bio.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: _user!.bio,
                            subtext: "Bio",
                            maxLines: null,
                            showDivider: _user!.username.isNotEmpty,
                          ),
                        if (_user!.username.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: "@${_user!.username}",
                            subtext: "Username",
                            showDivider: false,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(child: _personalChannelCard()),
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
                        tabs: _isCurrentUser ?
                        const [
                          Tab(text: "Posts",),
                          Tab(text: "Archived Posts",),
                        ] :
                        const [
                          Tab(text: "Media",),
                          Tab(text: "Files",),
                          Tab(text: "Voice",),
                          Tab(text: "GIFs",),
                          Tab(text: "Groups",),
                        ],
                        isScrollable: !_isCurrentUser,
                      ),
                      const CallOverlay(showDetails: false,),
                    ],
                  ),
                )
              ),
              SliverFillRemaining(
                child: Container(
                  color: Palette.secondary,
                  child: TabBarView(
                      controller: _tabController,
                      children: _isCurrentUser
                          ? [
                              _buildOwnPostsTab(),
                              _buildArchivedPostsTab(),
                            ]
                          : [
                              for (final kind in const ['media', 'files', 'voice', 'gifs', 'groups'])
                                ZenoraProfileContentTab(
                                  key: ValueKey('profile-$kind-${_user!.id}'),
                                  kind: kind,
                                  roomId: _privateRoomId,
                                  otherUserId: _user!.id ?? '',
                                  localChats: ref.watch(chatsViewModelProvider),
                                ),
                            ]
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
                  _isCurrentUser ? _openAddProfilePhoto() : _createChat();
                },
                child: Icon(_isCurrentUser ? Icons.add : Icons.chat_outlined),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
