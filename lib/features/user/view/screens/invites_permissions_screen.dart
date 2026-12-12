import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_privacy_policy_screen.dart';

class InvitesPermissionScreen extends StatelessWidget {
  static const String route = '/privacy/invites-permission';
  const InvitesPermissionScreen({super.key});
  @override
  Widget build(BuildContext context) => const ZenoraPrivacyPolicyScreen(
        policyKey: ZenoraPrivacyPolicies.groupsChannels,
        title: 'Groups & Channels',
        question: 'Who can add me to group chats and channels?',
        description:
            'Choose who can add you directly. Joining through an invite link or requesting to join a group or channel remains a separate action.',
      );
}
