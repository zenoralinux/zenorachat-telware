import 'package:flutter/material.dart';
import 'package:flutter_shakemywidget/flutter_shakemywidget.dart';
import 'package:go_router/go_router.dart';

import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/user/view/screens/change_username_screen.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_input_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';
import 'package:telware_cross_platform/features/user/view_model/user_state.dart';
import 'package:telware_cross_platform/features/user/view_model/user_view_model.dart';
import 'package:vibration/vibration.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  final ZenoraProfileRepository _profileRepository =
      ZenoraProfileRepository.instance;

  bool _showSaveButton = false;
  bool _syncingControllers = false;
  bool _loadingChannel = true;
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

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshProfileFromZenora();
      _loadPersonalChannel();
    });
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _secondNameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  void _checkForChanges() {
    if (_syncingControllers) return;
    final editedName =
        '${_firstNameController.text.trim()} ${_secondNameController.text.trim()}'
            .trim();
    final originalName =
        '${_user.screenFirstName} ${_user.screenLastName}'.trim();
    final hasChanged =
        editedName != originalName || _bioController.text.trim() != _user.bio;
    if (hasChanged != _showSaveButton && mounted) {
      setState(() => _showSaveButton = hasChanged);
    }
  }

  Future<void> _refreshProfileFromZenora() async {
    final userId = int.tryParse(_user.id ?? '') ?? 0;
    if (userId <= 0) return;
    try {
      final refreshed =
          await ref.read(userViewModelProvider.notifier).refreshOwnProfile(userId);
      if (!mounted || refreshed == null || _showSaveButton) return;
      _syncingControllers = true;
      _user = refreshed;
      _firstNameController.text = refreshed.screenFirstName;
      _secondNameController.text = refreshed.screenLastName;
      _bioController.text = refreshed.bio;
      _syncingControllers = false;
      setState(() => _showSaveButton = false);
    } catch (error) {
      _syncingControllers = false;
      debugPrint('[Zenora profile info] refresh failed: $error');
    }
  }

  Future<void> _loadPersonalChannel() async {
    final userId = int.tryParse(_user.id ?? '') ?? 0;
    if (userId <= 0) {
      if (mounted) setState(() => _loadingChannel = false);
      return;
    }
    try {
      final channel = await _profileRepository.fetchPersonalChannel(userId);
      if (!mounted) return;
      setState(() {
        _personalChannel = channel;
        _loadingChannel = false;
      });
    } catch (error) {
      if (mounted) setState(() => _loadingChannel = false);
      debugPrint('[Zenora profile info] personal channel refresh failed: $error');
    }
  }

  Future<void> _openPublicUsernameSettings() async {
    await context.push<void>(ChangeUsernameScreen.route);
    if (!mounted) return;
    final refreshed = ref.read(userLocalRepositoryProvider).getUser();
    if (refreshed != null) setState(() => _user = refreshed);
  }

  Future<void> _openPersonalChannelPicker() async {
    final viewModel = ref.read(userViewModelProvider.notifier);
    List<Map<String, dynamic>> channels;
    try {
      channels = await viewModel.fetchAvailablePersonalChannels();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load channels: $error')),
      );
      return;
    }
    if (!mounted) return;

    final connectedId =
        int.tryParse((_personalChannel?['id'] ?? '').toString()) ?? 0;
    final selectedRoomId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        final maxHeight = MediaQuery.of(sheetContext).size.height * 0.72;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Personal channel',
                          style: Theme.of(sheetContext).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                if (_personalChannel != null)
                  ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.link_off_rounded),
                    ),
                    title: const Text('Remove personal channel'),
                    subtitle: const Text('Disconnect this channel from your profile'),
                    onTap: () => Navigator.pop(sheetContext, 0),
                  ),
                if (channels.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(Icons.campaign_outlined, size: 32),
                        SizedBox(height: 10),
                        Text('No eligible public channels found'),
                        SizedBox(height: 4),
                        Text(
                          'Create a public channel or check that you own one.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: channels.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, indent: 72),
                      itemBuilder: (context, index) {
                        final channel = channels[index];
                        final roomId =
                            int.tryParse((channel['id'] ?? '').toString()) ?? 0;
                        final name =
                            (channel['name'] ?? 'Channel').toString();
                        final handle =
                            (channel['chat_id'] ?? '').toString();
                        final members =
                            int.tryParse((channel['member_count'] ?? '').toString()) ?? 0;
                        final avatarPath =
                            (channel['avatar_path'] ?? '').toString();
                        final avatarUrl =
                            _profileRepository.publicMediaUrl(avatarPath);
                        final selected = roomId == connectedId;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: avatarUrl.isNotEmpty
                                ? NetworkImage(avatarUrl)
                                : null,
                            child: avatarUrl.isEmpty
                                ? const Icon(Icons.campaign_outlined)
                                : null,
                          ),
                          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text([
                            if (handle.isNotEmpty) '@$handle',
                            '$members members',
                          ].join(' · ')),
                          trailing: Icon(
                            selected
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                          onTap: roomId > 0
                              ? () => Navigator.pop(sheetContext, roomId)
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

    if (selectedRoomId == null || !mounted) return;
    final saved = await viewModel.updatePersonalChannel(selectedRoomId);
    if (!mounted) return;
    if (!saved) return;

    await _loadPersonalChannel();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          selectedRoomId == 0
              ? 'Personal channel removed from profile'
              : 'Personal channel connected to profile',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UserState>(userViewModelProvider, (previous, next) {
      if (next.type == UserStateType.fail) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.message ?? 'Failed to update profile')),
        );
      }
    });

    final channelName =
        (_personalChannel?['name'] ?? '').toString().trim();
    final channelHandle =
        (_personalChannel?['chat_id'] ?? '').toString().trim();
    final channelBio =
        (_personalChannel?['bio'] ?? '').toString().trim();
    final channelMembers =
        (_personalChannel?['member_count'] ?? '').toString();
    final publicUsername = (_user.publicUsername ?? '').trim();
    final privateUsername = _user.username.trim();

    return Scaffold(
      appBar: ToolbarWidget(
        title: 'Profile Info',
        actions: [
          if (_showSaveButton)
            IconButton(
              tooltip: 'Save',
              onPressed: _updateUserData,
              icon: const Icon(Icons.check),
            ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            SettingsSection(
              title: 'Your Name',
              settingsOptions: const [],
              actions: [
                SettingsInputWidget(
                  key: Keys.profileInfoFirstNameInput,
                  controller: _firstNameController,
                  placeholder: 'First Name',
                  shakeKey: Keys.profileInfoFirstNameShakeKey,
                ),
                SettingsInputWidget(
                  key: Keys.profileInfoLastNameInput,
                  controller: _secondNameController,
                  placeholder: 'Last Name',
                  shakeKey: Keys.profileInfoLastNameShakeKey,
                ),
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Public username',
              settingsOptions: [
                {
                  'text': publicUsername.isEmpty
                      ? 'Set a public username'
                      : '@$publicUsername',
                  'trailing': 'Change',
                  'subtext':
                      'People can find your profile using this username.',
                  'onTap': _openPublicUsernameSettings,
                },
              ],
            ),
            if (privateUsername.isNotEmpty) ...[
              const SizedBox(height: Dimensions.sectionGaps),
              SettingsSection(
                title: 'Private username',
                settingsOptions: [
                  {
                    'text': privateUsername,
                    'trailing': 'Private',
                    'subtext':
                        'Login identifier. It is separate from your public profile username.',
                  },
                ],
              ),
            ],
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Your channel',
              settingsOptions: [
                {
                  'text': 'Personal channel',
                  'trailing': _loadingChannel
                      ? 'Loading'
                      : (_personalChannel == null ? 'Add' : 'Change'),
                  'subtext': _personalChannel == null
                      ? 'Connect one of your public channels'
                      : [
                          if (channelHandle.isNotEmpty) '@$channelHandle',
                          if (channelMembers.isNotEmpty)
                            '$channelMembers subscribers',
                          if (channelBio.isNotEmpty) channelBio,
                        ].join(' · '),
                  'onTap': _loadingChannel ? null : _openPersonalChannelPicker,
                },
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Your bio',
              settingsOptions: const [],
              actions: [
                SettingsInputWidget(
                  key: Keys.profileInfoBioInput,
                  controller: _bioController,
                  placeholder: 'Write about yourself...',
                  lettersCap: 160,
                ),
              ],
              trailing:
                  'You can add a few lines about yourself. Choose who can see your bio in Settings',
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            const SettingsSection(
              title: 'Your birthday',
              settingsOptions: [
                {
                  'text': 'Date of birth',
                  'trailing': 'Coming Soon',
                },
              ],
              trailing: '',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _updateUserData() async {
    final userViewModel = ref.read(userViewModelProvider.notifier);
    final saved = await userViewModel.updateUserInfo(
      _firstNameController.text.trim(),
      _secondNameController.text.trim(),
      _bioController.text.trim(),
    );
    if (saved && mounted) context.pop();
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
