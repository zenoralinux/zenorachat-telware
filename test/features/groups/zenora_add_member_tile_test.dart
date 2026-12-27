import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/groups/view/widget/zenora_add_member_tile.dart';

void main() {
  Widget host(Map<String, dynamic> user, {bool selected = false}) {
    return MaterialApp(
      home: Scaffold(
        body: ZenoraAddMemberTile(
          user: user,
          selected: selected,
          showDivider: false,
          onTap: () {},
        ),
      ),
    );
  }

  group('ZenoraAddMemberTile', () {
    testWidgets('shows Online and selection state with the shared member row',
        (tester) async {
      await tester.pumpWidget(host({
        'id': 42,
        'display_name': 'Mina',
        'is_online': 1,
        'last_seen_at': '2020-01-01 10:00:00',
        'is_verified': 1,
      }, selected: true));

      expect(find.text('Mina'), findsOneWidget);
      expect(find.text('online'), findsOneWidget);
      expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('shows last-seen status when the API supplies it',
        (tester) async {
      final lastSeen = DateTime.now()
          .subtract(const Duration(days: 1))
          .toUtc()
          .toIso8601String();
      await tester.pumpWidget(host({
        'id': 43,
        'display_name': 'Reza',
        'is_online': 0,
        'last_seen_at': lastSeen,
      }));

      expect(find.text('Reza'), findsOneWidget);
      expect(find.textContaining('last seen on'), findsOneWidget);
    });

    testWidgets('does not reveal a timestamp when privacy hides presence',
        (tester) async {
      await tester.pumpWidget(host({
        'id': 44,
        'display_name': 'Sara',
        'is_online': 0,
        'last_seen_at': null,
      }));

      expect(find.text('offline'), findsOneWidget);
      expect(find.textContaining('last seen'), findsNothing);
    });

    testWidgets('online subtitle uses the app presence color', (tester) async {
      await tester.pumpWidget(host({
        'id': 45,
        'display_name': 'Alex',
        'is_online': 1,
      }));

      final subtitle = tester.widget<Text>(find.text('online'));
      expect(subtitle.style?.color, Palette.valid);
    });
  });
}
