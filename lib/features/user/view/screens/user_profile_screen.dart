import 'dart:async';
import 'dart:typed_data';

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
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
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
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/contacts/repository/zenora_contacts_repository.dart';
import 'package:telware_cross_platform/features/contacts/view/widget/zenora_contact_dialogs.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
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
  final ZenoraSecurityRepository _securityRepository =
      ZenoraSecurityRepository();

  int _roomId = 0;
  int _presenceRoomId = 0;
  List<Map<String, dynamic>> _profilePhotos = <Map<String, dynamic>>[];
  Map<String, dynamic>? _personalChannel;
  Uint8List? _personalChannelAvatarBytes;
  bool _profileBusy = false;
  bool _privateUsernameVisible = false;
  bool _personalChannelLoading = false;
  bool _personalChannelLoadFailed = false;
  int _personalChannelRequestGeneration = 0;
  int _activeProfileTabIndex = 0;
  bool _isContact = false;
  bool _contactStatusLoading = false;
  bool _contactStatusError = false;
  bool _contactActionBusy = false;
  String _contactCustomName = '';
  bool _blockedByMe = false;
  bool _blockStatusLoading = false;
  bool _blockStatusError = false;
  bool _blockActionBusy = false;

  @override
  void initState() {
    super.initState();
    final localUser = ref.read(userLocalRepositoryProvider).getUser()!;
    final targetUserId = _normalizedProfileUserId(widget.userId) ??
        _normalizedProfileUserId(widget.initialUser?.id);
    final hasExplicitProfileTarget =
        (widget.userId?.trim().isNotEmpty ?? false) ||
            widget.initialUser != null;
    _isCurrentUser = targetUserId == null
        ? !hasExplicitProfileTarget
        : targetUserId == _normalizedProfileUserId(localUser.id);
    _privateUsernameVisible = _isCurrentUser;
    _tabController = TabController(length: _isCurrentUser ? 2 : 6, vsync: this);
    _tabController.addListener(_handleProfileTabChanged);
    final initialUserId = _normalizedProfileUserId(widget.initialUser?.id);
    _user = _isCurrentUser
        ? localUser
        : (initialUserId == targetUserId ? widget.initialUser : null) ??
            (targetUserId == null
                ? null
                : ref.read(chatsViewModelProvider.notifier)
                    .getOtherUsers()[targetUserId]);
    _roomId = widget.roomId ?? 0;
    _presenceRoomId = widget.presenceRoomId ?? 0;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadProfileData();
      if (!_isCurrentUser) {
        unawaited(_refreshContactMembership());
        unawaited(_refreshBlockStatus());
      }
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

  String? _normalizedProfileUserId(Object? rawId) {
    final parsed = int.tryParse((rawId ?? '').toString().trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed.toString();
  }

  int _profileUserId() {
    final candidates = <Object?>[
      widget.userId,
      widget.initialUser?.id,
      _user?.id,
    ];
    for (final candidate in candidates) {
      final normalized = _normalizedProfileUserId(candidate);
      if (normalized != null) return int.parse(normalized);
    }
    return 0;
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
        _personalChannelLoadFailed = false;
      });
    }

    // These profile resources are independent. A failed channel or photo
    // request must never prevent the privacy-filtered profile itself loading.
    final supplementalLoads = Future.wait<void>([
      _loadPersonalChannel(targetId),
      _loadProfilePhotos(targetId),
    ]);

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

      if (profile != null && mounted) {
        setState(() {
          _user = profile;
          // For another user, username is accepted as private only after the
          // server's privacy-filtered snapshot has been fetched successfully.
          _privateUsernameVisible = true;
        });
        if (_isCurrentUser) {
          try {
            await ref.read(userLocalRepositoryProvider).setUser(profile);
            ref.read(userProvider.notifier).update((_) => profile);
          } catch (error) {
            debugPrint('[Zenora profile] local profile cache update failed: $error');
          }
        }
      } else if (!_isCurrentUser && mounted) {
        setState(() => _privateUsernameVisible = false);
      }
    } catch (error) {
      if (!mounted) return;
      if (!_isCurrentUser) {
        setState(() => _privateUsernameVisible = false);
      }
      debugPrint('[Zenora profile] profile refresh failed: $error');
    }

    await supplementalLoads;
    if (!mounted) return;
    setState(() => _profileBusy = false);
  }

  Future<void> _loadPersonalChannel(int targetId) async {
    if (targetId <= 0) return;
    final requestGeneration = ++_personalChannelRequestGeneration;
    if (mounted) {
      setState(() {
        _personalChannelLoading = true;
        _personalChannelLoadFailed = false;
      });
    }
    try {
      final channel = await _profileRepository.fetchPersonalChannel(targetId);
      Uint8List? avatarBytes;
      if (channel != null) {
        try {
          avatarBytes = await ZenoraApiClient.instance.downloadAvatarBytes(
            channel['avatar_path'] ?? channel['avatar_url'] ?? channel['photo'],
          );
        } catch (error) {
          debugPrint('[Zenora profile] personal channel avatar download failed: $error');
        }
      }

      // Ignore late responses so an older request cannot overwrite the
      // channel or loading state for a newer profile request.
      if (!mounted ||
          requestGeneration != _personalChannelRequestGeneration ||
          targetId != _profileUserId()) {
        return;
      }
      setState(() {
        _personalChannel = channel;
        _personalChannelAvatarBytes = avatarBytes;
        _personalChannelLoadFailed = false;
        _personalChannelLoading = false;
      });
    } catch (error) {
      if (!mounted ||
          requestGeneration != _personalChannelRequestGeneration ||
          targetId != _profileUserId()) {
        return;
      }
      setState(() {
        _personalChannel = null;
        _personalChannelAvatarBytes = null;
        _personalChannelLoadFailed = true;
        _personalChannelLoading = false;
      });
      debugPrint('[Zenora profile] personal channel fetch failed for user $targetId: $error');
    }
  }

  Future<void> _loadProfilePhotos(int targetId) async {
    if (targetId <= 0) return;
    try {
      final photos = await _profileRepository.fetchProfilePhotos(targetId);
      if (!mounted) return;
      setState(() => _profilePhotos = photos);
    } catch (error) {
      // Keep the profile header and info visible when gallery access fails.
      debugPrint('[Zenora profile] profile photos fetch failed for user $targetId: $error');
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



  Future<void> _refreshContactMembership({bool forceRefresh = false}) async {
    final userId = _profileUserId();
    if (_isCurrentUser || userId <= 0 || _user?.isReservedSystemAccount == true) return;
    if (mounted) {
      setState(() {
        _contactStatusLoading = true;
        _contactStatusError = false;
      });
    }
    try {
      final contact = await ZenoraContactsRepository.instance.findContact(
        userId,
        forceRefresh: forceRefresh,
      );
      if (!mounted || userId != _profileUserId()) return;
      setState(() {
        _isContact = contact != null;
        _contactCustomName = contact?.customName ?? '';
        _contactStatusLoading = false;
        _contactStatusError = false;
      });
    } catch (error) {
      if (!mounted || userId != _profileUserId()) return;
      setState(() {
        _contactStatusLoading = false;
        _contactStatusError = true;
      });
      debugPrint('[Zenora profile] contact status lookup failed: $error');
    }
  }

  Future<void> _refreshContactChats() async {
    try {
      await ref.read(chattingControllerProvider).getUserChats(forceRefresh: true);
    } catch (error) {
      debugPrint('[Zenora profile] chat list refresh after contact change skipped: $error');
    }
  }

  Future<void> _refreshBlockStatus() async {
    final userId = _profileUserId();
    if (_isCurrentUser || userId <= 0 || _blockStatusLoading) return;
    if (mounted) {
      setState(() {
        _blockStatusLoading = true;
        _blockStatusError = false;
      });
    }
    try {
      final blocked = await _securityRepository.isUserBlocked(userId);
      if (!mounted || userId != _profileUserId()) return;
      setState(() => _blockedByMe = blocked);
    } catch (error) {
      debugPrint('[Zenora profile] block status lookup failed: $error');
      if (mounted && userId == _profileUserId()) {
        setState(() => _blockStatusError = true);
      }
    } finally {
      if (mounted && userId == _profileUserId()) {
        setState(() => _blockStatusLoading = false);
      }
    }
  }

  Future<void> _toggleBlockUser() async {
    if (_user == null || _user!.isReservedSystemAccount) return;
    final userId = _profileUserId();
    if (_isCurrentUser || userId <= 0 || _blockActionBusy ||
        _blockStatusLoading || _blockStatusError) {
      return;
    }
    final shouldBlock = !_blockedByMe;
    final confirmed = await showZenoraContactConfirmationDialog(
      context: context,
      title: shouldBlock ? 'Block user?' : 'Unblock user?',
      message: shouldBlock
          ? 'Blocked users can’t send you direct messages or see your profile photos, stories, online and last seen status.'
          : 'Allow ${_displayName()} to message you again and view the profile information permitted by your privacy settings?',
      confirmLabel: shouldBlock ? 'BLOCK' : 'UNBLOCK',
      destructive: shouldBlock,
    );
    if (!confirmed || !mounted) return;

    setState(() => _blockActionBusy = true);
    try {
      await _securityRepository.setUserBlocked(
        userId: userId,
        blocked: shouldBlock,
      );
      if (!mounted) return;
      setState(() => _blockedByMe = shouldBlock);
      // rooms.php carries both block directions and is the source of truth
      // for the chat composer, avatar and presence after this mutation.
      await _refreshContactChats();
      if (mounted) {
        showToastMessage(shouldBlock ? 'User blocked' : 'User unblocked');
      }
    } catch (error) {
      if (mounted) {
        showToastMessage(
          'Could not ${shouldBlock ? 'block' : 'unblock'} user: '
          '${error.toString().replaceAll('_', ' ')}',
        );
      }
    } finally {
      if (mounted) setState(() => _blockActionBusy = false);
    }
  }

  Future<void> _addOrEditContact() async {
    final user = _user;
    final userId = _profileUserId();
    if (user == null ||
        userId <= 0 ||
        user.isReservedSystemAccount ||
        _contactActionBusy) {
      return;
    }

    final initialName = _isContact && _contactCustomName.trim().isNotEmpty
        ? _contactCustomName
        : _displayName();
    final customName = await showZenoraContactNameDialog(
      context: context,
      title: _isContact ? 'Edit contact name' : 'Add to contacts',
      initialName: initialName,
      confirmLabel: _isContact ? 'SAVE' : 'ADD',
    );
    if (customName == null || !mounted) return;

    setState(() => _contactActionBusy = true);
    try {
      if (_isContact) {
        await ZenoraContactsRepository.instance.updateContact(
          userId,
          customName,
        );
      } else {
        await ZenoraContactsRepository.instance.addContact(
          userId,
          customName,
          username: user.username,
          chatId: user.publicUsername ?? '',
          accountType: user.accountType,
        );
      }
      await _refreshContactChats();
      await _refreshContactMembership(forceRefresh: true);
      if (mounted) {
        showToastMessage(
          _isContact ? 'Contact updated' : 'Contact added',
        );
      }
    } catch (error) {
      if (mounted) {
        showToastMessage(
          'Contact update failed: ${error.toString().replaceAll('_', ' ')}',
        );
      }
    } finally {
      if (mounted) setState(() => _contactActionBusy = false);
    }
  }

  Future<void> _removeContact() async {
    final userId = _profileUserId();
    if (userId <= 0 || !_isContact || _contactActionBusy) return;
    final confirmed = await showZenoraContactConfirmationDialog(
      context: context,
      title: 'Remove contact?',
      message:
          '${_displayName()} will be removed from your contacts. The conversation and messages will remain.',
      confirmLabel: 'REMOVE',
    );
    if (!confirmed || !mounted) return;

    setState(() => _contactActionBusy = true);
    try {
      await ZenoraContactsRepository.instance.deleteContacts(<int>[userId]);
      await _refreshContactChats();
      await _refreshContactMembership(forceRefresh: true);
      if (mounted) showToastMessage('Contact removed');
    } catch (error) {
      if (mounted) {
        showToastMessage(
          'Contact removal failed: ${error.toString().replaceAll('_', ' ')}',
        );
      }
    } finally {
      if (mounted) setState(() => _contactActionBusy = false);
    }
  }

  Future<void> _openProfilePhotoGallery() async {
    final ownerId = _profileUserId();
    if (ownerId <= 0 || !mounted) return;
    try {
      // Present the viewer immediately. Gallery metadata, thumbnails and full
      // images load after the overlay is visible rather than blocking the tap.
      await showZenoraProfilePhotoViewer(
        context: context,
        photos: const <Map<String, dynamic>>[],
        initialIndex: 0,
        title: _displayName(),
        ownerId: ownerId,
        isOwnProfile: _isCurrentUser,
        initialPreviewBytes: _user?.photoBytes,
        loadPhotos: () => _profileRepository.fetchProfilePhotos(ownerId),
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
        title: Text('Delete profile photo?'),
        content: Text('This photo will be removed from your profile.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Delete'),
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

  Widget _buildPersonalChannelInfoOption({
    required String channelName,
    required String channelHandle,
    required String channelMembers,
    required Map<String, dynamic>? latestPost,
  }) {
    final avatarBytes = _personalChannelAvatarBytes;
    final normalizedHandle =
        channelHandle.trim().replaceFirst(RegExp(r'^@'), '');
    final memberCount = int.tryParse(channelMembers.trim()) ?? 0;
    final subtitleParts = <String>['Personal channel'];
    if (normalizedHandle.isNotEmpty) subtitleParts.add('@$normalizedHandle');
    if (memberCount > 0) {
      subtitleParts.add(
        '$memberCount ${memberCount == 1 ? 'subscriber' : 'subscribers'}',
      );
    }
    final resolvedName =
        channelName.trim().isEmpty ? 'Personal channel' : channelName.trim();
    final channelRoomId = (_personalChannel?['id'] ?? '').toString().trim();

    return SettingsOptionWidget(
      icon: null,
      avatar: avatarBytes == null ? true : null,
      avatarIdentity:
          channelRoomId.isEmpty ? null : 'channel:$channelRoomId',
      imageMemory: avatarBytes,
      imageWidth: 48,
      imageHeight: 48,
      imageRadius: 24,
      text: resolvedName,
      subtext: subtitleParts.join(' · '),
      subtextFontSize: 12,
      trailingIcon: Icons.chevron_right_rounded,
      trailingColor: ZenoraThemeColors.of(context).secondaryText,
      showDivider: latestPost != null,
      onTap: _openPersonalChannel,
    );
  }

  Widget _buildPersonalChannelLatestPost(Map<String, dynamic> latestPost) {
    final text = (latestPost['text'] ?? '').toString().trim();
    final rawMedia = latestPost['media_items'];
    final mediaItems = rawMedia is List
        ? rawMedia
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .take(1)
            .toList()
        : <Map<String, dynamic>>[];
    final firstMedia = mediaItems.isEmpty ? null : mediaItems.first;
    final visualType = (firstMedia?['visual_type'] ?? '').toString();
    final rawPreviewUrl =
        (firstMedia?['preview_url'] ?? firstMedia?['file_url'] ?? '').toString();
    final previewUrl = _profileRepository.publicMediaUrl(rawPreviewUrl);
    final mediaLabel = (firstMedia?['label'] ?? firstMedia?['name'] ?? 'Media')
        .toString();

    final rawDate = (latestPost['created_at'] ?? '').toString();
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
      if (visualType == 'image' && previewUrl.isNotEmpty) {
        mediaPreview = ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.network(
            previewUrl,
            width: 52,
            height: 52,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: 52,
              height: 52,
              color: ZenoraThemeColors.of(context).surfaceSecondary,
              alignment: Alignment.center,
              child: Icon(Icons.broken_image_outlined, size: 20),
            ),
          ),
        );
      } else {
        final kind = (firstMedia['kind'] ?? '').toString();
        final icon = kind == 'video' || kind == 'video_note'
            ? Icons.play_circle_outline
            : kind == 'voice'
                ? Icons.mic_none
                : kind == 'audio'
                    ? Icons.music_note
                    : kind == 'sticker' || kind == 'gif'
                        ? Icons.emoji_emotions_outlined
                        : Icons.insert_drive_file_outlined;
        mediaPreview = Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: ZenoraThemeColors.of(context).surfaceSecondary,
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 22),
        );
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimensions.optionsHorizontalPad + 61,
        0,
        Dimensions.optionsHorizontalPad,
        10,
      ),
      child: InkWell(
        onTap: _openPersonalChannel,
        borderRadius: BorderRadius.circular(6),
        child: Row(
          children: [
            if (mediaPreview != null) ...[
              mediaPreview,
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.message_outlined,
                        size: 14,
                        color: ZenoraThemeColors.of(context).secondaryText,
                      ),
                      const SizedBox(width: 5),
                      const Expanded(
                        child: Text(
                          'Latest post',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (dateLabel.isNotEmpty)
                        Text(
                          dateLabel,
                          style: TextStyle(
                            color: ZenoraThemeColors.of(context).secondaryText,
                            fontSize: 10,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text.isNotEmpty
                        ? text
                        : (firstMedia == null ? 'Post content' : mediaLabel),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).secondaryText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPersonalChannelLoadError() {
    return SettingsOptionWidget(
      icon: Icons.refresh_rounded,
      text: 'Could not load personal channel',
      subtext: 'Tap to try again',
      trailingIcon: Icons.chevron_right_rounded,
      trailingColor: ZenoraThemeColors.of(context).secondaryText,
      showDivider: false,
      onTap: _personalChannelLoading
          ? null
          : () => _loadPersonalChannel(_profileUserId()),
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
    return Column(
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
          color: ZenoraThemeColors.of(context).primaryText,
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
    final publicUsername = ZenoraProfileRepository.publicUsernameOf(user);
    final privateUsername = ZenoraProfileRepository.privateUsernameOf(
      user,
      isCurrentUser: _isCurrentUser,
      privacySnapshotLoaded: _privateUsernameVisible,
    );
    final bio = user.bio.trim();
    final channelName = (_personalChannel?['name'] ?? '').toString();
    final channelHandle = (_personalChannel?['chat_id'] ?? '').toString();
    final channelMembers = (_personalChannel?['member_count'] ?? '').toString();
    final rawLatestPost = _personalChannel?['latest_post'];
    final latestPost = rawLatestPost is Map
        ? Map<String, dynamic>.from(rawLatestPost)
        : null;
    final hasPersonalChannelInfo = _personalChannel != null ||
        _personalChannelLoading ||
        _personalChannelLoadFailed;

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
                      icon: Icon(Icons.edit),
                      onPressed: _editCurrentProfile,
                    ),
                  ] else ...[
                    IconButton(
                      key: CallKeys.startCallButton,
                      icon: Icon(Icons.call),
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
                    color: ZenoraThemeColors.of(context).popupMenuSurface,
                    icon: Icon(
                      Icons.more_vert,
                      color: ZenoraThemeColors.of(context).primaryIcon,
                    ),
                    onSelected: (String result) {
                      if (result == 'delete') {
                        _deleteCurrentPhoto();
                      } else if (result == 'addContact' || result == 'editContact') {
                        unawaited(_addOrEditContact());
                      } else if (result == 'removeContact') {
                        unawaited(_removeContact());
                      } else if (result == 'refreshContact') {
                        unawaited(_refreshContactMembership(forceRefresh: true));
                      } else if (result == 'toggleBlock') {
                        unawaited(_toggleBlockUser());
                      } else if (result == 'refreshBlockStatus') {
                        unawaited(_refreshBlockStatus());
                      }
                    },
                    itemBuilder: (BuildContext context) => [
                      if (_isCurrentUser && _profilePhotos.isNotEmpty)
                        const PopupMenuItem<String>(
                          value: 'delete',
                          child: Text('Delete profile photo'),
                        ),
                      if (!_isCurrentUser &&
                          _user != null && !_user!.isReservedSystemAccount &&
                          (_blockStatusLoading || _blockActionBusy))
                        const PopupMenuItem<String>(
                          enabled: false,
                          value: 'blockStatusLoading',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            title: Text('Updating block status…'),
                          ),
                        ),
                      if (!_isCurrentUser &&
                          _user != null && !_user!.isReservedSystemAccount &&
                          _blockStatusError)
                        const PopupMenuItem<String>(
                          value: 'refreshBlockStatus',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.refresh_rounded),
                            title: Text('Retry block status'),
                          ),
                        ),
                      if (!_isCurrentUser &&
                          _user != null && !_user!.isReservedSystemAccount &&
                          !_blockStatusLoading &&
                          !_blockActionBusy &&
                          !_blockStatusError)
                        PopupMenuItem<String>(
                          value: 'toggleBlock',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              _blockedByMe
                                  ? Icons.person_add_alt_1_outlined
                                  : Icons.block_rounded,
                              color: _blockedByMe ? ZenoraThemeColors.of(context).primaryText : ZenoraThemeColors.of(context).error,
                            ),
                            title: Text(_blockedByMe ? 'Unblock user' : 'Block user'),
                          ),
                        ),
                      if (!_isCurrentUser &&
                          _user != null &&
                          !_user!.isReservedSystemAccount &&
                          _contactStatusLoading)
                        const PopupMenuItem<String>(
                          enabled: false,
                          value: 'contactLoading',
                          child: Text('Checking contacts…'),
                        ),
                      if (!_isCurrentUser &&
                          _user != null &&
                          !_user!.isReservedSystemAccount &&
                          _contactStatusError)
                        const PopupMenuItem<String>(
                          value: 'refreshContact',
                          child: Text('Retry contact status'),
                        ),
                      if (!_isCurrentUser &&
                          _user != null &&
                          !_user!.isReservedSystemAccount &&
                          !_contactStatusLoading &&
                          !_contactStatusError &&
                          !_isContact)
                        const PopupMenuItem<String>(
                          value: 'addContact',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.person_add_alt_1),
                            title: Text('Add to Contacts'),
                          ),
                        ),
                      if (!_isCurrentUser &&
                          _user != null &&
                          !_user!.isReservedSystemAccount &&
                          !_contactStatusLoading &&
                          !_contactStatusError &&
                          _isContact)
                        const PopupMenuItem<String>(
                          value: 'editContact',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Edit Contact Name'),
                          ),
                        ),
                      if (!_isCurrentUser &&
                          _user != null &&
                          !_user!.isReservedSystemAccount &&
                          !_contactStatusLoading &&
                          !_contactStatusError &&
                          _isContact)
                        const PopupMenuItem<String>(
                          value: 'removeContact',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.person_remove_outlined),
                            title: Text('Remove from Contacts'),
                          ),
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
                        substring: user.accountType == 'bot'
                            ? 'Bot'
                            : user.accountType == 'service_notification'
                                ? 'Service Notification'
                                : user.status,
                        avatarIdentity: user.id,
                        onPhotoTap: _openProfilePhotoGallery,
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
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    SettingsSection(
                      title: 'Info',
                      settingsOptions: [],
                      actions: [
                        if (phone.isNotEmpty)
                          SettingsOptionWidget(
                            text: phone,
                            icon: null,
                            subtext: 'Mobile',
                            showDivider: bio.isNotEmpty ||
                                publicUsername.isNotEmpty ||
                                privateUsername.isNotEmpty ||
                                hasPersonalChannelInfo,
                          ),
                        if (bio.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: bio,
                            subtext: 'Bio',
                            showDivider: publicUsername.isNotEmpty ||
                                privateUsername.isNotEmpty ||
                                hasPersonalChannelInfo,
                          ),
                        if (publicUsername.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: '@$publicUsername',
                            subtext: 'Username',
                            showDivider: privateUsername.isNotEmpty ||
                                hasPersonalChannelInfo,
                          ),
                        if (privateUsername.isNotEmpty)
                          SettingsOptionWidget(
                            icon: null,
                            text: '@$privateUsername',
                            subtext: 'Private Username',
                            showDivider: hasPersonalChannelInfo,
                          ),
                        if (_personalChannel != null)
                          _buildPersonalChannelInfoOption(
                            channelName: channelName,
                            channelHandle: channelHandle,
                            channelMembers: channelMembers,
                            latestPost: latestPost,
                          ),
                        if (_personalChannel != null && latestPost != null)
                          _buildPersonalChannelLatestPost(latestPost),
                        if (_personalChannelLoadFailed)
                          _buildPersonalChannelLoadError(),
                      ],
                    ),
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
                  color: ZenoraThemeColors.of(context).surface,
                  child: Column(
                    children: [
                      TabBarWidget(
                        controller: _tabController,
                        tabs: _isCurrentUser
                            ? [
                                Tab(text: 'Posts'),
                                Tab(text: 'Archived Posts'),
                              ]
                            : [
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
                  color: ZenoraThemeColors.of(context).surface,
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
                backgroundColor: ZenoraThemeColors.of(context).primaryAccent,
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
