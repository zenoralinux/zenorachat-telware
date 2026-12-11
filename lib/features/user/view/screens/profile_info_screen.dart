import 'package:flutter/material.dart';
import 'package:flutter_shakemywidget/flutter_shakemywidget.dart';
import 'package:go_router/go_router.dart';

import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_input_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';
import 'package:telware_cross_platform/features/user/view_model/user_state.dart';
import 'package:telware_cross_platform/features/user/view_model/user_view_model.dart';
import 'package:vibration/vibration.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:telware_cross_platform/features/user/repository/profile_update_diagnostics.dart';

class ProfileInfoScreen extends ConsumerStatefulWidget {
  static const String route = '/bio';

  const ProfileInfoScreen({super.key});

  @override
  ConsumerState<ProfileInfoScreen> createState() => _ProfileInfoScreen();
}

class _ProfileInfoScreen extends ConsumerState<ProfileInfoScreen>
    with SingleTickerProviderStateMixin {
  late UserModel _user;

  final firstNameShakeKey = GlobalKey<ShakeWidgetState>();
  final lastNameShakeKey = GlobalKey<ShakeWidgetState>();

  late final TextEditingController _firstNameController;
  late final TextEditingController _secondNameController;
  late final TextEditingController _bioController;

  bool _showSaveButton = false;
  bool _saving = false;
  bool _loadingProfile = true;
  bool _applyingServerProfile = false;
  bool _hasUserEditedDuringLoad = false;
  bool _channelBusy = false;
  bool _personalChannelLoadFailed = false;
  Map<String, dynamic>? _personalChannel;

  @override
  void initState() {
    super.initState();

    _user = ref.read(userLocalRepositoryProvider).getUser()!;
    _firstNameController =
        TextEditingController(text: _user.screenFirstName);
    _secondNameController =
        TextEditingController(text: _user.screenLastName);
    _bioController = TextEditingController(text: _user.bio);

    _firstNameController.addListener(_checkForChanges);
    _secondNameController.addListener(_checkForChanges);
    _bioController.addListener(_checkForChanges);

    _loadProfileInfo();
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _secondNameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _checkForChanges() {
    if (_loadingProfile && !_applyingServerProfile) {
      _hasUserEditedDuringLoad = true;
    }

    final screenName =
        '${_firstNameController.text.trim()} ${_secondNameController.text.trim()}'
            .trim();
    final originalName =
        '${_user.screenFirstName} ${_user.screenLastName}'.trim();
    final hasChanged =
        screenName != originalName || _bioController.text != _user.bio;

    if (hasChanged != _showSaveButton && mounted) {
      setState(() => _showSaveButton = hasChanged);
    }
  }

  Future<void> _loadProfileInfo() async {
    final userId = int.tryParse(_user.id ?? '') ?? 0;
    if (userId <= 0) {
      if (mounted) setState(() => _loadingProfile = false);
      return;
    }

    Object? channelError;
    final channelFuture = () async {
      try {
        return await ZenoraProfileRepository.instance.fetchPersonalChannel(userId);
      } catch (error) {
        channelError = error;
        debugPrint('[Zenora Profile Info] personal channel lookup failed: $error');
        return null;
      }
    }();

    UserModel? refreshedUser;
    Object? profileError;
    try {
      // rooms.php is the canonical web/API snapshot for the signed-in user.
      refreshedUser = await ref.read(userViewModelProvider.notifier)
          .refreshOwnProfileInfo(userId: userId);
    } catch (error) {
      profileError = error;
      debugPrint('[Zenora Profile Info] profile snapshot failed: $error');
    }

    if (!mounted) return;
    _applyingServerProfile = true;
    if (refreshedUser != null) {
      _user = refreshedUser;
      if (!_hasUserEditedDuringLoad) {
        _firstNameController.text = refreshedUser.screenFirstName;
        _secondNameController.text = refreshedUser.screenLastName;
        _bioController.text = refreshedUser.bio;
      }
    }
    setState(() => _loadingProfile = false);
    _applyingServerProfile = false;
    _checkForChanges();

    // A channel API failure is isolated from the core profile fields.
    final channel = await channelFuture;
    if (!mounted) return;
    setState(() {
      _personalChannel = channel;
      _personalChannelLoadFailed = channelError != null;
    });

    if (profileError != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not refresh profile info: $profileError')),
      );
    }
  }

  String get _personalChannelTitle {
    if (_personalChannelLoadFailed) return 'Could not load · Tap to retry';
    final name = (_personalChannel?['name'] ?? '').toString().trim();
    if (name.isNotEmpty) return name;
    final handle = (_personalChannel?['chat_id'] ?? '').toString().trim();
    return handle.isNotEmpty ? '@$handle' : '';
  }

  Future<void> _openPersonalChannelPicker() async {
    if (_channelBusy) return;

    try {
      final channels = await ZenoraProfileRepository.instance
          .fetchAvailableProfileChannels();
      if (!mounted) return;

      final selectedRoomId = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) {
          final currentId =
              int.tryParse((_personalChannel?['id'] ?? '').toString()) ?? 0;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.68,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Personal channel',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (_personalChannel != null)
                    ListTile(
                      leading: const Icon(Icons.link_off_outlined),
                      title: const Text('Remove personal channel'),
                      onTap: () => Navigator.of(sheetContext).pop(0),
                    ),
                  if (channels.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No eligible public channels found.'),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: channels.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, indent: 64),
                        itemBuilder: (context, index) {
                          final channel = channels[index];
                          final id = int.tryParse(
                                (channel['id'] ?? '').toString(),
                              ) ??
                              0;
                          final handle =
                              (channel['chat_id'] ?? '').toString().trim();
                          final channelName =
                              (channel['name'] ?? '').toString().trim();
                          final members = (channel['member_count'] ?? 0)
                              .toString();
                          final isSelected = id == currentId ||
                              channel['is_connected'] == true ||
                              channel['is_connected'] == 1 ||
                              channel['is_connected'] == '1';
                          return ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                channelName.isEmpty ? 'C' : channelName.substring(0, 1),
                              ),
                            ),
                            title: Text(
                              (channel['name'] ?? 'Channel').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${handle.isEmpty ? '' : '@$handle  ·  '}$members members',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: isSelected
                                ? const Icon(Icons.check_circle)
                                : const Icon(Icons.chevron_right),
                            onTap: id > 0
                                ? () => Navigator.of(sheetContext).pop(id)
                                : null,
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );

      if (selectedRoomId == null) return;
      setState(() => _channelBusy = true);
      await ZenoraProfileRepository.instance
          .updatePersonalChannel(roomId: selectedRoomId);
      final userId = int.tryParse(_user.id ?? '') ?? 0;
      final refreshedChannel = await ZenoraProfileRepository.instance
          .fetchPersonalChannel(userId);
      if (!mounted) return;
      setState(() {
        _personalChannel = refreshedChannel;
        _personalChannelLoadFailed = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Personal channel updated')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update personal channel: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _channelBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UserState>(userViewModelProvider, (previous, next) {
      if (next.type == UserStateType.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.message ?? 'Profile updated successfully'),
          ),
        );
      } else if (next.type == UserStateType.fail) {
        final message = next.message ?? 'Failed to update profile';
        if (message.startsWith(ZenoraProfileUpdateDiagnostics.marker)) {
          _showProfileUpdateDiagnostic(message);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      }
    });

    return Scaffold(
      appBar: ToolbarWidget(
        title: "Profile Info",
        actions: [
          if (_showSaveButton)
            IconButton(
              onPressed: _saving ? null : _updateUserData,
              icon: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
            )
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            SettingsSection(
              title: "Your Name",
              settingsOptions: const [],
              actions: [
                SettingsInputWidget(
                  key: Keys.profileInfoFirstNameInput,
                  controller: _firstNameController,
                  placeholder: "First Name",
                  shakeKey: Keys.profileInfoFirstNameShakeKey,
                ),
                SettingsInputWidget(
                  key: Keys.profileInfoLastNameInput,
                  controller: _secondNameController,
                  placeholder: "Last Name",
                  shakeKey: Keys.profileInfoLastNameShakeKey,
                ),
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: "Your channel",
              settingsOptions: [
                {
                  "text": "Personal channel",
                  "subtext": _personalChannelTitle,
                  "trailing": _channelBusy
                      ? "Saving..."
                      : (_personalChannelLoadFailed
                          ? "Retry"
                          : (_personalChannel == null ? "Add" : "Change")),
                  "onTap": _channelBusy ? null : _openPersonalChannelPicker,
                }
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: "Your bio",
              settingsOptions: const [],
              actions: [
                SettingsInputWidget(
                  key: Keys.profileInfoBioInput,
                  controller: _bioController,
                  placeholder: "Write about yourself...",
                  lettersCap: 160,
                )
              ],
              trailing: "You can add a few lines about yourself. Choose who can "
                  "see your bio in Settings",
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            const SettingsSection(
              title: "Your birthday",
              settingsOptions: [
                {
                  "text": "Date of birth",
                  "trailing": "Coming Soon",
                  "routes": "locked"
                }
              ],
              trailing: "Only your contacts can see your birthday. Change>",
            ),
          ],
        ),
      ),
    );
  }

  void _showProfileUpdateDiagnostic(String message) {
    final details = message
        .substring(ZenoraProfileUpdateDiagnostics.marker.length)
        .trim();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Profile update failed'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(
                '${details}\n\nSensitive request headers, cookies, CSRF tokens, and profile form values are not included.',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: details));
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Diagnostic details copied')),
                  );
                }
              },
              child: const Text('Copy details'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> _updateUserData() async {
    final firstName = _firstNameController.text.trim();
    final lastName = _secondNameController.text.trim();
    final bio = _bioController.text.trim();

    if (firstName.isEmpty) {
      return _shakeAndVibrate(Keys.profileInfoFirstNameShakeKey);
    }
    if (firstName.length + (lastName.isEmpty ? 0 : lastName.length + 1) > 64) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Name must be 64 characters or fewer')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final saved = await ref.read(userViewModelProvider.notifier).updateUserInfo(
            firstName,
            lastName,
            bio,
          );
      if (saved && mounted) context.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _shakeAndVibrate(GlobalKey<ShakeWidgetState> shakeKey) {
    shakeKey.currentState?.shake();
    Vibration.hasVibrator().then((hasVibrator) {
      if (hasVibrator ?? false) {
        Vibration.vibrate(duration: 100);
      }
    });
  }
}
