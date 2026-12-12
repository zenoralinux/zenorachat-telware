import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_privacy_repository.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_privacy_policy_screen.dart';

class LastSeenPrivacyScreen extends StatelessWidget {
  static const String route = '/privacy/last-seen';
  const LastSeenPrivacyScreen({super.key});
  @override
  Widget build(BuildContext context) => const ZenoraPrivacyPolicyScreen(
        policyKey: ZenoraPrivacyPolicies.lastSeen,
        title: 'Last Seen & Online',
        question: 'Who can see my last seen time?',
        description:
            'The same privacy rule controls your exact last-seen time and online status. Contacts are evaluated from your ZenoraChat contact list.',
      );
}
