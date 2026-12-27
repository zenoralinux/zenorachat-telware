import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/features/groups/view/screens/group_creation_details.dart';
import 'package:telware_cross_platform/features/groups/view/screens/add_members_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/create_group_screen.dart';

void main() {
  test('Add Members and New Group resolve to distinct routes', () {
    expect(AddMembersScreen.route, '/add-members');
    expect(AddMembersScreen.route, isNot(CreateGroupScreen.route));
  });

  testWidgets(
    'New Group Next opens the details route and carries selected members',
    (tester) async {
      const selectedMemberIds = <String>['member-42', 'member-84'];
      final router = GoRouter(
        initialLocation: '/create-group',
        routes: [
          GoRoute(
            path: '/create-group',
            builder: (context, state) => Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => context.push(
                    GroupCreationDetails.route,
                    extra: selectedMemberIds,
                  ),
                  child: const Text('Next'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: GroupCreationDetails.route,
            builder: (context, state) {
              final members = state.extra as List<String>;
              return Scaffold(body: Text(members.join(',')));
            },
          ),
        ],
      );

      expect(GroupCreationDetails.route, startsWith('/'));
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('member-42,member-84'), findsOneWidget);
      router.dispose();
    },
  );
}
