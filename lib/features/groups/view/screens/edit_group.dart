import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:telware_cross_platform/features/groups/view/screens/members_screen.dart';
import '../../../../core/constants/keys.dart';
import '../../../../core/models/chat_model.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/providers/user_provider.dart';
import '../../../../core/services/zenora_api_client.dart';
import '../../repository/zenora_room_repository.dart';
import '../../../../core/theme/dimensions.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/sizes.dart';
import '../../../../core/utils.dart';
import '../../../chat/view/widget/member_tile_widget.dart';
import '../../../chat/view_model/chats_view_model.dart';
import '../../../stories/utils/utils_functions.dart';
import '../../../user/view/screens/blocked_users.dart';
import '../../../user/view/screens/invites_permissions_screen.dart';
import '../../../user/view/screens/last_seen_privacy_screen.dart';
import '../../../user/view/screens/phone_privacy_screen.dart';
import '../../../user/view/screens/profile_photo_privacy_screen.dart';
import '../../../user/view/screens/self_destruct_screen.dart';
import '../../../user/view/widget/settings_option_widget.dart';
import '../../../user/view/widget/settings_section.dart';
import '../../../user/view/widget/toolbar_widget.dart';
import '../widget/emoji_only_picker_widget.dart';
import 'add_members_screen.dart';


class EditGroup extends ConsumerStatefulWidget {
  static const String route = 'edit-chat';
  final ChatModel chatModel;
  const EditGroup({super.key, required this.chatModel});

  @override
  ConsumerState<EditGroup> createState() => _EditGroupState();
}

class _EditGroupState extends ConsumerState<EditGroup> {
  late List<Map<String, dynamic>> profileSections;
  final GlobalKey _widgetKey = GlobalKey();
  late FocusNode _textFieldFocusNode;
  late FocusNode _descriptionTextFieldFocusNode;
  final TextEditingController searchController = TextEditingController();
  final TextEditingController descriptionController = TextEditingController();
  bool _isEmojiKeyboardVisible = false;
  bool _quickDeleteVisible = false;
  Uint8List? imageBytes;
  bool isPublic = true;
  bool isOpen = true;
  bool _roomLoaded = false;
  bool _saving = false;
  String _roomChatId = '';
  String _roomType = 'group';
  File? _selectedAvatarFile;
  Map<String, dynamic> _roomProfile = <String, dynamic>{};
  final ZenoraRoomRepository _roomRepository = ZenoraRoomRepository.instance;
  late RenderBox renderBox;
  late Offset offset;

  String _makeIntialName(List<UserModel> members) {
    String name = "";
    if (ref.read(userProvider)?.screenFirstName == null) {
      name += 'noName';
    } else {
      name += ref.read(userProvider)!.screenFirstName;
    }
    for (var user in members) {
      name += " and ";
      name += user.screenFirstName;
    }
    return name;
  }

  Future<List<UserModel?>> getUsersInfo() async {
    final ChatModel chat = widget.chatModel;
    final List<UserModel?> users = [];
    for (final String userId in chat.userIds) {
      final UserModel? user =
          await ref.read(chatsViewModelProvider.notifier).getUser(userId);
      users.add(user);
    }
    return users;
  }

  @override
  void initState() {
    super.initState();
    imageBytes = widget.chatModel.photoBytes;
    searchController.text = widget.chatModel.title;
    _textFieldFocusNode = FocusNode();
    _descriptionTextFieldFocusNode = FocusNode();
    _textFieldFocusNode.addListener(() {
      if (_textFieldFocusNode.hasFocus) {
        setState(() {
          _isEmojiKeyboardVisible = false;
        });
      }
    });
    _loadRoomSettings();
  }

  @override
  void dispose() {
    _textFieldFocusNode.dispose();
    super.dispose();
  }

  Future<File?> pickImageFromGallery() async {
    final ImagePicker picker = ImagePicker();
    final XFile? pickedImage =
        await picker.pickImage(source: ImageSource.gallery);

    if (pickedImage != null) {
      return File(pickedImage.path);
    } else {
      debugPrint("No image selected.");
      return null;
    }
  }

  void _updateDependencies(UserModel? user) {
    profileSections = [
      {
        "title": "",
        "options": [
          {
            "icon": FontAwesomeIcons.heart,
            "text": 'Reactions',
            "trailing": "All",
            "routes": SelfDestructScreen.route
          },
          {
            "icon": FontAwesomeIcons.key,
            "text": 'Permissions',
            "trailing": "13/13",
            "routes": SelfDestructScreen.route
          },
          {
            "icon": FontAwesomeIcons.link,
            "text": 'Invite Links',
            "trailing": "1",
            "routes": SelfDestructScreen.route
          },
          {
            "icon": Icons.group,
            "text": 'Members',
            "trailing": "3",
            "routes": MembersScreen.route,
            "extra": widget.chatModel,
          },
        ],
        "trailing": ""
      },
    ];
  }

  Future<void> _loadRoomSettings() async {
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    if (roomId <= 0) return;
    try {
      final room = await _roomRepository.fetchRoomProfile(roomId);
      final permissions = room['chat_permissions'] is Map
          ? Map<String, dynamic>.from(room['chat_permissions'] as Map)
          : <String, dynamic>{};
      final avatarPath = (room['avatar_path'] ?? '').toString();
      Uint8List? loadedAvatar;
      if (avatarPath.isNotEmpty) {
        loadedAvatar = await ZenoraApiClient.instance.downloadAvatarBytes(avatarPath);
      }
      if (!mounted) return;
      setState(() {
        _roomProfile = room;
        _roomType = (room['type'] ?? 'group').toString();
        _roomChatId = (room['chat_id'] ?? '').toString();
        searchController.text = (room['name'] ?? widget.chatModel.title).toString();
        descriptionController.text = (room['bio'] ?? '').toString();
        isPublic = (room['visibility'] ?? 'private').toString() == 'public';
        isOpen = permissions['allow_messages'] == true ||
            permissions['allow_messages'] == 1 ||
            permissions['allow_messages'] == '1';
        imageBytes = loadedAvatar ?? widget.chatModel.photoBytes;
        _roomLoaded = true;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load room settings: $error')),
      );
    }
  }

  Future<void> _saveRoomSettings() async {
    if (_saving) return;
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    if (roomId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid group identifier')),
      );
      return;
    }
    if (!_roomLoaded) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Room settings are still loading')),
      );
      return;
    }
    if (searchController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group name is required')),
      );
      return;
    }
    // The existing edit screen has no username input. Do not silently turn a
    // private room public without the public username required by Zenora.
    if (isPublic && _roomChatId.trim().isEmpty &&
        ( _roomProfile['visibility'] ?? 'private').toString() == 'private') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A public username is required before this group can be public')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await _roomRepository.updateRoomProfile(
        roomId: roomId,
        name: searchController.text,
        chatId: isPublic ? _roomChatId : '',
        bio: descriptionController.text,
        avatar: _selectedAvatarFile,
      );

      await _roomRepository.updateRoomVisibility(
        roomId: roomId,
        visibility: isPublic ? 'public' : 'private',
        chatId: isPublic ? _roomChatId : '',
      );

      if (_roomType == 'group') {
        await _roomRepository.updateGroupPermissions(
          roomId: roomId,
          permissions: <String, dynamic>{
            'allow_messages': isOpen,
          },
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Room settings updated')),
      );
      context.pop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save room settings: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProvider);
    _updateDependencies(user);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        title: const Text(
          'Edit',
          style: TextStyle(
            color: Palette.primaryText,
            fontSize: Sizes.primaryText,
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: _saveRoomSettings,
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            Container(
              color: Palette.secondary,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 15,
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundImage:
                          imageBytes != null ? MemoryImage(imageBytes!) : null,
                      backgroundColor: imageBytes == null
                          ? getRandomColor(widget.chatModel.title)
                          : null,
                      child: imageBytes == null
                          ? Text(
                              getInitials(widget.chatModel.title),
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                                color: Palette.primaryText,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        children: [
                          TextField(
                            focusNode: _textFieldFocusNode,
                            controller: searchController,
                            decoration: InputDecoration(
                              border: InputBorder.none, // No border
                              enabledBorder: InputBorder
                                  .none, // No border when not focused
                              focusedBorder:
                                  InputBorder.none, // No border when focused
                              hintStyle: const TextStyle(color: Colors.white54),
                              contentPadding: const EdgeInsets.symmetric(
                                  vertical: 8.0, horizontal: 10.0),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _isEmojiKeyboardVisible == true
                                      ? Icons.keyboard
                                      : Icons.emoji_emotions_outlined,
                                  color: Palette.accentText,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _isEmojiKeyboardVisible =
                                        !_isEmojiKeyboardVisible;
                                    if (_isEmojiKeyboardVisible) {
                                      FocusScope.of(context).unfocus();
                                      if (_isEmojiKeyboardVisible) {
                                        FocusScope.of(context)
                                            .unfocus(); // Hide system keyboard
                                      }
                                    }
                                  });
                                },
                              ),
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            height: 2,
                            color: Palette.primary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SettingsOptionWidget(
              onTap: () async {
                File? file = await pickImageFromGallery();
                if (file != null) {
                  final localImageBytes = await file.readAsBytes();
                  setState(() {
                    _selectedAvatarFile = file;
                    imageBytes = localImageBytes;
                  });
                }
              },
              key: ValueKey(
                  "set-profile-photo${WidgetKeys.settingsOptionSuffix.value}"),
              icon: Icons.camera_alt_outlined,
              iconColor: Palette.primary,
              text: "Set Profile Photo",
              color: Palette.primary,
              showDivider: true,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 15),
              child: Container(
                color: Palette.secondary,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 15,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.group,
                            color: Palette.accentText,
                          ),
                          SizedBox(width: 15),
                          Text(
                            'Group Type',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w400,
                            ),
                          )
                        ],
                      ),
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            isPublic = !isPublic;
                            print(isPublic ? 'Public' : 'Private');
                          });
                        },
                        child: Text(
                          isPublic == true ? 'Public' : 'Private',
                          style: const TextStyle(
                            color: Palette.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 15),
              child: Container(
                color: Palette.secondary,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 15,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.key,
                            color: Palette.accentText,
                          ),
                          SizedBox(width: 15),
                          Text(
                            'Who can Post',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w400,
                            ),
                          )
                        ],
                      ),
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            isOpen = !isOpen;
                          });
                        },
                        child: Text(
                          isOpen == true ? 'Anyone' : 'Admins',
                          style: const TextStyle(
                            color: Palette.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ...List.generate(profileSections.length, (index) {
              final section = profileSections[index];
              final title = section["title"] ?? "";
              final options = section["options"];
              final trailing = section["trailing"] ?? "";
              return Column(
                children: [
                  SettingsSection(
                    title: title,
                    settingsOptions: options,
                    trailing: trailing,
                  ),
                  const SizedBox(height: Dimensions.sectionGaps),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}
