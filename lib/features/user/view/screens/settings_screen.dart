import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';

import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_controller.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_selector.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_state.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/user/view/screens/change_username_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/profile_info_screen.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/profile_header_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/zenora_profile_photo_viewer.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_profile_photo_crop_screen.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  static const String route = '/settings';

  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreen();
}

class _SettingsScreen extends ConsumerState<SettingsScreen> {
  final ImagePicker _profilePhotoPicker = ImagePicker();
  bool _profilePhotoUploadInProgress = false;

  /// Uses the existing Telegram-style photo picker while sending the file
  /// directly to Zenora's profile-photo gallery API (never the story uploader).
  Future<void> _setProfilePhoto() async {
    if (_profilePhotoUploadInProgress) return;
    try {
      final cropped = await pickAndCropZenoraProfilePhoto(
        context,
        _profilePhotoPicker,
      );
      if (cropped == null || !mounted) return;

      setState(() => _profilePhotoUploadInProgress = true);
      await ZenoraProfileRepository.instance.uploadProfilePhoto(cropped);

      final localUser = ref.read(userLocalRepositoryProvider).getUser();
      final userId = int.tryParse(localUser?.id ?? '') ?? 0;
      if (userId <= 0) {
        throw StateError('The authenticated Zenora user id is unavailable.');
      }
      final refreshed = await ZenoraProfileRepository.instance
          .refreshCurrentUser(userId);
      if (refreshed == null) {
        throw StateError('Zenora did not return the updated profile.');
      }

      await ref.read(userLocalRepositoryProvider).setUser(refreshed);
      ref.read(userProvider.notifier).update((_) => refreshed);
    } catch (error) {
      debugPrint('[Zenora settings] profile photo upload failed: $error');
      if (mounted) showToastMessage('Could not update profile photo');
    } finally {
      if (mounted) setState(() => _profilePhotoUploadInProgress = false);
    }
  }

  Future<void> _refreshCurrentProfile() async {
    final localUser = ref.read(userLocalRepositoryProvider).getUser();
    final userId = int.tryParse(localUser?.id ?? '') ?? 0;
    if (userId <= 0) return;
    final refreshed =
        await ZenoraProfileRepository.instance.refreshCurrentUser(userId);
    if (!mounted || refreshed == null) return;
    await ref.read(userLocalRepositoryProvider).setUser(refreshed);
    ref.read(userProvider.notifier).update((_) => refreshed);
  }

  /// Opens the existing native profile-photo viewer from the Settings header.
  /// The viewer retains its original gestures and action menu; no new page or
  /// visual surface is introduced.
  Future<void> _openProfilePhotoGallery() async {
    final localUser = ref.read(userLocalRepositoryProvider).getUser();
    final userId = int.tryParse(localUser?.id ?? '') ?? 0;
    if (userId <= 0) return;
    try {
      final photos =
          await ZenoraProfileRepository.instance.fetchProfilePhotos(userId);
      if (!mounted) return;
      var initialIndex = photos.indexWhere((photo) {
        final value = photo['is_current'];
        return value == true || value == 1 || value == '1';
      });
      if (initialIndex < 0) initialIndex = 0;
      if (photos.isEmpty) {
        await _setProfilePhoto();
        return;
      }
      await showZenoraProfilePhotoViewer(
        context: context,
        photos: photos,
        initialIndex: initialIndex,
        title: [
          localUser?.screenFirstName ?? '',
          localUser?.screenLastName ?? '',
        ].join(' ').trim(),
        ownerId: userId,
        isOwnProfile: true,
        onChanged: _refreshCurrentProfile,
      );
    } catch (error) {
      debugPrint('[Zenora settings] could not open profile photos: $error');
      if (mounted) showToastMessage('Could not open profile photos');
    }
  }

  final List<Map<String, dynamic>> profileSections = [
    const {
      "title": "Settings",
      "options": [
        {
          "icon": Icons.chat_bubble_outline,
          "text": 'Chat Settings',
          "routes": 'locked'
        },
        {
          "key": "privacy-option",
          "icon": Icons.lock_outline_rounded,
          "text": 'Privacy and Security',
          "routes": '/privacy'
        },
        {
          "icon": Icons.notifications_none,
          "text": 'Notifications and Sounds',
          "routes": 'locked'
        },
        {
          "icon": Icons.pie_chart_outline,
          "text": 'Data and Storage',
          "routes": Routes.dataAndStorageScreen
        },
        {
          "icon": Icons.battery_saver_outlined,
          "text": 'Power Saving',
          "routes": 'locked'
        },
        {
          "icon": Icons.folder_outlined,
          "text": 'Chat Folders',
          "routes": 'locked'
        },
        {"icon": Icons.devices, "text": 'Devices', "routes": '/devices'},
        {
          "icon": Icons.language_rounded,
          "text": 'Language',
          "trailing": 'English',
          "routes": 'locked'
        },
      ]
    },
    const {
      "options": [
        {
          "icon": Icons.star_border_purple500_rounded,
          "text": 'Zenora chat Premium',
          "routes": "locked",
        },
        {
          "icon": Icons.star_border_rounded,
          "text": 'My Stars',
          "routes": "locked"
        },
        {
          "icon": Icons.storefront,
          "text": 'Zenora chat Business',
          "routes": "locked"
        },
        {
          "icon": Icons.card_giftcard,
          "text": 'Send a Gift',
          "routes": "locked"
        },
      ]
    },
    const {
      "title": "Help",
      "options": [
        {"icon": Icons.chat, "text": 'Ask a Question', "routes": "locked"},
        {
          "icon": Icons.question_mark,
          "text": 'Zenora chat FAQ',
          "routes": "locked"
        },
        {
          "icon": Icons.verified_user_outlined,
          "text": 'Privacy Policy',
          "routes": "locked"
        },
      ],
      "trailing": "Zenora chat for Android v11.2.0 (5299) store bundled arm64-v8a"
    }
  ];

  @override
  Widget build(BuildContext context) {
    Palette.bind(context);
    ref.listen<AuthState>(authViewModelProvider, (_, state) {
      if (state.type == AuthStateType.fail) {
        showToastMessage(state.message!);
      } else if (state.type == AuthStateType.unauthenticated) {
        context.push(Routes.home);
      }
    });

    final user = ref.watch(userProvider)!;
    final publicUsername = (user.publicUsername ?? '').trim();
    final selectedThemeMode = ZenoraThemeController.instance.themeMode;
    final themeModeLabel = switch (selectedThemeMode) {
      ThemeMode.system => 'Follow System',
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
    };
    Offset? appearanceTapOrigin;

    bool isLoading =
        ref.watch(authViewModelProvider).type == AuthStateType.loading;
    debugPrint('isLoading: $isLoading');

    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? const Color(0xFFF7F7F7)
          : Palette.background,
      body: isLoading
          ? const Center(child: CircularProgressIndicator.adaptive())
          : CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 145.0,
                  toolbarHeight: 80,
                  floating: false,
                  pinned: true,
                  leading: IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => context.pop()),
                  actions: [
                    const Icon(Icons.search),
                    const SizedBox(width: 16),
                    IconButton(
                        onPressed: () {
                          ref.read(chattingControllerProvider).clear();
                          ref.read(authViewModelProvider.notifier).logOut();
                          context.go(Routes.logIn);
                        },
                        icon: const Icon(Icons.exit_to_app_rounded)),
                  ],
                  flexibleSpace: LayoutBuilder(
                    builder: (context, constraints) {
                      return FlexibleSpaceBar(
                        title: ProfileHeader(
                          constraints: constraints,
                          photoBytes: user.photoBytes,
                          displayName: '${user.screenFirstName} ${user.screenLastName}',
                          substring: user.status,
                          onPhotoTap: _openProfilePhotoGallery,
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
                    child: Column(
                      children: [
                        SettingsSection(
                          settingsOptions: const [],
                          actions: [
                            GestureDetector(
                              onTap: _setProfilePhoto,
                              child:  SettingsOptionWidget(
                                key: Keys.settingsSetProfilePhotoOptions,
                                icon: Icons.camera_alt_outlined,
                                iconColor: Palette.primary,
                                text: "Set Profile Photo",
                                color: Palette.primary,
                                showDivider: false,
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                ),
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      const SizedBox(height: Dimensions.sectionGaps),
                      SettingsSection(
                        title: "Account",
                        settingsOptions: [
                          {
                            "key": "change-number-option",
                            "text": user.username.isNotEmpty
                                ? "@${user.username}"
                                : "—",
                            "subtext": "Private username",
                          },
                          {
                            "text": publicUsername.isNotEmpty
                                ? "@$publicUsername"
                                : "None",
                            "subtext": "Username",
                            "routes": ChangeUsernameScreen.route,
                          },
                          {
                            "key": "bio-option",
                            "text": user.bio != "" ? user.bio : "Bio",
                            "subtext":
                            user.bio != "" ? "Bio" : "Add a few words about yourself",
                            "routes": ProfileInfoScreen.route,
                          }
                        ],
                      ),
                    ],
                  )
                ),
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      const SizedBox(height: Dimensions.sectionGaps),
                      SettingsSection(
                        title: 'Appearance',
                        settingsOptions: const [],
                        actions: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (details) {
                              appearanceTapOrigin = details.globalPosition;
                            },
                            onTap: () => showZenoraThemeModeSheet(
                              context,
                              revealOrigin: appearanceTapOrigin,
                            ),
                            child: SettingsOptionWidget(
                              key: const ValueKey('appearance-theme-option'),
                              icon: Icons.palette_outlined,
                              iconColor: Palette.accent,
                              text: 'Appearance',
                              subtext: 'Choose Light, Dark or System',
                              trailing: themeModeLabel,
                              trailingColor: Palette.accent,
                              color: Palette.primaryText,
                              showDivider: false,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final section = profileSections[index];
                      final title = section["title"] ?? "";
                      final options = section["options"];
                      final trailing = section["trailing"] ?? "";
                      return Column(
                        children: [
                          const SizedBox(height: Dimensions.sectionGaps),
                          SettingsSection(
                            title: title,
                            settingsOptions: options,
                            trailing: trailing,
                          ),
                        ],
                      );
                    },
                    childCount: profileSections.length,
                  ),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: Dimensions.sectionGaps),
                ),
              ],
            ),
    );
  }
}
