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
    test('Change Info requires the nested delegated permission snapshot', () {
      final delegatedPage = ZenoraRoomAdminPage.fromJson({
        'room_id': 17,
        'view': 'admins',
        'admins': [
          {'id': 42, 'can_manage_info': 1},
        ],
        'my_permissions': {'can_manage_info': 1},
      });

      expect(delegatedPage.myPermissions['can_manage_info'], 1);
      expect(
        ZenoraRoomMembersRepository.canEditAdminPermission(
          actorPermissions: delegatedPage.myPermissions,
          actorIsSuper: false,
          permission: 'can_manage_info',
        ),
        isTrue,
      );

      final noGrantPage = ZenoraRoomAdminPage.fromJson({
        'room_id': 17,
        'view': 'admins',
        'admins': const [],
        // A root-level legacy field must not grant delegated authority.
        'can_manage_info': 1,
        'my_permissions': <String, dynamic>{},
      });
      expect(
        ZenoraRoomMembersRepository.canEditAdminPermission(
          actorPermissions: noGrantPage.myPermissions,
          actorIsSuper: false,
          permission: 'can_manage_info',
        ),
        isFalse,
      );
    });

    test('Change Info can be managed by owner/site-super, not guessed keys', () {
      expect(
        ZenoraRoomMembersRepository.canEditAdminPermission(
          actorPermissions: const <String, dynamic>{},
          actorIsSuper: true,
          permission: 'can_manage_info',
        ),
        isTrue,
      );
      expect(
        ZenoraRoomMembersRepository.canEditAdminPermission(
          actorPermissions: const <String, dynamic>{'can_manage_info': 0},
          actorIsSuper: false,
          permission: 'can_manage_info',
        ),
        isFalse,
      );
      expect(
        ZenoraRoomMembersRepository.canEditAdminPermission(
          actorPermissions: const <String, dynamic>{'can_manage_admins': 1},
          actorIsSuper: false,
          permission: 'can_change_visibility',
        ),
        isFalse,
      );
    });

    test('delegated admin cannot dismiss a target with stronger Change Info rights', () {
      expect(
        ZenoraRoomMembersRepository.canRemoveAdminTarget(
          target: const <String, dynamic>{'can_manage_info': 1},
          actorPermissions: const <String, dynamic>{'can_manage_info': 0},
          actorIsSuper: false,
          roomType: 'group',
        ),
        isFalse,
      );
      expect(
        ZenoraRoomMembersRepository.canRemoveAdminTarget(
          target: const <String, dynamic>{'can_manage_info': 1},
          actorPermissions: const <String, dynamic>{'can_manage_info': 1},
          actorIsSuper: false,
          roomType: 'group',
        ),
        isTrue,
      );
    });

  });
}
