import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/sizes.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_management_repository.dart';
import 'package:telware_cross_platform/features/groups/view/screens/members_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_profile_photo_crop_screen.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';

class EditGroup extends ConsumerStatefulWidget {
  static const String route = '/edit-chat';
  final ChatModel chatModel;

  const EditGroup({super.key, required this.chatModel});

  @override
  ConsumerState<EditGroup> createState() => _EditGroupState();
}

class _EditGroupState extends ConsumerState<EditGroup> {
  final ZenoraRoomManagementRepository _repository =
      ZenoraRoomManagementRepository();
  final TextEditingController searchController = TextEditingController();
  final TextEditingController descriptionController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final FocusNode _nameFocusNode = FocusNode();
  final FocusNode _descriptionFocusNode = FocusNode();

  Timer? _usernameDebounce;
  int _usernameRequestGeneration = 0;
  bool _loading = true;
  bool _saving = false;
  bool _canManage = false;
  bool _isPublic = false;
  bool _isOpen = true;
  bool _initialIsOpen = true;
  bool _isCheckingUsername = false;
  bool? _usernameAvailable;
  String? _usernameError;
  String? _loadError;
  String _persistedVisibility = 'private';
  String _persistedUsername = '';
  String _avatarPath = '';
  Uint8List? imageBytes;
  File? _selectedAvatar;
  bool _removeAvatar = false;
  bool _isEmojiKeyboardVisible = false;

  int get _roomId => int.tryParse(widget.chatModel.id ?? '') ?? 0;
  bool get _isChannel => widget.chatModel.type == ChatType.channel;
  String get _normalizedUsername =>
      _usernameController.text.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();

  bool _asBool(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value.toString().trim().toLowerCase();
    return text == '1' || text == 'true' || text == 'yes';
  }

  bool _isLocallyValidUsername(String value) =>
      RegExp(r'^[a-z][a-z0-9_]{4,31}

  @override
  void initState() {
    super.initState();
    searchController.text = widget.chatModel.title;
    descriptionController.text = widget.chatModel.description ?? '';
    _nameFocusNode.addListener(() {
      if (_nameFocusNode.hasFocus && mounted) {
        setState(() => _isEmojiKeyboardVisible = false);
      }
    });
    _descriptionFocusNode.addListener(() {
      if (_descriptionFocusNode.hasFocus && mounted) {
        setState(() => _isEmojiKeyboardVisible = false);
      }
    });
    unawaited(_loadRoomProfile());
  }

  @override
  void dispose() {
    _usernameDebounce?.cancel();
    searchController.dispose();
    descriptionController.dispose();
    _usernameController.dispose();
    _nameFocusNode.dispose();
    _descriptionFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadRoomProfile() async {
    if (_roomId <= 0) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'ROOM_ID_REQUIRED';
        });
      }
      return;
    }
    try {
      final room = await _repository.fetchRoomProfile(_roomId);
      if (!_asBool(room['can_manage'])) {
        throw const ZenoraApiException('FORBIDDEN', 403);
      }
      final visibility =
          (room['visibility'] ?? 'private').toString().toLowerCase() == 'public'
              ? 'public'
              : 'private';
      final username = visibility == 'public'
          ? (room['chat_id'] ?? '').toString().trim()
          : '';
      final permissions = room['chat_permissions'] is Map
          ? Map<String, dynamic>.from(room['chat_permissions'] as Map)
          : <String, dynamic>{};
      Uint8List? avatar;
      final path = (room['avatar_path'] ?? '').toString();
      if (path.isNotEmpty) {
        try {
          avatar = await ZenoraApiClient.instance.downloadAvatarBytes(path);
        } catch (error) {
          debugPrint('[Zenora room management] avatar download failed: $error');
        }
      }
      if (!mounted) return;
      setState(() {
        _canManage = true;
        _loading = false;
        _loadError = null;
        _persistedVisibility = visibility;
        _isPublic = visibility == 'public';
        _persistedUsername = username;
        _usernameController.text = username;
        searchController.text = (room['name'] ?? '').toString();
        descriptionController.text = (room['bio'] ?? '').toString();
        _avatarPath = path;
        imageBytes = avatar;
        _selectedAvatar = null;
        _removeAvatar = false;
        _initialIsOpen = _asBool(permissions['allow_messages'], fallback: true);
        _isOpen = _initialIsOpen;
        _usernameAvailable = null;
        _usernameError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _canManage = false;
        _loadError = error is ZenoraApiException ? error.message : error.toString();
      });
    }
  }

  Future<void> _refreshPersistedState() async {
    try {
      final room = await _repository.fetchRoomProfile(_roomId);
      if (!mounted) return;
      final visibility =
          (room['visibility'] ?? 'private').toString().toLowerCase() == 'public'
              ? 'public'
              : 'private';
      setState(() {
        _persistedVisibility = visibility;
        _persistedUsername =
            visibility == 'public' ? (room['chat_id'] ?? '').toString() : '';
        _canManage = _asBool(room['can_manage']);
      });
    } catch (error) {
      debugPrint('[Zenora room management] refresh after partial save failed: $error');
    }
  }

  Future<File?> pickImageFromGallery() {
    return pickAndCropZenoraProfilePhoto(context, ImagePicker());
  }

  Future<void> _pickAvatar() async {
    final file = await pickImageFromGallery();
    if (!mounted || file == null) return;
    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _selectedAvatar = file;
        imageBytes = bytes;
        _removeAvatar = false;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not read the selected photo: $error')),
        );
      }
    }
  }

  Future<void> _removeCurrentAvatar() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Palette.secondary,
        title: const Text('Remove group photo?'),
        content: const Text(
          'The current group or channel photo will be removed for everyone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      imageBytes = null;
      _selectedAvatar = null;
      _removeAvatar = true;
    });
  }

  void _onUsernameChanged(String value) {
    _usernameDebounce?.cancel();
    final generation = ++_usernameRequestGeneration;
    setState(() {
      _usernameAvailable = null;
      _usernameError = null;
      _isCheckingUsername = false;
    });
    if (!_isPublic) return;

    final username = value.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (username.isEmpty) return;
    if (!_isLocallyValidUsername(username)) {
      setState(() {
        _usernameAvailable = false;
        _usernameError =
            'Use 5–32 characters, start with a letter, and do not end with _.';
      });
      return;
    }
    _usernameDebounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted && generation == _usernameRequestGeneration) {
        unawaited(_checkUsernameAvailability(generation));
      }
    });
  }

  Future<bool> _checkUsernameAvailability([int? generation]) async {
    _usernameDebounce?.cancel();
    final requestGeneration = generation ?? ++_usernameRequestGeneration;
    final username = _normalizedUsername;
    if (!_isLocallyValidUsername(username)) {
      if (mounted) {
        setState(() {
          _isCheckingUsername = false;
          _usernameAvailable = false;
          _usernameError = 'Enter a valid public username.';
        });
      }
      return false;
    }
    if (mounted) {
      setState(() {
        _isCheckingUsername = true;
        _usernameAvailable = null;
        _usernameError = null;
      });
    }
    try {
      final result = await _repository.checkPublicUsername(
        roomId: _roomId,
        username: username,
      );
      if (!mounted || requestGeneration != _usernameRequestGeneration) {
        return false;
      }
      final available =
          _asBool(result['valid']) && _asBool(result['available']);
      setState(() {
        _isCheckingUsername = false;
        _usernameAvailable = available;
        _usernameError =
            available ? null : 'This public username is already in use.';
      });
      return available;
    } catch (error) {
      if (!mounted || requestGeneration != _usernameRequestGeneration) {
        return false;
      }
      setState(() {
        _isCheckingUsername = false;
        _usernameAvailable = false;
        _usernameError = error is ZenoraApiException
            ? error.message
            : 'Could not verify this username. Check your connection.';
      });
      return false;
    }
  }

  Future<void> _save() async {
    if (_saving || _loading || !_canManage) return;
    final name = searchController.text.trim();
    final bio = descriptionController.text.trim();
    final username = _normalizedUsername;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group or channel name cannot be empty.')),
      );
      return;
    }
    if (name.length > 120 || bio.length > 255) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Name or description is too long.')),
      );
      return;
    }
    if (_isPublic && !_isLocallyValidUsername(username)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid public username.')),
      );
      return;
    }

    if (_isPublic) {
      final available = await _checkUsernameAvailability();
      if (!mounted) return;
      if (!available) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_usernameError ?? 'Choose an available username.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final targetVisibility = _isPublic ? 'public' : 'private';
      await _repository.updateRoomProfile(
        roomId: _roomId,
        name: name,
        bio: bio,
        chatId: targetVisibility == 'public' ? username : '',
        visibility: targetVisibility,
        avatar: _selectedAvatar,
        removeAvatar: _removeAvatar,
      );

      // Keep the existing Who-can-post interaction untouched. It continues
      // through its pre-existing Telware event only when the user changed it.
      if (_isOpen != _initialIsOpen) {
        ref.read(chattingControllerProvider).setPermissions(
          chatId: widget.chatModel.id ?? '',
          type: 'post',
          who: _isOpen ? 'everyone' : 'admin',
          onEventComplete: (result) {
            if (result['success'] != true && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('The posting permission could not be updated.'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group or channel information saved.')),
      );
      context.pop(true);
    } catch (error) {
      await _refreshPersistedState();
      if (!mounted) return;
      final message =
          error is ZenoraApiException ? error.message : error.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save all changes: $message'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateVisibilityChoice(bool makePublic) async {
    if (_saving || makePublic == _isPublic) return;
    if (!makePublic && _isPublic) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: Palette.secondary,
          title: const Text('Make this room private?'),
          content: const Text(
            'The public username will stop being available for discovery. '
            'People will need an invite link or an invitation to join.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Make Private'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _isPublic = makePublic;
      _usernameAvailable = null;
      _usernameError = null;
      _isCheckingUsername = false;
    });
    if (_isPublic && _usernameController.text.trim().isNotEmpty) {
      _onUsernameChanged(_usernameController.text);
    }
  }

  void _openInviteLinks() {
    context.push(Routes.inviteLinksScreen, extra: widget.chatModel);
  }

  Future<void> _copyPublicUsername() async {
    final username = _normalizedUsername;
    if (username.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: 't.me/$username'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Public link copied.')),
    );
  }

  Future<void> _sharePublicUsername() async {
    final username = _normalizedUsername;
    if (username.isEmpty) return;
    await Share.share('t.me/$username');
  }

  Widget _buildManageInviteLinksRow() {
    return Material(
      color: Palette.secondary,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _saving ? null : _openInviteLinks,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          child: Row(
            children: [
              const Icon(Icons.link, color: Palette.accentText),
              const SizedBox(width: 14),
              const Expanded(
                child: Text(
                  'Manage Invite Links',
                  style: TextStyle(color: Palette.primaryText, fontSize: 16),
                ),
              ),
              const Icon(Icons.chevron_right, color: Palette.accentText),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoomTypeSettings() {
    final roomLabel = _isChannel ? 'Channel' : 'Group';
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(15, 0, 15, 15),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          decoration: BoxDecoration(
            color: Palette.secondary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  '$roomLabel type',
                  style: const TextStyle(
                    color: Palette.primary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              RadioListTile<bool>(
                value: false,
                groupValue: _isPublic,
                activeColor: Palette.primary,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                title: Text('Private $roomLabel'),
                subtitle: const Text(
                  'Private rooms can only be joined if you were invited or have an invite link.',
                  style: TextStyle(color: Palette.accentText, fontSize: 13, height: 1.35),
                ),
                onChanged: _saving ? null : (_) => _updateVisibilityChoice(false),
              ),
              RadioListTile<bool>(
                value: true,
                groupValue: _isPublic,
                activeColor: Palette.primary,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                title: Text('Public $roomLabel'),
                subtitle: const Text(
                  'Public rooms can be found in search and anyone on ZenoraChat can join.',
                  style: TextStyle(color: Palette.accentText, fontSize: 13, height: 1.35),
                ),
                onChanged: _saving ? null : (_) => _updateVisibilityChoice(true),
              ),
            ],
          ),
        ),
        if (_isPublic)
          Container(
            margin: const EdgeInsets.fromLTRB(15, 0, 15, 15),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Palette.secondary,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Permanent link',
                  style: TextStyle(color: Palette.primary, fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _usernameController,
                  textCapitalization: TextCapitalization.none,
                  autocorrect: false,
                  onChanged: _onUsernameChanged,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    filled: true,
                    prefixText: 't.me/',
                    hintText: 'group_username',
                  ),
                ),
                const SizedBox(height: 6),
                if (_isCheckingUsername)
                  const Row(
                    children: [
                      SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      SizedBox(width: 8),
                      Text('Checking availability...', style: TextStyle(color: Palette.accentText, fontSize: 11)),
                    ],
                  )
                else if (_usernameAvailable == true)
                  const Text('This public username is available.', style: TextStyle(color: Colors.green, fontSize: 11))
                else if (_usernameError != null)
                  Text(_usernameError!, style: const TextStyle(color: Colors.red, fontSize: 11))
                else
                  const Text(
                    'Use 5–32 lowercase letters, numbers or underscores. Start with a letter and do not end with an underscore.',
                    style: TextStyle(color: Palette.accentText, fontSize: 11),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _normalizedUsername.isEmpty ? null : _copyPublicUsername,
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _normalizedUsername.isEmpty ? null : _sharePublicUsername,
                        icon: const Icon(Icons.share),
                        label: const Text('Share'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 0, 15, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildManageInviteLinksRow(),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: Text(
                  'You can create additional invite links that have a limited time or number of uses.',
                  style: TextStyle(color: Palette.accentText.withOpacity(0.9), fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showEmojiKeyboard() {
    setState(() {
      _isEmojiKeyboardVisible = !_isEmojiKeyboardVisible;
      if (_isEmojiKeyboardVisible) FocusScope.of(context).unfocus();
    });
  }

  Widget _photoPreview() {
    return CircleAvatar(
      radius: 32,
      backgroundColor:
          imageBytes == null ? getRandomColor(searchController.text) : null,
      backgroundImage: imageBytes == null ? null : MemoryImage(imageBytes!),
      child: imageBytes == null
          ? Text(
              getInitials(searchController.text),
              style: const TextStyle(
                fontWeight: FontWeight.w500,
                color: Palette.primaryText,
              ),
            )
          : null,
    );
  }

  Widget _infoRow({
    required IconData icon,
    required String title,
    required String trailing,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Material(
        color: Palette.secondary,
        child: InkWell(
          onTap: _saving ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 17),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(icon, color: Palette.accentText),
                    const SizedBox(width: 15),
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                Text(
                  trailing,
                  style: const TextStyle(color: Palette.primary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (!_canManage) {
      final message = _loadError == 'FORBIDDEN'
          ? 'You do not have permission to manage this group or channel.'
          : 'Could not load management settings: ' + (_loadError ?? 'Unknown error');
      return Scaffold(
        appBar: AppBar(title: const Text('Edit')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 38, color: Palette.accentText),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
                if (_loadError != 'FORBIDDEN') ...[
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _loadError = null;
                      });
                      unawaited(_loadRoomProfile());
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        title: Text(
          _isChannel ? 'Edit Channel' : 'Edit Group',
          style: const TextStyle(
            color: Palette.primaryText,
            fontSize: Sizes.primaryText,
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Save',
            icon: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: SingleChildScrollView(
          child: Column(
            children: [
              Container(
                color: Palette.secondary,
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _pickAvatar,
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          _photoPreview(),
                          Container(
                            decoration: const BoxDecoration(
                              color: Palette.primary,
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(5),
                            child: const Icon(Icons.camera_alt, size: 15),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        children: [
                          TextField(
                            focusNode: _nameFocusNode,
                            controller: searchController,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintStyle: const TextStyle(color: Colors.white54),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 10,
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _isEmojiKeyboardVisible
                                      ? Icons.keyboard
                                      : Icons.emoji_emotions_outlined,
                                  color: Palette.accentText,
                                ),
                                onPressed: _showEmojiKeyboard,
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
              SettingsOptionWidget(
                onTap: _pickAvatar,
                key: ValueKey('set-profile-photo${WidgetKeys.settingsOptionSuffix.value}'),
                icon: Icons.camera_alt_outlined,
                iconColor: Palette.primary,
                text: 'Set Profile Photo',
                color: Palette.primary,
                showDivider: true,
              ),
              if (_avatarPath.isNotEmpty || imageBytes != null)
                SettingsOptionWidget(
                  onTap: _removeCurrentAvatar,
                  icon: Icons.delete_outline,
                  iconColor: Colors.red,
                  text: 'Remove Profile Photo',
                  color: Colors.red,
                  showDivider: true,
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
                child: Column(
                  children: [
                    TextField(
                      focusNode: _descriptionFocusNode,
                      controller: descriptionController,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 255,
                      decoration: const InputDecoration(
                        hintText: 'Description',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintStyle: TextStyle(color: Colors.white54),
                        contentPadding: EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 10,
                        ),
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      height: 2,
                      color: Palette.secondary,
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'You can provide an optional description for your group or channel.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              _buildRoomTypeSettings(),
              _infoRow(
                icon: Icons.key,
                title: 'Who can Post',
                trailing: _isOpen ? 'Anyone' : 'Admins',
                onTap: () => setState(() => _isOpen = !_isOpen),
              ),
              SettingsSection(
                title: '',
                settingsOptions: [
                  {
                    'icon': FontAwesomeIcons.heart,
                    'text': 'Reactions',
                    'trailing': 'All',
                    'routes': Routes.selfDestructTimer,
                  },
                  {
                    'icon': FontAwesomeIcons.key,
                    'text': 'Permissions',
                    'trailing': '13/13',
                    'routes': Routes.selfDestructTimer,
                  },
                  {
                    'icon': FontAwesomeIcons.link,
                    'text': 'Invite Links',
                    'trailing': 'Manage',
                    'routes': MembersScreen.route,
                    'extra': widget.chatModel,
                  },
                  {
                    'icon': Icons.group,
                    'text': 'Members',
                    'trailing': 'View',
                    'routes': MembersScreen.route,
                    'extra': widget.chatModel,
                  },
                ],
                trailing: '',
              ),
              const SizedBox(height: Dimensions.sectionGaps),
            ],
          ),
        ),
      ),
    );
  }
}
).hasMatch(value) &&
      !value.endsWith('_');

  @override
  void initState() {
    super.initState();
    searchController.text = widget.chatModel.title;
    descriptionController.text = widget.chatModel.description ?? '';
    _nameFocusNode.addListener(() {
      if (_nameFocusNode.hasFocus && mounted) {
        setState(() => _isEmojiKeyboardVisible = false);
      }
    });
    _descriptionFocusNode.addListener(() {
      if (_descriptionFocusNode.hasFocus && mounted) {
        setState(() => _isEmojiKeyboardVisible = false);
      }
    });
    unawaited(_loadRoomProfile());
  }

  @override
  void dispose() {
    _usernameDebounce?.cancel();
    searchController.dispose();
    descriptionController.dispose();
    _usernameController.dispose();
    _nameFocusNode.dispose();
    _descriptionFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadRoomProfile() async {
    if (_roomId <= 0) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = 'ROOM_ID_REQUIRED';
        });
      }
      return;
    }
    try {
      final room = await _repository.fetchRoomProfile(_roomId);
      if (!_asBool(room['can_manage'])) {
        throw const ZenoraApiException('FORBIDDEN', 403);
      }
      final visibility =
          (room['visibility'] ?? 'private').toString().toLowerCase() == 'public'
              ? 'public'
              : 'private';
      final username = visibility == 'public'
          ? (room['chat_id'] ?? '').toString().trim()
          : '';
      final permissions = room['chat_permissions'] is Map
          ? Map<String, dynamic>.from(room['chat_permissions'] as Map)
          : <String, dynamic>{};
      Uint8List? avatar;
      final path = (room['avatar_path'] ?? '').toString();
      if (path.isNotEmpty) {
        try {
          avatar = await ZenoraApiClient.instance.downloadAvatarBytes(path);
        } catch (error) {
          debugPrint('[Zenora room management] avatar download failed: $error');
        }
      }
      if (!mounted) return;
      setState(() {
        _canManage = true;
        _loading = false;
        _loadError = null;
        _persistedVisibility = visibility;
        _isPublic = visibility == 'public';
        _persistedUsername = username;
        _usernameController.text = username;
        searchController.text = (room['name'] ?? '').toString();
        descriptionController.text = (room['bio'] ?? '').toString();
        _avatarPath = path;
        imageBytes = avatar;
        _selectedAvatar = null;
        _removeAvatar = false;
        _initialIsOpen = _asBool(permissions['allow_messages'], fallback: true);
        _isOpen = _initialIsOpen;
        _usernameAvailable = null;
        _usernameError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _canManage = false;
        _loadError = error is ZenoraApiException ? error.message : error.toString();
      });
    }
  }

  Future<void> _refreshPersistedState() async {
    try {
      final room = await _repository.fetchRoomProfile(_roomId);
      if (!mounted) return;
      final visibility =
          (room['visibility'] ?? 'private').toString().toLowerCase() == 'public'
              ? 'public'
              : 'private';
      setState(() {
        _persistedVisibility = visibility;
        _persistedUsername =
            visibility == 'public' ? (room['chat_id'] ?? '').toString() : '';
        _canManage = _asBool(room['can_manage']);
      });
    } catch (error) {
      debugPrint('[Zenora room management] refresh after partial save failed: $error');
    }
  }

  Future<File?> pickImageFromGallery() {
    return pickAndCropZenoraProfilePhoto(context, ImagePicker());
  }

  Future<void> _pickAvatar() async {
    final file = await pickImageFromGallery();
    if (!mounted || file == null) return;
    try {
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _selectedAvatar = file;
        imageBytes = bytes;
        _removeAvatar = false;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not read the selected photo: $error')),
        );
      }
    }
  }

  Future<void> _removeCurrentAvatar() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Palette.secondary,
        title: const Text('Remove group photo?'),
        content: const Text(
          'The current group or channel photo will be removed for everyone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      imageBytes = null;
      _selectedAvatar = null;
      _removeAvatar = true;
    });
  }

  void _onUsernameChanged(String value) {
    _usernameDebounce?.cancel();
    final generation = ++_usernameRequestGeneration;
    setState(() {
      _usernameAvailable = null;
      _usernameError = null;
      _isCheckingUsername = false;
    });
    if (!_isPublic) return;

    final username = value.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (username.isEmpty) return;
    if (!_isLocallyValidUsername(username)) {
      setState(() {
        _usernameAvailable = false;
        _usernameError =
            'Use 5–32 characters, start with a letter, and do not end with _.';
      });
      return;
    }
    _usernameDebounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted && generation == _usernameRequestGeneration) {
        unawaited(_checkUsernameAvailability(generation));
      }
    });
  }

  Future<bool> _checkUsernameAvailability([int? generation]) async {
    _usernameDebounce?.cancel();
    final requestGeneration = generation ?? ++_usernameRequestGeneration;
    final username = _normalizedUsername;
    if (!_isLocallyValidUsername(username)) {
      if (mounted) {
        setState(() {
          _isCheckingUsername = false;
          _usernameAvailable = false;
          _usernameError = 'Enter a valid public username.';
        });
      }
      return false;
    }
    if (mounted) {
      setState(() {
        _isCheckingUsername = true;
        _usernameAvailable = null;
        _usernameError = null;
      });
    }
    try {
      final result = await _repository.checkPublicUsername(
        roomId: _roomId,
        username: username,
      );
      if (!mounted || requestGeneration != _usernameRequestGeneration) {
        return false;
      }
      final available =
          _asBool(result['valid']) && _asBool(result['available']);
      setState(() {
        _isCheckingUsername = false;
        _usernameAvailable = available;
        _usernameError =
            available ? null : 'This public username is already in use.';
      });
      return available;
    } catch (error) {
      if (!mounted || requestGeneration != _usernameRequestGeneration) {
        return false;
      }
      setState(() {
        _isCheckingUsername = false;
        _usernameAvailable = false;
        _usernameError = error is ZenoraApiException
            ? error.message
            : 'Could not verify this username. Check your connection.';
      });
      return false;
    }
  }

  Future<void> _save() async {
    if (_saving || _loading || !_canManage) return;
    final name = searchController.text.trim();
    final bio = descriptionController.text.trim();
    final username = _normalizedUsername;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group or channel name cannot be empty.')),
      );
      return;
    }
    if (name.length > 120 || bio.length > 255) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Name or description is too long.')),
      );
      return;
    }
    if (_isPublic && !_isLocallyValidUsername(username)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid public username.')),
      );
      return;
    }

    if (_isPublic) {
      final available = await _checkUsernameAvailability();
      if (!mounted) return;
      if (!available) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_usernameError ?? 'Choose an available username.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final targetVisibility = _isPublic ? 'public' : 'private';
      await _repository.updateRoomProfile(
        roomId: _roomId,
        name: name,
        bio: bio,
        chatId: targetVisibility == 'public' ? username : '',
        visibility: targetVisibility,
        avatar: _selectedAvatar,
        removeAvatar: _removeAvatar,
      );

      // Keep the existing Who-can-post interaction untouched. It continues
      // through its pre-existing Telware event only when the user changed it.
      if (_isOpen != _initialIsOpen) {
        ref.read(chattingControllerProvider).setPermissions(
          chatId: widget.chatModel.id ?? '',
          type: 'post',
          who: _isOpen ? 'everyone' : 'admin',
          onEventComplete: (result) {
            if (result['success'] != true && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('The posting permission could not be updated.'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group or channel information saved.')),
      );
      context.pop(true);
    } catch (error) {
      await _refreshPersistedState();
      if (!mounted) return;
      final message =
          error is ZenoraApiException ? error.message : error.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save all changes: $message'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _updateVisibilityChoice() {
    setState(() {
      _isPublic = !_isPublic;
      _usernameAvailable = null;
      _usernameError = null;
      _isCheckingUsername = false;
    });
    if (_isPublic && _usernameController.text.trim().isNotEmpty) {
      _onUsernameChanged(_usernameController.text);
    }
  }

  void _showEmojiKeyboard() {
    setState(() {
      _isEmojiKeyboardVisible = !_isEmojiKeyboardVisible;
      if (_isEmojiKeyboardVisible) FocusScope.of(context).unfocus();
    });
  }

  Widget _photoPreview() {
    return CircleAvatar(
      radius: 32,
      backgroundColor:
          imageBytes == null ? getRandomColor(searchController.text) : null,
      backgroundImage: imageBytes == null ? null : MemoryImage(imageBytes!),
      child: imageBytes == null
          ? Text(
              getInitials(searchController.text),
              style: const TextStyle(
                fontWeight: FontWeight.w500,
                color: Palette.primaryText,
              ),
            )
          : null,
    );
  }

  Widget _infoRow({
    required IconData icon,
    required String title,
    required String trailing,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Material(
        color: Palette.secondary,
        child: InkWell(
          onTap: _saving ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 17),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(icon, color: Palette.accentText),
                    const SizedBox(width: 15),
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                Text(
                  trailing,
                  style: const TextStyle(color: Palette.primary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (!_canManage) {
      final message = _loadError == 'FORBIDDEN'
          ? 'You do not have permission to manage this group or channel.'
          : 'Could not load management settings: ' + (_loadError ?? 'Unknown error');
      return Scaffold(
        appBar: AppBar(title: const Text('Edit')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 38, color: Palette.accentText),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
                if (_loadError != 'FORBIDDEN') ...[
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _loadError = null;
                      });
                      unawaited(_loadRoomProfile());
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.secondary,
        title: Text(
          _isChannel ? 'Edit Channel' : 'Edit Group',
          style: const TextStyle(
            color: Palette.primaryText,
            fontSize: Sizes.primaryText,
            fontWeight: FontWeight.w500,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Save',
            icon: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: SingleChildScrollView(
          child: Column(
            children: [
              Container(
                color: Palette.secondary,
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _pickAvatar,
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          _photoPreview(),
                          Container(
                            decoration: const BoxDecoration(
                              color: Palette.primary,
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(5),
                            child: const Icon(Icons.camera_alt, size: 15),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        children: [
                          TextField(
                            focusNode: _nameFocusNode,
                            controller: searchController,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintStyle: const TextStyle(color: Colors.white54),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 10,
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _isEmojiKeyboardVisible
                                      ? Icons.keyboard
                                      : Icons.emoji_emotions_outlined,
                                  color: Palette.accentText,
                                ),
                                onPressed: _showEmojiKeyboard,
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
              SettingsOptionWidget(
                onTap: _pickAvatar,
                key: ValueKey('set-profile-photo${WidgetKeys.settingsOptionSuffix.value}'),
                icon: Icons.camera_alt_outlined,
                iconColor: Palette.primary,
                text: 'Set Profile Photo',
                color: Palette.primary,
                showDivider: true,
              ),
              if (_avatarPath.isNotEmpty || imageBytes != null)
                SettingsOptionWidget(
                  onTap: _removeCurrentAvatar,
                  icon: Icons.delete_outline,
                  iconColor: Colors.red,
                  text: 'Remove Profile Photo',
                  color: Colors.red,
                  showDivider: true,
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
                child: Column(
                  children: [
                    TextField(
                      focusNode: _descriptionFocusNode,
                      controller: descriptionController,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 255,
                      decoration: const InputDecoration(
                        hintText: 'Description',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintStyle: TextStyle(color: Colors.white54),
                        contentPadding: EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 10,
                        ),
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      height: 2,
                      color: Palette.secondary,
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'You can provide an optional description for your group or channel.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
              _infoRow(
                icon: Icons.group,
                title: _isChannel ? 'Channel Type' : 'Group Type',
                trailing: _isPublic ? 'Public' : 'Private',
                onTap: _updateVisibilityChoice,
              ),
              if (_isPublic)
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 0, 15, 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Public link',
                        style: TextStyle(
                          color: Palette.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _usernameController,
                        textCapitalization: TextCapitalization.none,
                        autocorrect: false,
                        onChanged: _onUsernameChanged,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.link),
                          prefixText: '@',
                          hintText: 'group_username',
                        ),
                      ),
                      const SizedBox(height: 7),
                      if (_isCheckingUsername)
                        const Row(
                          children: [
                            SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Checking availability...',
                              style: TextStyle(
                                color: Palette.accentText,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        )
                      else if (_usernameAvailable == true)
                        const Text(
                          'This public username is available.',
                          style: TextStyle(color: Colors.green, fontSize: 11),
                        )
                      else if (_usernameError != null)
                        Text(
                          _usernameError!,
                          style: const TextStyle(color: Colors.red, fontSize: 11),
                        )
                      else
                        const Text(
                          'Use 5–32 lowercase letters, numbers or underscores. Start with a letter and do not end with an underscore.',
                          style: TextStyle(
                            color: Palette.accentText,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),
                ),
              _infoRow(
                icon: Icons.key,
                title: 'Who can Post',
                trailing: _isOpen ? 'Anyone' : 'Admins',
                onTap: () => setState(() => _isOpen = !_isOpen),
              ),
              SettingsSection(
                title: '',
                settingsOptions: [
                  {
                    'icon': FontAwesomeIcons.heart,
                    'text': 'Reactions',
                    'trailing': 'All',
                    'routes': Routes.selfDestructTimer,
                  },
                  {
                    'icon': FontAwesomeIcons.key,
                    'text': 'Permissions',
                    'trailing': '13/13',
                    'routes': Routes.selfDestructTimer,
                  },
                  {
                    'icon': FontAwesomeIcons.link,
                    'text': 'Invite Links',
                    'trailing': 'Manage',
                    'routes': MembersScreen.route,
                    'extra': widget.chatModel,
                  },
                  {
                    'icon': Icons.group,
                    'text': 'Members',
                    'trailing': 'View',
                    'routes': MembersScreen.route,
                    'extra': widget.chatModel,
                  },
                ],
                trailing: '',
              ),
              const SizedBox(height: Dimensions.sectionGaps),
            ],
          ),
        ),
      ),
    );
  }
}
