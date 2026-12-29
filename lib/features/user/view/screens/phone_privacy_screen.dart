import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_radio_button_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class PhonePrivacyScreen extends ConsumerStatefulWidget {
  static const String route = '/privacy/phone';

  const PhonePrivacyScreen({super.key});

  @override
  ConsumerState<PhonePrivacyScreen> createState() => _PhonePrivacyScreenState();
}

class _PhonePrivacyScreenState extends ConsumerState<PhonePrivacyScreen> {
  String? _privateUsernameDraft;

  @override
  void initState() {
    super.initState();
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
        SnackBar(content: Text('Private username privacy updated')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not update private username privacy: $error'),
          backgroundColor: ZenoraThemeColors.of(context).error,
        ),
      );
    }
  }

  void _openExceptions(String effect) {
    context.push(
      Routes.privacyExceptions(
        ZenoraPrivacyPolicies.privateUsername,
        effect,
      ),
    ).then((_) {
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
    final selectedPrivateUsername =
        _privateUsernameDraft ?? savedPrivateUsername;
    final privateUsernameDirty =
        selectedPrivateUsername != savedPrivateUsername;
    final exceptionCounts = privacyState.exceptionCounts[
            ZenoraPrivacyPolicies.privateUsername] ??
        const <String, int>{'allow': 0, 'deny': 0};

    return Scaffold(
      appBar: ToolbarWidget(
        title: 'Private Username',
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
                  : Icon(Icons.check),
            ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            SettingsSection(
              containerKey: const ValueKey('private-username-privacy-section'),
              title: 'Who can see my private username?',
              settingsOptions: [],
              actions: [
                SettingsRadioButtonWidget(
                  key: const ValueKey('private-username-privacy-everybody'),
                  text: 'Everybody',
                  isSelected: selectedPrivateUsername == 'everybody',
                  onTap: privacyState.saving
                      ? () {}
                      : () => setState(
                            () => _privateUsernameDraft = 'everybody',
                          ),
                ),
                SettingsRadioButtonWidget(
                  key: const ValueKey('private-username-privacy-contacts'),
                  text: 'My Contacts',
                  isSelected: selectedPrivateUsername == 'contacts',
                  onTap: privacyState.saving
                      ? () {}
                      : () => setState(
                            () => _privateUsernameDraft = 'contacts',
                          ),
                ),
                SettingsRadioButtonWidget(
                  key: const ValueKey('private-username-privacy-nobody'),
                  text: 'Nobody',
                  isSelected: selectedPrivateUsername == 'nobody',
                  onTap: privacyState.saving
                      ? () {}
                      : () => setState(
                            () => _privateUsernameDraft = 'nobody',
                          ),
                  showDivider: false,
                ),
              ],
              trailing:
                  'This controls visibility of your private login username. It does not change your public @username or your sign-in credentials.',
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Private Username Exceptions',
              settingsOptions: [],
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
              trailing:
                  'Exceptions override the visibility rule for individual users.',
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
                  style: TextStyle(color: ZenoraThemeColors.of(context).error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
