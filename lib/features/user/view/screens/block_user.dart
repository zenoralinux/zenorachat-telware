import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/user/view_model/blocked_users_view_model.dart';
import 'package:telware_cross_platform/features/user/view/widget/empty_chats.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/user/view/widget/user_chats.dart';
import 'package:flexible_scrollbar/flexible_scrollbar.dart';
import 'package:telware_cross_platform/features/auth/view/widget/confirmation_dialog.dart';

class BlockUserScreen extends ConsumerStatefulWidget {
  static const String route = '/block-user';

  const BlockUserScreen({super.key});

  @override
  ConsumerState<BlockUserScreen> createState() => _BlockUserScreen();
}

class _BlockUserScreen extends ConsumerState<BlockUserScreen>
    with TickerProviderStateMixin {
  final ZenoraSecurityRepository _securityRepository = ZenoraSecurityRepository();
  late List<Map<String, dynamic>> userChats;
  late List<Map<String, dynamic>> userContacts;
  late TabController _tabController;
  final ScrollController scrollController = ScrollController();

  void blockConfirmationDialog(
    String user, {
    String? userId,
    required GlobalKey<State> onConfirmKey,
    required GlobalKey<State> onCancelKey,
  }) {
    showConfirmationDialog(
      context: context,
      title: 'Block user',
      titleFontWeight: FontWeight.bold,
      titleColor: ZenoraThemeColors.of(context).primaryText,
      titleFontSize: 18.0,
      subtitle: 'Are you sure you want to block $user?',
      subtitleFontWeight: FontWeight.normal,
      subtitleFontSize: 16.0,
      contentGap: 20.0,
      confirmText: 'Block user',
      confirmColor: const Color.fromRGBO(238, 104, 111, 1),
      confirmPadding: const EdgeInsets.only(left: 40.0),
      cancelText: 'Cancel',
      cancelColor: const Color.fromRGBO(100, 181, 239, 1),
      onCancelButtonKey: onCancelKey,
      onConfirmButtonKey: onConfirmKey,
      onConfirm: () async {
        final parsedId = int.tryParse(userId ?? '');
        if (parsedId == null || parsedId <= 0) {
          showToastMessage('This contact is not linked to a ZenoraChat account.');
          return;
        }
        try {
          await _securityRepository.setUserBlocked(
            userId: parsedId,
            blocked: true,
          );
          await ref.read(blockedUsersViewModelProvider.notifier).refresh();
          if (!mounted) return;
          context.pop();
          context.pop();
        } catch (error) {
          if (mounted) showToastMessage('Could not block user: $error');
        }
      },
      onCancel: () => context.pop(),
      actionsAlignment: MainAxisAlignment.end,
    );
  }

  Future<void> _initializeContacts() async {
    try {
      final contacts = await _securityRepository.fetchContacts();
      if (!mounted) return;
      userContacts[0]['options'] = contacts.map((contact) {
        final fullName =
            '${contact.screenFirstName} ${contact.screenLastName}'.trim();
        final displayName = fullName.isEmpty ? contact.username : fullName;
        return <String, dynamic>{
          'text': displayName,
          'imageMemory': contact.photoBytes,
          'avatar': true,
          'subtext': contact.username.isEmpty ? '' : '@${contact.username}',
          'userId': contact.id,
        };
      }).toList();
      for (final option in userContacts[0]['options']) {
        option['color'] = ZenoraThemeColors.of(context).primaryText;
        option['fontSize'] = 15.0;
        option['fontWeight'] = FontWeight.w500;
        option['subtextFontSize'] = 14.0;
        option['imageWidth'] = 47.0;
        option['imageHeight'] = 47.0;
        option['onTap'] = () => blockConfirmationDialog(
              option['text'],
              userId: option['userId'],
              onConfirmKey:
                  GlobalKeyCategoryManager.addKey('blockContactConfirm'),
              onCancelKey:
                  GlobalKeyCategoryManager.addKey('blockContactCancel'),
            );
      }
      setState(() {});
    } catch (error) {
      debugPrint('[Zenora block-user] contacts failed: $error');
      if (mounted) showToastMessage('Could not load ZenoraChat contacts');
    }
  }

  @override
  void initState() {
    super.initState();
    _initializeContacts();
    _tabController = TabController(vsync: this, length: 2);
    userChats = <Map<String, dynamic>>[
      {
        "options": <Map<String, dynamic>>[
          // {
          //   "trailing": "1:22 AM",
          //   "text": 'Marwan Mohammed',
          //   "imagePath": 'assets/imgs/marwan.jpg',
          //   "subtext": ".",
          // },
          // {
          //   "trailing": "12:21 AM",
          //   "text": 'Ahmed Alaa',
          //   "imagePath": 'assets/imgs/ahmed.jpeg',
          //   "subtext": "Check out my new project for watching movies",
          // },
          // {
          //   "trailing": "12:02 AM",
          //   "text": 'Bishoy Wadea',
          //   "imagePath": 'assets/imgs/bishoy.jpeg',
          //   "subtext": "Find stickers in the catalog ⬇️",
          // },
        ],
      },
    ];
    userContacts = <Map<String, dynamic>>[
      {
        "padding": const EdgeInsets.fromLTRB(11, 16, 11, 20),
        "options": <Map<String, dynamic>>[
          // {
          //   "text": 'Marwan Mohammed',
          //   "imagePath": 'assets/imgs/marwan.jpg',
          //   "subtext": "Last seen recently",
          // },
          // {
          //   "text": 'Ahmed Alaa',
          //   "imagePath": 'assets/imgs/ahmed.jpeg',
          //   "subtext": "Last seen at 5:46 PM",
          // },
          // {
          //   "text": 'Bishoy Wadea',
          //   "imagePath": 'assets/imgs/bishoy.jpeg',
          //   "subtext": "Last seen Aug 19 at 5:46 PM",
          // },
        ],
      },
    ];
  }

  void _updateBlockScreenChats(List<ChatModel> chats) {
    userChats[0]["options"] = chats.map((chat) {
      // because this is a private chat we will have only one user
      List<UserModel?> users =
          ref.read(chatsViewModelProvider.notifier).getChatUsers(chat.id!);
      if (users.isEmpty || users[0] == null) return {};
      UserModel otherUser = users[0]!;
      String displayName = (otherUser.screenFirstName.isEmpty) &&
              (otherUser.screenLastName.isEmpty)
          ? otherUser.username
          : '${otherUser.screenFirstName} ${otherUser.screenLastName}'.trim();
      final lastMessageModel = chat.messages.isEmpty ? null : chat.messages.last;
      MessageContent? lastMessageContent = lastMessageModel?.content;
      MessageContentType? lastMessageContentType =
          lastMessageModel?.messageContentType;
      String lastMessage = '';
      bool changeColor = false;
      if (lastMessageModel == null) {
        lastMessage = 'No messages yet';
        changeColor = true;
      } else if (lastMessageContent != null) {
        if (lastMessageContentType == MessageContentType.text) {
          lastMessage = (lastMessageContent as TextContent).text;
        } else {
          final contentTypeLabel = lastMessageContentType?.content ?? 'message';
          lastMessage = contentTypeLabel.isEmpty
              ? 'Message'
              : contentTypeLabel[0].toUpperCase() +
                  contentTypeLabel.substring(1).toLowerCase();

          changeColor = true;
        }
      } else {
        lastMessage = 'History was cleared';
        changeColor = true;
      }
      return {
        "text": displayName,
        "imagePath": chat.photo,
        "subtext": lastMessage,
        "trailing": lastMessageModel == null ? '' : formatTimestamp(lastMessageModel.timestamp),
        "userId": otherUser.id,
        "changeColor": changeColor
      };
    }).toList();
    // filter empty options
    List<Map<String, dynamic>> filteredOptions = [];
    for (var option in userChats[0]["options"]) {
      if (option.isNotEmpty) {
        filteredOptions.add(option);
      }
    }
    userChats[0]["options"] = filteredOptions;

    for (var option in userChats[0]["options"]) {
      option["trailingFontSize"] = 13.0;
      option["avatar"] = true;
      option["trailingPadding"] = const EdgeInsets.only(bottom: 20.0);
      option["subtextColor"] =
          option["changeColor"] ? ZenoraThemeColors.of(context).primaryAccent : ZenoraThemeColors.of(context).secondaryText;
      option["trailingColor"] = ZenoraThemeColors.of(context).secondaryText;
      option["color"] = ZenoraThemeColors.of(context).primaryText;
      option["fontSize"] = 18.0;
      option["subtextFontSize"] = 14.0;
      option["fontWeight"] = FontWeight.w500;
      option["imageWidth"] = 55.0;
      option["imageHeight"] = 55.0;
      option['tileKey'] = GlobalKeyCategoryManager.addKey('blockUserTile');
      option["onTap"] = () => blockConfirmationDialog(
            option["text"],
            userId: option["userId"],
            onConfirmKey: GlobalKeyCategoryManager.addKey('blockUserConfirm'),
            onCancelKey: GlobalKeyCategoryManager.addKey('blockUserCancel'),
          );
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsViewModelProvider.notifier).getPrivateChats();
    _updateBlockScreenChats(chats);
    return Scaffold(
      backgroundColor: ZenoraThemeColors.of(context).surface,
      appBar: AppBar(
        backgroundColor: ZenoraThemeColors.of(context).surfaceSecondary,
        leading: IconButton(
          icon: Icon(Icons.arrow_back),
          onPressed: () {
            context.pop(); // Navigate back when pressed
          },
        ),
        title: Text(
          "Block User",
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          dividerHeight: 0,
          padding: const EdgeInsets.only(top: 4),
          indicator: BoxDecoration(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(3),
              topRight: Radius.circular(3),
            ),
            border: Border(
              top: BorderSide(
                color: ZenoraThemeColors.of(context).primaryAccent,
                width: 4.0,
              ),
            ),
          ),
          indicatorWeight: 0,
          indicatorPadding: const EdgeInsets.only(top: 44),
          labelStyle: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 15,
            color: ZenoraThemeColors.of(context).primaryAccent,
          ),
          unselectedLabelColor: ZenoraThemeColors.of(context).secondaryText,
          labelPadding: const EdgeInsets.only(top: 2),
          tabs: [
            Tab(text: 'CHATS'),
            Tab(text: 'CONTACTS'),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: <Widget>[
                userChats[0]["options"].length == 0
                    ? const EmptyChats(
                        padding: EdgeInsets.only(top: 50),
                      )
                    : SingleChildScrollView(
                        child: UserChats(chatSections: userChats),
                      ),
                FlexibleScrollbar(
                  alwaysVisible: true,
                  controller: scrollController,
                  scrollThumbBuilder: (ScrollbarInfo info) {
                    return AnimatedContainer(
                      width: 5,
                      height: 31,
                      margin: const EdgeInsets.only(
                        right: 10,
                        top: 98,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(25),
                        color: ZenoraThemeColors.of(context).divider,
                      ),
                      duration: const Duration(milliseconds: 300),
                    );
                  },
                  child: SingleChildScrollView(
                    controller: scrollController,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 85),
                      child: UserChats(chatSections: userContacts),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
