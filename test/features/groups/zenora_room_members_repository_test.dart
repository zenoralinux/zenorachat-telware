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
