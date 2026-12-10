import 'dart:io';
import 'dart:math';
import 'package:go_router/go_router.dart';
import 'package:typed_data/typed_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/chat_model.dart';
import '../../../../core/models/message_model.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/providers/user_provider.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/sizes.dart';
import '../../../auth/view/widget/auth_floating_action_button.dart';
import '../../../chat/enum/chatting_enums.dart';
import '../../../chat/view/screens/chat_screen.dart';
import '../../../chat/view/widget/member_tile_widget.dart';
import '../../repository/zenora_room_repository.dart';
import '../../../../core/services/zenora_api_client.dart';
import '../../../home/models/home_state.dart';
import '../../../home/view_model/home_view_model.dart';
import '../../../stories/utils/utils_functions.dart';

class SelectChannelMembers extends ConsumerStatefulWidget {
  static const String route = '/select-channel-members';

  final String channelName;
  final String channelDiscription;
  final String privacy;
  final File? channelImage;
  final String chatId;

  const SelectChannelMembers({
    super.key,
    required this.channelName,
    required this.privacy,
    required this.channelDiscription,
    required this.channelImage,
    this.chatId = '',
  });

  @override
  ConsumerState<SelectChannelMembers> createState() => _SelectChannelMembers();
}

class _SelectChannelMembers extends ConsumerState<SelectChannelMembers>
    with TickerProviderStateMixin {
  final TextEditingController searchController = TextEditingController();
  List<UserModel> usersGlobalSearchResults = [];

  int _numSelected = 0;
  final List<UserModel> _selectedUsers = <UserModel>[];

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  void _toggleSelectUser(UserModel user) {
    if (_selectedUsers.contains(user)) {
      _selectedUsers.remove(user);
      _numSelected--;
    } else {
      _selectedUsers.add(user);
      _numSelected++;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<HomeState>(
      homeViewModelProvider,
      (_, state) {
        usersGlobalSearchResults = state.usersGlobalSearchResults;
        setState(() {});
      },
    );
    return Scaffold(
      backgroundColor: Palette.background,
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            context.pop(); // Navigate back when pressed
          },
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add Subscribers',
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: Sizes.primaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              '$_numSelected members',
              style: const TextStyle(
                color: Palette.accentText,
                fontSize: Sizes.secondaryText,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: TextField(
              controller: searchController,
              onSubmitted: (value) {
                _filterView(value);
              },
              decoration: const InputDecoration(
                hintText: 'Add contacts to your channel',
                hintStyle: TextStyle(color: Palette.accentText),
                prefixIcon: Icon(Icons.search, color: Palette.accentText),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              shrinkWrap: true,
              // To allow proper layout within parent widgets
              itemCount: usersGlobalSearchResults.length,
              itemBuilder: (context, index) {
                UserModel user = usersGlobalSearchResults[index];
                return MemberTileWidget(
                  text: '${user.screenFirstName} ${user.screenLastName}',
                  subtext: user.status,
                  imagePath: user.photo,
                  onTap: () => _toggleSelectUser(user),
                  showSelected: _selectedUsers.contains(user),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: AuthFloatingActionButton(
        onSubmit: () async {
          print(
              'channel name ${widget.channelName} \n members ${_selectedUsers} \n privacy ${widget.privacy}');
          List<String> membersIds = _selectedUsers
              .where((user) => user.id != null)
              .map((user) => user.id!)
              .toList();
          try {
            final selectedIds = membersIds
                .map((id) => int.tryParse(id) ?? 0)
                .where((id) => id > 0)
                .toList();
            final response = await ZenoraRoomRepository.instance.createRoom(
              type: 'channel',
              name: widget.channelName.trim(),
              bio: widget.channelDiscription,
              visibility: widget.privacy.toLowerCase(),
              chatId: widget.chatId,
              memberIds: selectedIds,
              avatar: widget.channelImage,
            );
            final room = Map<String, dynamic>.from(response['room'] as Map);
            final userIds = (room['member_ids'] as List? ?? const <dynamic>[])
                .map((id) => id.toString())
                .toList();
            final imageBytes = widget.channelImage == null
                ? null
                : await widget.channelImage!.readAsBytes();
            final ChatModel chat = ChatModel(
              title: (room['name'] ?? widget.channelName).toString(),
              userIds: userIds,
              admins: <String>[],
              creators: <String>[],
              type: ChatType.channel,
              messages: <MessageModel>[],
              photo: ZenoraApiClient.instance.avatarThumbnailUrl(room['avatar_path']),
              photoBytes: imageBytes,
              id: (room['id'] ?? '').toString(),
              description: (room['bio'] ?? widget.channelDiscription).toString(),
              memberCount: userIds.length,
            );
            if (!mounted) return;
            context.push(ChatScreen.route, extra: [chat, <MessageModel>[]]);
          } catch (error) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not create channel: $error')),
            );
          }
        },
      ),
    );
  }

  void _getSearchResults(String query, List<String> searchSpace,
      String filterType, bool isGlobalSearch) async {
    ref
        .read(homeViewModelProvider.notifier)
        .fetchSearchResults(query, searchSpace, filterType, isGlobalSearch);
  }

  void _filterView(String query) {
    List<String> allSearchSpace = ['channels', 'groups', 'chats'];
    _getSearchResults(query, allSearchSpace, 'text', true);
  }

  String randomPrivacy() {
    List<String> privacyOptions = ['Everyone', 'Contacts', 'Nobody'];
    return privacyOptions[Random().nextInt(privacyOptions.length)];
  }

  Future<Uint8List?> loadAssetImageBytes(String path) async {
    try {
      ByteData data = await rootBundle.load(path);
      return data.buffer.asUint8List();
    } catch (e) {
      return null; // Return null if image loading fails
    }
  }
}
