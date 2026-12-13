import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:telware_cross_platform/features/groups/view/screens/members_screen.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';
import 'dart:typed_data';
import '../../../../core/constants/keys.dart';
import '../../../../core/models/chat_model.dart';
import '../../../../core/models/user_model.dart';
import '../../../../core/providers/user_provider.dart';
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
  static const String route = '/edit-chat';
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
  bool _originalAllowMessages = true;
  bool _isProfileLoading = true;
  bool _isSavingProfile = false;
  String? _profileLoadError;
  File? _pendingAvatar;
  Map<String, dynamic>? _roomProfile;
  final ZenoraRoomProfileRepository _roomProfileRepository =
      ZenoraRoomProfileRepository.instance;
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
    descriptionController.text = widget.chatModel.description ?? '';
    _textFieldFocusNode = FocusNode();
    _descriptionTextFieldFocusNode = FocusNode();
    _textFieldFocusNode.addListener(() {
      if (_textFieldFocusNode.hasFocus) {
        setState(() {
          _isEmojiKeyboardVisible = false;
        });
      }
    });
    _loadRoomProfile();
  }

  @override
  void dispose() {
    _textFieldFocusNode.dispose();
    _descriptionTextFieldFocusNode.dispose();
    searchController.dispose();
    descriptionController.dispose();
    super.dispose();
  }

  Future<void> _loadRoomProfile() async {
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    if (roomId <= 0) {
      if (!mounted) return;
      setState(() {
        _isProfileLoading = false;
        _profileLoadError = 'This room could not be identified. Return and try again.';
      });
      return;
    }

    if (mounted && !_isProfileLoading) {
      setState(() {
        _isProfileLoading = true;
        _profileLoadError = null;
      });
    } else {
      _profileLoadError = null;
    }

    try {
      final profile =
          await _roomProfileRepository.fetchRoomProfile(roomId: roomId);
      if (!mounted) return;
      if (!ZenoraRoomProfileRepository.canManageRoom(profile)) {
        showToastMessage('You do not have permission to edit this room.');
        context.pop();
        return;
      }

      final chatPermissions =
          profile['chat_permissions'] is Map
              ? Map<String, dynamic>.from(profile['chat_permissions'] as Map)
              : <String, dynamic>{};
      final avatarPath = (profile['avatar_path'] ?? '').toString();
      Uint8List? remoteAvatar;
      if (avatarPath.isNotEmpty) {
        try {
          remoteAvatar =
              await ZenoraApiClient.instance.downloadAvatarBytes(avatarPath);
        } catch (error) {
          debugPrint('[Zenora room profile] avatar preload failed: $error');
        }
      }
      if (!mounted) return;
      setState(() {
        _roomProfile = profile;
        searchController.text =
            (profile['name'] ?? widget.chatModel.title).toString();
        descriptionController.text =
            (profile['bio'] ?? widget.chatModel.description ?? '').toString();
        isPublic = (profile['visibility'] ?? 'public').toString() != 'private';
        _originalAllowMessages =
            (int.tryParse((chatPermissions['allow_messages'] ?? 1).toString()) ??
                    1) ==
                1;
        isOpen = _originalAllowMessages;
        imageBytes = remoteAvatar ?? widget.chatModel.photoBytes;
        _profileLoadError = null;
        _isProfileLoading = false;
      });
    } catch (error) {
      debugPrint('[Zenora room profile] initial load failed: $error');
      if (!mounted) return;

      final isAccessDenied = error is ZenoraApiException &&
          (error.statusCode == 403 ||
              error.message == 'FORBIDDEN' ||
              error.message == 'ROOM_NOT_FOUND');
      if (isAccessDenied) {
        showToastMessage('You do not have permission to edit this room.');
        context.pop();
        return;
      }

      setState(() {
        _isProfileLoading = false;
        _profileLoadError =
            'Could not load this room. Check your connection and try again.';
      });
    }
  }

  String _roomSaveErrorMessage(Object error) {
    final code = error is ZenoraApiException ? error.message : error.toString();
    switch (code) {
      case 'PUBLIC_USERNAME_REQUIRED':
        return 'Set a public username for this room on ZenoraChat Web before making it public.';
      case 'CHAT_ID_TAKEN':
        return 'This public username is already in use.';
      case 'FORBIDDEN':
        return 'You no longer have permission to edit this room.';
      case 'NAME_REQUIRED':
      case 'ROOM_ID_AND_NAME_REQUIRED':
        return 'Enter a room name.';
      default:
        return 'Could not save room changes: $code';
    }
  }

  Future<void> _saveRoomProfile() async {
    if (_isProfileLoading || _isSavingProfile || _roomProfile == null) return;
    final roomId = int.tryParse(widget.chatModel.id ?? '') ?? 0;
    final name = searchController.text.trim();
    if (name.isEmpty) {
      showToastMessage('Room name cannot be empty.');
      return;
    }

    final currentProfile = _roomProfile!;
    final currentVisibility =
        (currentProfile['visibility'] ?? 'public').toString();
    final nextVisibility = isPublic ? 'public' : 'private';
    final currentChatId = (currentProfile['chat_id'] ?? '').toString();
    final roomType = widget.chatModel.getChatTypeString();

    // The existing screen has no public-username editor. Do not send an
    // impossible private -> public transition; the web API requires a unique
    // public username and remains the final authority.
    if (currentVisibility == 'private' &&
        nextVisibility == 'public' &&
        currentChatId.trim().isEmpty) {
      showToastMessage(
        'Set a public username for this room on ZenoraChat Web first.',
      );
      return;
    }

    if (roomType != 'group' && isOpen != _originalAllowMessages) {
      showToastMessage(
        'The message policy control is available for groups only.',
      );
      return;
    }

    setState(() => _isSavingProfile = true);
    try {
      // Keep bio and public identity from the authoritative profile because
      // this Telware screen does not currently expose editors for those fields.
      final hasAvatarChange = _pendingAvatar != null;
      await _roomProfileRepository.updateRoomProfile(
        roomId: roomId,
        name: name,
        chatId: currentChatId,
        bio: (currentProfile['bio'] ?? '').toString(),
        avatar: _pendingAvatar,
      );
      if (hasAvatarChange) ZenoraApiClient.invalidateAvatarCache();
      // The upload is now committed. Keep the local preview but do not upload
      // the same file a second time if a later independent setting fails.
      _pendingAvatar = null;

      if (nextVisibility != currentVisibility) {
        await _roomProfileRepository.updateVisibility(
          roomId: roomId,
          visibility: nextVisibility,
          chatId: currentChatId,
        );
      }

      if (roomType == 'group' && isOpen != _originalAllowMessages) {
        await _roomProfileRepository.updateGroupPermissions(
          roomId: roomId,
          permissions: <String, int>{'allow_messages': isOpen ? 1 : 0},
        );
      }

      _pendingAvatar = null;
      final latest =
          await _roomProfileRepository.fetchRoomProfile(roomId: roomId);
      final latestAvatar = (latest['avatar_path'] ?? '').toString();
      Uint8List? latestBytes;
      if (latestAvatar.isNotEmpty) {
        latestBytes =
            await ZenoraApiClient.instance.downloadAvatarBytes(latestAvatar);
      }
      if (!mounted) return;
      setState(() {
        _roomProfile = latest;
        imageBytes = latestBytes;
        _originalAllowMessages = isOpen;
        _isProfileLoading = false;
      });
      await ref.read(chattingControllerProvider).getUserChats();
      if (mounted) context.pop(true);
    } catch (error) {
      debugPrint('[Zenora room profile] save failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_roomSaveErrorMessage(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingProfile = false);
    }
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
            onPressed: _isProfileLoading ||
                    _isSavingProfile ||
                    _roomProfile == null
                ? null
                : _saveRoomProfile,
          ),
        ],
      ),
      body: _isProfileLoading
          ? const Center(child: CircularProgressIndicator())
          : _profileLoadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.cloud_off_outlined,
                          color: Palette.accentText,
                          size: 32,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _profileLoadError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Palette.primaryText),
                        ),
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: _loadRoomProfile,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Try Again'),
                        ),
                      ],
                    ),
                  ),
                )
              : SingleChildScrollView(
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
                  try {
                    final localImageBytes = await file.readAsBytes();
                    if (!mounted) return;
                    setState(() {
                      _pendingAvatar = file;
                      imageBytes = localImageBytes;
                    });
                  } catch (error) {
                    debugPrint('[Zenora room profile] selected avatar read failed: $error');
                    if (mounted) {
                      showToastMessage('Could not read the selected room photo.');
                    }
                  }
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
