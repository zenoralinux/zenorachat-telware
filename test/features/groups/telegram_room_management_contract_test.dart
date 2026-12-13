import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/features/groups/view/screens/invite_links_screen.dart';
import 'package:telware_cross_platform/features/groups/view/screens/members_screen.dart';

void main() {
  test('Invite Links is a dedicated page, separate from Members', () {
    expect(InviteLinksScreen.route, '/invite-links');
    expect(Routes.inviteLinksScreen, InviteLinksScreen.route);
    expect(MembersScreen.route, '/members-screen');
    expect(Routes.membersScreen, MembersScreen.route);
    expect(Routes.inviteLinksScreen, isNot(Routes.membersScreen));
  });
}
