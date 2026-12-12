
import 'package:flutter/material.dart';
import 'package:flutter_cupertino_datetime_picker/flutter_cupertino_datetime_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/tab_bar_widget.dart';
import 'package:telware_cross_platform/core/view/widget/popup_menu_widget.dart';
import 'package:telware_cross_platform/features/chat/providers/call_provider.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_header_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_toggle_switch_widget.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_shared_content_tab.dart';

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

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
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

  void _confirmDelete(BuildContext context) {
    bool isChecked = false;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            return AlertDialog(
              insetPadding: EdgeInsets.symmetric(horizontal: 10),
              backgroundColor: Palette.secondary,
              title: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundImage: widget.chatModel.photoBytes != null
                        ? MemoryImage(widget.chatModel.photoBytes!)
                        : null,
                    backgroundColor: widget.chatModel.photoBytes == null
                        ? getRandomColor(chat.title)
                        : null,
                    child: widget.chatModel.photoBytes == null
                        ? Text(
                            getInitials(chat.title),
                            style: const TextStyle(
                              fontWeight: FontWeight.w500,
                              color: Palette.primaryText,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Delete group',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Palette.primaryText,
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Are you sure you want to delete and leave this group?",
                    textAlign: TextAlign.left,
                    style: TextStyle(
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Checkbox(
                        value: isChecked,
                        onChanged: (bool? value) {
                          setState(() {
                            isChecked = value ?? false;
                          });
                        },
                      ),
                      const Expanded(
                        child: Text(
                          "Delete the group for all members",
                          style: TextStyle(color: Palette.primaryText),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop(); // Close the dialog
                  },
                  child: const Text(
                    "Cancel",
                    style: TextStyle(color: Palette.primary),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    _callSockets(isChecked);
                  },
                  child: const Text(
                    "Delete Group",
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _callSockets(bool isChecked) async {
    if (isChecked) {
      await ref.read(chattingControllerProvider).deleteGroup(
            chatId: chat.id ?? '',
            onEventComplete: (res) async {
              if (res['success'] == true) {
                debugPrint('Group deleted successfully');
              } else {
                debugPrint('Failed to delete group try again later');
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Failed to delete group try again later'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
          );
    } else {
      await ref.read(chattingControllerProvider).leaveGroup(
            chatId: chat.id ?? '',
            onEventComplete: (res) async {
              if (res['success'] == true) {
                debugPrint('Group deleted successfully');
              } else {
                debugPrint('Failed to leave group try again later');
                // Show a SnackBar if group creation failed
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Failed to leave group try again later'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
          );
    }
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
        {'icon': Icons.do_disturb_alt, 'text': 'Disable', 'value': 'disable-auto', 'color': Palette.error},
      ]);
    } else {
      items.addAll([
        {'icon': Icons.more_time, 'text': 'Auto-Delete', 'value': 'no-close',
          'trailing': const Icon(Icons.arrow_forward_ios, color: Palette.inactiveSwitch, size: 16)},
        {'icon': Icons.voice_chat_outlined, 'text': 'Start Video chat', 'value': 'video-call'},
        {'icon': Icons.search, 'text': 'Search Members', 'value': 'search'},
        {'icon': Icons.logout_outlined, 'text': 'Delete and Leave Group', 'value': 'delete-group'},
        {'icon': Icons.add_home_outlined, 'text': 'Add to Home Screen', 'value': 'add-home'},
      ]);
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
      {'icon': Icons.volume_off_outlined, 'text': 'Mute Forever', 'value': 'mute-forever', 'color': Palette.error},
    ] : [
      {'icon': Icons.notifications_paused_outlined, 'text': 'Mute for...', 'value': 'mute-custom'},
      {'icon': Icons.tune_outlined, 'text': 'Customize', 'value': 'customize'},
      {'icon': Icons.volume_up_outlined, 'text': 'Unmute', 'value': 'unmute', 'color': Palette.valid},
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
            backgroundColor: Palette.secondary,
            itemTextStyle: TextStyle(
              color: Palette.primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
            confirm: Text(
              'Confirm',
              style: TextStyle(
                color: Palette.primary,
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
      case 'delete-group':
        _confirmDelete(context);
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
    return Scaffold(
      backgroundColor: Palette.background,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            backgroundColor: Palette.trinary,
            expandedHeight: 145.0,
            toolbarHeight: 80,
            floating: false,
            pinned: true,
            leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => context.pop()),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit),
                tooltip: 'Edit group or channel',
                onPressed: () async {
                  // The room-profile API is the authority for management access.
                  // Use the named absolute route so this action does not depend on
                  // the current Chat Info location when resolving edit-chat.
                  bool? saved;
                  try {
                    saved = await context.pushNamed<bool>(
                      Routes.editGroupRouteName,
                      extra: chat,
                    );
                  } catch (error, stackTrace) {
                    debugPrint('[Zenora room management] edit navigation failed: $error');
                    debugPrintStack(stackTrace: stackTrace);
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Could not open group or channel settings: $error'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }
                  if (saved != true || !mounted) return;

                  try {
                    await ref.read(chattingControllerProvider).getUserChats();
                    if (!mounted) return;

                    final latestChats = ref.read(chatsViewModelProvider);
                    ChatModel? latest;
                    for (final item in latestChats) {
                      if (item.id == chat.id) {
                        latest = item;
                        break;
                      }
                    }
                    if (latest != null) {
                      setState(() => chat = latest!);
                    }
                  } catch (error, stackTrace) {
                    debugPrint('[Zenora room management] saved room could not refresh: $error');
                    debugPrintStack(stackTrace: stackTrace);
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Changes were saved, but the chat view could not refresh: $error'),
                      ),
                    );
                  }
                },
              ),
              const SizedBox(width: 16),
              IconButton(
                  onPressed: _showMoreSettings,
                  icon: const Icon(Icons.more_vert)),
            ],
            flexibleSpace: LayoutBuilder(
              builder: (context, constraints) {
                return FlexibleSpaceBar(
                  title: ProfileHeader(
                    constraints: constraints,
                    photoBytes: chat.photoBytes,
                    displayName: chat.title,
                    substring: '${chat.userIds.length} members',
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
              child: Container(
            color: Palette.secondary,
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
              color: Palette.background,
              height: Dimensions.sectionGaps,
            ),
          ),
          SliverToBoxAdapter(
            child: Container(
              color: Palette.secondary,
              child: chat.admins!.contains(ref.read(userProvider)?.id)
                  ? Padding(
                      padding: const EdgeInsets.only(left: 22, top: 8),
                      child: ListTile(
                        leading: const Icon(
                          Icons.person_add_outlined,
                          color: Palette.primary,
                        ),
                        title: const Text(
                          'Add Members',
                          style: TextStyle(
                            color: Palette.primary,
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        onTap: _addMembers,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          SliverToBoxAdapter(
            child: Material(
              child: Container(
                color: Palette.background,
                height: Dimensions.sectionGaps,
              ),
            ),
          ),
          SliverToBoxAdapter(
              child: Container(
            color: Palette.secondary,
            child: Column(children: [
              TabBarWidget(
                controller: _tabController,
                isScrollable: true,
                tabs: const [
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
