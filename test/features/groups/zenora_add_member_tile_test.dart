import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/view/widget/member_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/selection_check_indicator.dart';
import 'package:telware_cross_platform/features/groups/view/widget/zenora_add_member_tile.dart';

void main() {
  Widget host(Map<String, dynamic> user, {bool selected = false}) {
    return MaterialApp(
      home: Scaffold(
        body: ZenoraAddMemberTile(
          user: user,
          selected: selected,
          onTap: () {},
        ),
      ),
    );
  }

  group('Add Members New Group visual parity', () {
    testWidgets('uses the shared member row and avatar selection badge',
        (tester) async {
      await tester.pumpWidget(host({
        'id': 42,
        'display_name': 'Mina',
        'is_online': 1,
        'last_seen_at': '2020-01-01 10:00:00',
        // New Group does not display a verification badge.
        'is_verified': 1,
      }, selected: true));

      expect(find.byType(MemberTileWidget), findsOneWidget);
      expect(find.text('Mina'), findsOneWidget);
      expect(find.text('online'), findsOneWidget);
      expect(find.byType(SelectionCheckIndicator), findsOneWidget);
      expect(
        tester.getSize(find.byType(SelectionCheckIndicator)),
        const Size(20, 20),
      );
      expect(find.byIcon(Icons.verified_rounded), findsNothing);
      final subtitle = tester.widget<Text>(find.text('online'));
      expect(subtitle.style?.color, Palette.valid);
    });

    testWidgets('does not render a selection badge for an unselected row',
        (tester) async {
      await tester.pumpWidget(host({
        'id': 43,
        'display_name': 'Reza',
        'is_online': 0,
      }));

      expect(find.text('Reza'), findsOneWidget);
      expect(find.byType(SelectionCheckIndicator), findsNothing);
    });

    testWidgets('shows last-seen status when the API supplies it',
        (tester) async {
      final lastSeen = DateTime.now()
          .subtract(const Duration(days: 1))
          .toUtc()
          .toIso8601String();
      await tester.pumpWidget(host({
        'id': 44,
        'display_name': 'Sara',
        'is_online': 0,
        'last_seen_at': lastSeen,
      }));

      expect(find.text('Sara'), findsOneWidget);
      expect(find.textContaining('last seen on'), findsOneWidget);
    });

    testWidgets('does not reveal a timestamp when privacy hides presence',
        (tester) async {
      await tester.pumpWidget(host({
        'id': 45,
        'display_name': 'Alex',
        'is_online': 0,
        'last_seen_at': null,
      }));

      expect(find.text('offline'), findsOneWidget);
      expect(find.textContaining('last seen'), findsNothing);
    });
  });
}
