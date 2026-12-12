import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/view/widget/copyable_link_text_widget.dart';
import 'package:telware_cross_platform/features/user/repository/user_local_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_radio_button_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section_trailing.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class PhonePrivacyScreen extends ConsumerStatefulWidget {
  static const String route = '/privacy/phone';
  const PhonePrivacyScreen({super.key});
  @override
  ConsumerState<PhonePrivacyScreen> createState() => _PhonePrivacyScreenState();
}

class _PhonePrivacyScreenState extends ConsumerState<PhonePrivacyScreen> {
  late final UserModel _user;
  String _seePhoneSelectedOption = 'Nobody';
  String _findByPhoneSelectedOption = 'Everybody';
  String? _privateUsernameDraft;

  @override
  void initState() {
    super.initState();
    _user = ref.read(userLocalRepositoryProvider).getUser()!;
    Future.microtask(
      () => ref.read(zenoraPrivacyControllerProvider.notifier).load(),
    );
  }

  Future<void> _savePrivateUsername(String selected) async {
    try {
      await ref.read(zenoraPrivacyControllerProvider.notifier).updatePolicy(
            policyKey: ZenoraPrivacyPolicies.privateUsername,
            visibility: selected,
          );
      if (!mounted) return;
      setState(() => _privateUsernameDraft = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Private username privacy updated')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not update private username privacy: $error'),
          backgroundColor: Palette.error,
        ),
      );
    }
  }

  void _openExceptions(String effect) {
    context.push(Routes.privacyExceptions(
      ZenoraPrivacyPolicies.privateUsername,
      effect,
    )).then((_) {
      if (mounted) {
        ref.read(zenoraPrivacyControllerProvider.notifier).refreshCounts();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final privacyState = ref.watch(zenoraPrivacyControllerProvider);
    final savedPrivateUsername =
        privacyState.settings[ZenoraPrivacyPolicies.privateUsername] ?? 'everybody';
    final selectedPrivateUsername = _privateUsernameDraft ?? savedPrivateUsername;
    final privateUsernameDirty = selectedPrivateUsername != savedPrivateUsername;
    final exceptionCounts = privacyState.exceptionCounts[
            ZenoraPrivacyPolicies.privateUsername] ??
        const <String, int>{'allow': 0, 'deny': 0};

    return Scaffold(
      appBar: ToolbarWidget(
        title: 'Phone Number',
        actions: [
          if (privateUsernameDirty)
            IconButton(
              tooltip: 'Save private username privacy',
              onPressed: privacyState.saving
                  ? null
                  : () => _savePrivateUsername(selectedPrivateUsername),
              icon: privacyState.saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
            ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            SettingsSection(
              containerKey: const ValueKey('see-phone-privacy-section'),
              title: 'Who can see my phone number?',
              settingsOptions: const [],
              actions: [
                SettingsRadioButtonWidget(
                  key: const ValueKey('see-phone-privacy-everybody'),
                  text: 'Everybody',
                  isSelected: _seePhoneSelectedOption == 'Everybody',
                  onTap: () => setState(() => _seePhoneSelectedOption = 'Everybody'),
                ),
                SettingsRadioButtonWidget(
                  key: const ValueKey('see-phone-privacy-contacts'),
                  text: 'My Contacts',
                  isSelected: _seePhoneSelectedOption == 'My Contacts',
                  onTap: () => setState(() => _seePhoneSelectedOption = 'My Contacts'),
                ),
                SettingsRadioButtonWidget(
                  key: const ValueKey('see-phone-privacy-nobody'),
                  text: 'Nobody',
                  isSelected: _seePhoneSelectedOption == 'Nobody',
                  onTap: () => setState(() => _seePhoneSelectedOption = 'Nobody'),
                  showDivider: false,
                ),
              ],
            ),
            if (_seePhoneSelectedOption == 'Nobody') ...[
              const SizedBox(height: Dimensions.sectionGaps),
              SettingsSection(
                containerKey: const ValueKey('find-by-phone-privacy-section'),
                title: 'Who can find me by my number?',
                settingsOptions: const [],
                actions: [
                  SettingsRadioButtonWidget(
                    key: const ValueKey('find-by-phone-privacy-everybody'),
                    text: 'Everybody',
                    isSelected: _findByPhoneSelectedOption == 'Everybody',
                    onTap: () => setState(() => _findByPhoneSelectedOption = 'Everybody'),
                  ),
                  SettingsRadioButtonWidget(
                    key: const ValueKey('find-by-phone-privacy-contacts'),
                    text: 'My Contacts',
                    isSelected: _findByPhoneSelectedOption == 'My Contacts',
                    onTap: () => setState(() => _findByPhoneSelectedOption = 'My Contacts'),
                    showDivider: false,
                  ),
                ],
              ),
            ],
            const SettingsSectionTrailingWidget(
              actions: [
                Text(
                  'Users who have your number saved in their contacts will also see it on TelWare.',
                  style: TextStyle(
                    fontSize: Dimensions.fontSizeSmall,
                    color: Palette.accentText,
                  ),
                ),
              ],
            ),
            SettingsSectionTrailingWidget(
              padding: const EdgeInsets.fromLTRB(
                Dimensions.optionsHorizontalPad, 10,
                Dimensions.optionsHorizontalPad, 16,
              ),
              actions: [
                const Text(
                  'This public link opens a chat with you:',
                  style: TextStyle(
                    fontSize: Dimensions.fontSizeSmall,
                    color: Palette.accentText,
                  ),
                ),
                CopyableLinkTextWidget(
                  key: WidgetKeys.userChatCopyableLink,
                  linkText: 'https://t.me/' + _user.phone,
                ),
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Private Username',
              settingsOptions: const [],
              actions: [
                SettingsRadioButtonWidget(
                  text: 'Everybody',
                  isSelected: selectedPrivateUsername == 'everybody',
                  onTap: privacyState.saving
                      ? () {}
                      : () => setState(() => _privateUsernameDraft = 'everybody'),
                ),
                SettingsRadioButtonWidget(
                  text: 'My Contacts',
                  isSelected: selectedPrivateUsername == 'contacts',
                  onTap: privacyState.saving
                      ? () {}
                      : () => setState(() => _privateUsernameDraft = 'contacts'),
                ),
                SettingsRadioButtonWidget(
                  text: 'Nobody',
                  isSelected: selectedPrivateUsername == 'nobody',
                  onTap: privacyState.saving
                      ? () {}
                      : () => setState(() => _privateUsernameDraft = 'nobody'),
                  showDivider: false,
                ),
              ],
              trailing:
                  'This controls visibility of your private login username. It does not change your public @username or your sign-in credentials.',
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Private Username Exceptions',
              settingsOptions: const [],
              actions: [
                if (selectedPrivateUsername != 'everybody')
                  SettingsOptionWidget(
                    text: 'Always Allow',
                    trailing: (exceptionCounts['allow'] ?? 0).toString(),
                    onTap: () => _openExceptions('allow'),
                    showDivider: selectedPrivateUsername != 'nobody',
                  ),
                if (selectedPrivateUsername != 'nobody')
                  SettingsOptionWidget(
                    text: 'Never Allow',
                    trailing: (exceptionCounts['deny'] ?? 0).toString(),
                    onTap: () => _openExceptions('deny'),
                    showDivider: false,
                  ),
              ],
              trailing: 'Exceptions override the visibility rule for individual users.',
            ),
            if (privacyState.loading && !privacyState.loaded)
              const Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(),
              ),
            if (privacyState.error != null && !privacyState.loaded)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Could not load Private Username privacy: ' +
                      privacyState.error.toString(),
                  style: TextStyle(color: Palette.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
