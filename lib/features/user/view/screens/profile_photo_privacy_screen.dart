import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_privacy_policy_screen.dart';

class ProfilePhotoPrivacyScreen extends StatelessWidget {
  static const String route = '/privacy/profile-picture';
  const ProfilePhotoPrivacyScreen({super.key});
  @override
  Widget build(BuildContext context) => const ZenoraPrivacyPolicyScreen(
        policyKey: ZenoraPrivacyPolicies.profilePhoto,
        title: 'Profile Photos',
        question: 'Who can see my profile photos?',
        description:
            'Control who can view your profile photo gallery. A person explicitly allowed or denied below overrides this setting.',
      );
}
