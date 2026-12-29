import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/user/view/screens/invites_permissions_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/blocked_users.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/screens/last_seen_privacy_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/phone_privacy_screen.dart';
import 'package:telware_cross_platform/features/user/view/screens/profile_photo_privacy_screen.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class PrivacySettingsScreen extends ConsumerStatefulWidget {
  static const String route = '/privacy';

  const PrivacySettingsScreen({super.key});

  @override
  ConsumerState<PrivacySettingsScreen> createState() =>
      _PrivacySettingsScreen();
}

class _PrivacySettingsScreen extends ConsumerState<PrivacySettingsScreen> {
  late List<Map<String, dynamic>> profileSections;

  final ZenoraSecurityRepository _securityRepository =
      ZenoraSecurityRepository();
  int? _blockedUsersCount;
  int? _activeSessionsCount;
  bool? _accountDeletionEnabled;
  bool _accountDeletionSettingUnavailable = false;
  bool _summaryLoading = true;
  bool _summaryRequestInFlight = false;
  Map<String, String> _privacySettings = const <String, String>{
    'last_seen': 'everybody',
    'profile_photo': 'everybody',
    'private_username': 'everybody',
    'groups_channels': 'everybody',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshSecuritySummary();
      ref.read(zenoraPrivacyControllerProvider.notifier).load();
    });
  }

  String _countLabel(int? count) {
    if (count != null) return count.toString();
    return _summaryLoading ? '…' : '—';
  }

  Future<void> _refreshSecuritySummary() async {
    if (_summaryRequestInFlight || !mounted) return;
    _summaryRequestInFlight = true;
    setState(() => _summaryLoading = true);
    try {
      final summary =
          await _securityRepository.fetchPrivacySecuritySummary();
      if (!mounted) return;
      setState(() {
        _blockedUsersCount = summary.blockedUsersCount;
        _activeSessionsCount = summary.activeSessionsEnabled
            ? summary.activeSessionsCount
            : null;
        _summaryLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _blockedUsersCount = null;
        _activeSessionsCount = null;
        _summaryLoading = false;
      });
      debugPrint('[Zenora privacy] summary refresh failed: $error');
    }

    try {
      final enabled = await _securityRepository.fetchAccountDeletionEnabled();
      if (!mounted) return;
      setState(() {
        _accountDeletionEnabled = enabled;
        _accountDeletionSettingUnavailable = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _accountDeletionEnabled = false;
        _accountDeletionSettingUnavailable = true;
      });
      debugPrint('[Zenora privacy] account-deletion setting unavailable: $error');
    } finally {
      _summaryRequestInFlight = false;
    }
  }

  Future<void> _openAndRefresh(String route) async {
    await context.push(route);
    if (mounted) {
      await _refreshSecuritySummary();
      await ref.read(zenoraPrivacyControllerProvider.notifier).refreshCounts();
    }
  }

  String _formatPrivacy(String privacy) {
    return privacy == "contacts"
        ? "My Contacts"
        : (privacy == "everybody" || privacy == "everyone")
            ? "Everybody"
            : capitalizeEachWord(privacy);
  }

  void _updateDependencies() {
    profileSections = [
      {
        "title": "Security",
        "options": [
          {
            "key": "blocked-users-option",
            "icon": Icons.front_hand_outlined,
            "text": 'Blocked Users',
            "onTap": () => _openAndRefresh(BlockedUsersScreen.route),
            "trailing": _countLabel(_blockedUsersCount)
          },
          {
            "key": "privacy-devices-option",
            "icon": Icons.devices,
            "text": 'Devices',
            "onTap": () => _openAndRefresh(Routes.devicesScreen),
            "trailing": _countLabel(_activeSessionsCount)
          },
          {
            "key": "privacy-change-password-option",
            "icon": Icons.lock_reset_outlined,
            "text": 'Change Password',
            "onTap": () => _openAndRefresh(Routes.changePassword),
          },
          {
            "key": "privacy-delete-account-option",
            "icon": Icons.delete_forever_outlined,
            "text": 'Delete Account',
            "subtext": 'Permanently remove your account',
            "color": Colors.redAccent,
            "iconColor": Colors.redAccent,
            "trailing": _accountDeletionEnabled == false
                ? (_accountDeletionSettingUnavailable
                    ? 'Unavailable'
                    : 'Disabled by admin')
                : _accountDeletionEnabled == null
                    ? 'Checking…'
                    : '',
            "trailingColor": Colors.redAccent,
            "onTap": _accountDeletionEnabled == true ||
                    _accountDeletionSettingUnavailable
                ? () => _openAndRefresh(Routes.deleteAccount)
                : null,
          },
        ],
        "trailing":
            "Manage blocked accounts, signed-in devices, your password and account deletion."
      },
      {
        "title": "Privacy",
        "options": [
          {
            "text": 'Private Username',
            "trailing": _formatPrivacy(
                _privacySettings['private_username'] ?? 'everybody'),
            "routes": PhonePrivacyScreen.route
          },
          {
            "text": 'Last Seen & Online',
            "trailing": _formatPrivacy(_privacySettings['last_seen'] ?? 'everybody'),
            "routes": LastSeenPrivacyScreen.route
          },
          {
            "text": 'Profile Photos',
            "trailing": _formatPrivacy(_privacySettings['profile_photo'] ?? 'everybody'),
            "routes": ProfilePhotoPrivacyScreen.route
          },
          {
            "text": 'Date of Birth',
            "trailing": 'Coming Soon',
            "color": ZenoraThemeColors.of(context).secondaryText,
            "trailingColor": ZenoraThemeColors.of(context).secondaryText
          },
          {
            "text": 'Messages',
            "trailing": 'Coming Soon',
            "color": ZenoraThemeColors.of(context).secondaryText,
            "trailingColor": ZenoraThemeColors.of(context).secondaryText
          },
          {
            "text": 'Voice Messages',
            "trailing": 'Coming Soon',
            "color": ZenoraThemeColors.of(context).secondaryText,
            "trailingColor": ZenoraThemeColors.of(context).secondaryText
          },
          {
            "text": 'Calls',
            "trailing": 'Coming Soon',
            "color": ZenoraThemeColors.of(context).secondaryText,
            "trailingColor": ZenoraThemeColors.of(context).secondaryText
          },
          {
            "text": 'Forwarded Messages',
            "trailing": 'Coming Soon',
            "color": ZenoraThemeColors.of(context).secondaryText,
            "trailingColor": ZenoraThemeColors.of(context).secondaryText
          },
          {
            "text": 'Groups & Channels',
            "trailing":
                _formatPrivacy(_privacySettings['groups_channels'] ?? 'everybody'),
            "routes": InvitesPermissionScreen.route
          },
        ],
        "trailing":
            "You can restrict which users are allowed to add you to groups and channels."
      },
      {
        "title": "Automatic account deletion",
        "options": [
          {"text": 'If away for', "trailing": "18 months"},
        ],
        "trailing": "If you do not come online at least once within this period,"
            " your account will be deleted along with all messages and contacts."
      }
    ];
  }

  @override
  Widget build(BuildContext context) {
    final privacyState = ref.watch(zenoraPrivacyControllerProvider);
    _privacySettings = privacyState.settings;
    _updateDependencies();

    return Scaffold(
      appBar: const ToolbarWidget(
        title: "Privacy and Security",
      ),
      body: SingleChildScrollView(
          child: Column(
        children: [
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
      )),
    );
  }
}
