import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_radio_button_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class ZenoraPrivacyPolicyScreen extends ConsumerStatefulWidget {
  const ZenoraPrivacyPolicyScreen({
    super.key,
    required this.policyKey,
    required this.title,
    required this.question,
    required this.description,
  });

  final String policyKey;
  final String title;
  final String question;
  final String description;

  @override
  ConsumerState<ZenoraPrivacyPolicyScreen> createState() =>
      _ZenoraPrivacyPolicyScreenState();
}

class _ZenoraPrivacyPolicyScreenState
    extends ConsumerState<ZenoraPrivacyPolicyScreen> {
  String? _draft;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(zenoraPrivacyControllerProvider.notifier).load(),
    );
  }

  Future<void> _save() async {
    final state = ref.read(zenoraPrivacyControllerProvider);
    final selected = _draft ?? state.settings[widget.policyKey] ?? 'everybody';
    try {
      await ref.read(zenoraPrivacyControllerProvider.notifier).updatePolicy(
            policyKey: widget.policyKey,
            visibility: selected,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Privacy settings updated')),
      );
      context.pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not update privacy settings: $error'),
          backgroundColor: Palette.error,
        ),
      );
    }
  }

  void _openExceptions(String effect) {
    context.push(Routes.privacyExceptions(widget.policyKey, effect)).then((_) {
      if (mounted) {
        ref.read(zenoraPrivacyControllerProvider.notifier).refreshCounts();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    Palette.bind(context);
    final state = ref.watch(zenoraPrivacyControllerProvider);
    final saved = state.settings[widget.policyKey] ?? 'everybody';
    final selected = _draft ?? saved;
    final counts = state.exceptionCounts[widget.policyKey] ??
        const <String, int>{'allow': 0, 'deny': 0};
    final dirty = selected != saved;

    return Scaffold(
      appBar: ToolbarWidget(
        title: widget.title,
        actions: [
          if (dirty)
            IconButton(
              tooltip: 'Save',
              onPressed: state.saving ? null : _save,
              icon: state.saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
            ),
        ],
      ),
      body: state.loading && !state.loaded
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                children: [
                  if (state.error != null && !state.loaded)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(
                            'Could not load your privacy settings.',
                            style: TextStyle(color: Palette.error),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () => ref
                                .read(zenoraPrivacyControllerProvider.notifier)
                                .load(force: true),
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                  SettingsSection(
                    title: widget.question,
                    settingsOptions: const [],
                    actions: [
                      SettingsRadioButtonWidget(
                        text: 'Everybody',
                        isSelected: selected == 'everybody',
                        onTap: state.saving
                            ? () {}
                            : () => setState(() => _draft = 'everybody'),
                      ),
                      SettingsRadioButtonWidget(
                        text: 'My Contacts',
                        isSelected: selected == 'contacts',
                        onTap: state.saving
                            ? () {}
                            : () => setState(() => _draft = 'contacts'),
                      ),
                      SettingsRadioButtonWidget(
                        text: 'Nobody',
                        isSelected: selected == 'nobody',
                        onTap: state.saving
                            ? () {}
                            : () => setState(() => _draft = 'nobody'),
                        showDivider: false,
                      ),
                    ],
                    trailing: widget.description,
                  ),
                  const SizedBox(height: Dimensions.sectionGaps),
                  SettingsSection(
                    title: 'Add exceptions',
                    settingsOptions: const [],
                    actions: [
                      if (selected != 'everybody')
                        SettingsOptionWidget(
                          text: widget.policyKey == ZenoraPrivacyPolicies.lastSeen
                              ? 'Always Share With'
                              : 'Always Allow',
                          trailing: (counts['allow'] ?? 0).toString(),
                          onTap: () => _openExceptions('allow'),
                          showDivider: selected != 'nobody',
                        ),
                      if (selected != 'nobody')
                        SettingsOptionWidget(
                          text: widget.policyKey == ZenoraPrivacyPolicies.lastSeen
                              ? 'Never Share With'
                              : 'Never Allow',
                          trailing: (counts['deny'] ?? 0).toString(),
                          onTap: () => _openExceptions('deny'),
                          showDivider: false,
                        ),
                    ],
                    trailing:
                        'These people override the selection above. Changes are saved to your ZenoraChat account.',
                  ),
                  if (widget.policyKey == ZenoraPrivacyPolicies.profilePhoto) ...[
                    const SizedBox(height: Dimensions.sectionGaps),
                    SettingsSection(
                      title: 'Public Profile',
                      settingsOptions: const [],
                      actions: [
                        SettingsOptionWidget(
                          icon: Icons.lock_outline_rounded,
                          text: 'Public Profile',
                          trailing: 'Coming soon...',
                          color: Palette.accentText,
                          iconColor: Palette.accentText,
                          onTap: null,
                          showDivider: false,
                        ),
                      ],
                      trailing:
                          'Public Profile is not available yet. Your regular profile photos continue to use the privacy settings above.',
                    ),
                  ],
                  if (state.saving)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
    );
  }
}
