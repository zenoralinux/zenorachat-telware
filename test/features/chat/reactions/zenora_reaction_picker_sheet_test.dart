import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_picker_sheet.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  testWidgets(
    'Choose a reaction only shows allowed animated emojis',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      addTearDown(() {
        VisibilityDetectorController.instance.updateInterval =
            const Duration(milliseconds: 500);
      });

      final scenarios = <Map<String, dynamic>>[
        <String, dynamic>{
          'profile': <String, dynamic>{
            'owner_user_id': '5',
            'is_member': 0,
            'reaction_emoji_allowlist': <String>['🔥'],
          },
        },
        <String, dynamic>{
          'profile': <String, dynamic>{
            'my_permissions': <String, dynamic>{'is_room_admin': 1},
            'reaction_emoji_allowlist': <String>['🔥'],
          },
        },
        <String, dynamic>{
          'profile': <String, dynamic>{
            'can_manage': 1,
            'is_member': 1,
            'reaction_emoji_allowlist': <String>['🔥'],
          },
        },
        <String, dynamic>{
          'profile': <String, dynamic>{
            'is_member': 1,
            'owner_user_id': '99',
            'reaction_emoji_allowlist': <String>['🔥'],
          },
          'siteAdmin': true,
        },
      ];

      for (final scenario in scenarios) {
        String? selected;
        final policy = ZenoraReactionPolicy.fromRoomProfile(
          scenario['profile'] as Map<String, dynamic>,
          currentUserId: '5',
          isSiteAdmin: scenario['siteAdmin'] == true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ZenoraReactionPickerSheet(
                policy: policy,
                onSelected: (emoji, sourcePosition) {
                  selected = emoji;
                  expect(sourcePosition, isNotNull);
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        expect(find.text('Choose a reaction'), findsOneWidget);
        expect(find.byType(ZenoraReactionEmojiPreview), findsOneWidget);
        expect(find.text('🔥'), findsNothing);
        expect(find.text('👍'), findsNothing);
        expect(policy.quickReactionEmojis, <String>['🔥']);

        await tester.tap(find.byType(ZenoraReactionEmojiPreview));
        expect(selected, '🔥');
      }
    },
  );
}
