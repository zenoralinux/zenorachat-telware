import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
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

  void updateEmailConfirmationDialog(String email) {
    showConfirmationDialog(
      context: context,
      title: email,
      titleFontWeight: FontWeight.bold,
      titleColor: Palette.primaryText,
      titleFontSize: 18.0,
      subtitle:
          'This email address will be used every time you log in to your Telegram account from a new device.',
      subtitleFontWeight: FontWeight.normal,
      subtitleFontSize: 16.0,
      contentGap: 20.0,
      confirmText: 'Change Email',
      confirmColor: const Color.fromRGBO(100, 181, 239, 1),
      confirmPadding: const EdgeInsets.only(left: 40.0),
      cancelText: 'Cancel',
      cancelColor: const Color.fromRGBO(100, 181, 239, 1),
      onConfirm: () => {
        context.pop(),
        // Close the dialog
        context.push(Routes.changeEmail),
        // Return to Blocked Users screen which is the previous screen.
      },
      onCancel: () => {context.pop()},
      actionsAlignment: MainAxisAlignment.end,
    );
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
        ],
        "trailing":
            "Manage blocked accounts and review the devices signed in to your ZenoraChat account."
      },
      {
        "title": "Privacy",
        "options": [
          {
            "text": 'Phone Number & Private Username',
            "trailing": "My Contacts",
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
            "color": Palette.accentText,
            "trailingColor": Palette.accentText
          },
          {
            "text": 'Messages',
            "trailing": 'Coming Soon',
            "color": Palette.accentText,
            "trailingColor": Palette.accentText
          },
          {
            "text": 'Voice Messages',
            "trailing": 'Coming Soon',
            "color": Palette.accentText,
            "trailingColor": Palette.accentText
          },
          {
            "text": 'Calls',
            "trailing": 'Coming Soon',
            "color": Palette.accentText,
            "trailingColor": Palette.accentText
          },
          {
            "text": 'Forwarded Messages',
            "trailing": 'Coming Soon',
            "color": Palette.accentText,
            "trailingColor": Palette.accentText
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
        "title": "Delete my account",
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
