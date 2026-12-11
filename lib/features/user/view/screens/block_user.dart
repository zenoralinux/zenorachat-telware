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
import 'package:telware_cross_platform/features/user/view/widget/empty_chats.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/user/view/widget/user_chats.dart';
import 'package:flexible_scrollbar/flexible_scrollbar.dart';
import 'package:telware_cross_platform/features/auth/view/widget/confirmation_dialog.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/user/view_model/user_state.dart';
import 'package:telware_cross_platform/features/user/view_model/user_view_model.dart';

class BlockUserScreen extends ConsumerStatefulWidget {
  static const String route = '/block-user';

  const BlockUserScreen({super.key});

  @override
  ConsumerState<BlockUserScreen> createState() => _BlockUserScreen();
}

class _BlockUserScreen extends ConsumerState<BlockUserScreen>
    with TickerProviderStateMixin {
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
      titleColor: Palette.primaryText,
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
        final targetId = int.tryParse(userId ?? '') ?? 0;
        if (targetId <= 0) {
          showToastMessage('This contact is not linked to a ZenoraChat account.');
          return;
        }
        try {
          await ref.read(userViewModelProvider.notifier).blockUser(userId: targetId.toString());
          final blockState = ref.read(userViewModelProvider);
          if (blockState.type == UserStateType.fail) {
            throw Exception(blockState.message ?? 'BLOCK_FAILED');
          }
          if (!mounted) return;
          context.pop();
          context.pop();
          showToastMessage('User blocked successfully');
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
      final contacts = await ZenoraSecurityRepository.instance.fetchContacts();
      if (!mounted) return;
      userContacts[0]["options"] = contacts.map((contact) {
        final option = <String, dynamic>{
          "text": contact.title,
          "imageMemory": contact.avatarBytes,
          "avatar": contact.avatarBytes == null ? true : null,
          "subtext": contact.handle,
          "userId": contact.id.toString(),
          "color": Palette.primaryText,
          "fontSize": 15.0,
          "fontWeight": FontWeight.w500,
          "subtextFontSize": 14.0,
          "imageWidth": 47.0,
          "imageHeight": 47.0,
        };
        option["onTap"] = () => blockConfirmationDialog(
          option["text"] as String,
          userId: option["userId"] as String,
          onConfirmKey: GlobalKeyCategoryManager.addKey('blockContactConfirm'),
          onCancelKey: GlobalKeyCategoryManager.addKey('blockContactCancel'),
        );
        return option;
      }).toList(growable: false);
      setState(() {});
    } catch (error) {
      debugPrint('Error fetching Zenora contacts: $error');
      if (mounted) showToastMessage('Could not load Zenora contacts.');
    }
  }

  @override
  void initState() {
    super.initState();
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
    _initializeContacts();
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
      MessageContent? lastMessageContent = chat.messages.isNotEmpty ? chat.messages.last.content : null;
      MessageContentType lastMessageContentType = chat.messages.isNotEmpty ? chat.messages.last.messageContentType : MessageContentType.text;
      String lastMessage = '';
      bool changeColor = false;
      if (lastMessageContent != null) {
        if (lastMessageContentType == MessageContentType.text) {
          lastMessage = (lastMessageContent as TextContent).text;
        } else {
          lastMessage = lastMessageContentType.content[0].toUpperCase() +
              lastMessageContentType.content.substring(1).toLowerCase();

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
        "trailing": chat.messages.isNotEmpty ? formatTimestamp(chat.messages.last.timestamp) : "",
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
          option["changeColor"] ? Palette.accent : Palette.accentText;
      option["trailingColor"] = Palette.accentText;
      option["color"] = Palette.primaryText;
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
      backgroundColor: Palette.secondary,
      appBar: AppBar(
        backgroundColor: Palette.tabBar,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            context.pop(); // Navigate back when pressed
          },
        ),
        title: const Text(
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
          indicator: const BoxDecoration(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(3),
              topRight: Radius.circular(3),
            ),
            border: Border(
              top: BorderSide(
                color: Palette.primary,
                width: 4.0,
              ),
            ),
          ),
          indicatorWeight: 0,
          indicatorPadding: const EdgeInsets.only(top: 44),
          labelStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 15,
            color: Palette.primary,
          ),
          unselectedLabelColor: Palette.accentText,
          labelPadding: const EdgeInsets.only(top: 2),
          tabs: const [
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
                        color: Palette.scrollBar,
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
