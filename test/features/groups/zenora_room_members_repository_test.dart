import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';

void main() {
  group('Zenora member and administrator permission contract', () {
    test('member filter accepts only supported server filters', () {
      expect(ZenoraRoomMembersRepository.normalizeMemberFilter('admins'), 'admins');
      expect(ZenoraRoomMembersRepository.normalizeMemberFilter('online'), 'online');
      expect(ZenoraRoomMembersRepository.normalizeMemberFilter('muted'), 'muted');
      expect(ZenoraRoomMembersRepository.normalizeMemberFilter('banned'), 'banned');
      expect(ZenoraRoomMembersRepository.normalizeMemberFilter('unknown'), 'all');
    });

    test('delegated moderators cannot target room administrators', () {
      expect(
        ZenoraRoomMembersRepository.canModerateMember(
          permissions: {'can_ban': 1},
          target: {'is_room_admin': 1},
          actorIsSuper: false,
          roomType: 'group',
        ),
        isFalse,
      );
    });

    test('owners and site administrators are immutable moderation targets', () {
      for (final target in [
        {'is_owner': 1},
        {'is_site_admin': 1},
      ]) {
        expect(
          ZenoraRoomMembersRepository.canModerateMember(
            permissions: {'can_ban': 1, 'can_mute': 1},
            target: target,
            actorIsSuper: true,
            roomType: 'group',
          ),
          isFalse,
        );
      }
    });

    test('ban and mute capabilities are room-type aware', () {
      expect(
        ZenoraRoomMembersRepository.canModerateMember(
          permissions: {'can_ban': 1},
          target: {},
          actorIsSuper: false,
          roomType: 'channel',
        ),
        isTrue,
      );
      expect(
        ZenoraRoomMembersRepository.canModerateMember(
          permissions: {'can_mute': 1},
          target: {},
          actorIsSuper: false,
          roomType: 'channel',
        ),
        isFalse,
      );
      expect(
        ZenoraRoomMembersRepository.canModerateMember(
          permissions: {'can_mute': 1},
          target: {},
          actorIsSuper: false,
          roomType: 'group',
        ),
        isTrue,
      );
    });

    test('member-list visibility follows the Web endpoint access policy', () {
      expect(
        ZenoraRoomMembersRepository.canViewMembers({
          'type': 'group',
          'is_member': 1,
          'can_manage': 0,
        }),
        isTrue,
      );
      expect(
        ZenoraRoomMembersRepository.canViewMembers({
          'type': 'group',
          'is_member': 0,
          'can_manage': 0,
        }),
        isFalse,
      );
      expect(
        ZenoraRoomMembersRepository.canViewMembers({
          'type': 'channel',
          'can_manage': 0,
          'my_permissions': {'can_invite_users': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomMembersRepository.canViewMembers({
          'type': 'channel',
          'can_manage': 0,
          'my_permissions': {'is_room_admin': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomMembersRepository.canViewMembers({
          'type': 'channel',
          'can_manage': 0,
          'my_permissions': {},
        }),
        isFalse,
      );
    });

    test('delegated actor cannot dismiss an admin with stronger rights', () {
      expect(
        ZenoraRoomMembersRepository.canRemoveAdminTarget(
          target: {'can_manage_admins': 1, 'can_ban': 1},
          actorPermissions: {'can_manage_admins': 1, 'can_ban': 1},
          actorIsSuper: false,
          roomType: 'group',
        ),
        isTrue,
      );
      expect(
        ZenoraRoomMembersRepository.canRemoveAdminTarget(
          target: {'can_manage_admins': 1, 'can_ban': 1},
          actorPermissions: {'can_manage_admins': 1, 'can_ban': 0},
          actorIsSuper: false,
          roomType: 'group',
        ),
        isFalse,
      );
      expect(
        ZenoraRoomMembersRepository.canRemoveAdminTarget(
          target: {'can_mute': 1},
          actorPermissions: {'can_mute': 0},
          actorIsSuper: false,
          roomType: 'channel',
        ),
        isTrue,
      );
    });

    test('room owner and site-admin records cannot be managed as delegated admins', () {
      expect(
        ZenoraRoomMembersRepository.canManageAdminTarget({'is_owner': 1}),
        isFalse,
      );
      expect(
        ZenoraRoomMembersRepository.canManageAdminTarget({'is_site_admin': 1}),
        isFalse,
      );
      expect(
        ZenoraRoomMembersRepository.canManageAdminTarget({'is_room_admin': 1}),
        isTrue,
      );
    });
  });
}
