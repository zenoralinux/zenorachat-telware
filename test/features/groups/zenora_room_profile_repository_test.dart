import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_profile_repository.dart';

void main() {
  group('Zenora room profile management', () {
    test('only server-authorized can_manage grants profile editing', () {
      expect(
        ZenoraRoomProfileRepository.canManageRoom(<String, dynamic>{
          'can_manage': 1,
          'my_permissions': <String, dynamic>{
            'can_manage_admins': 1,
          },
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canManageRoom(<String, dynamic>{
          'can_manage': 0,
          'my_permissions': <String, dynamic>{
            'is_room_admin': 1,
            'can_manage_admins': 1,
          },
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canManageRoom(<String, dynamic>{
          'can_manage': false,
          'owner_user_id': 10,
        }),
        isFalse,
      );
    });

    test('site owner/member add policy follows the web permission payload', () {
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 1,
          'my_permissions': <String, dynamic>{'is_super': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 1,
          'my_permissions': <String, dynamic>{'can_invite_users': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 0,
          'is_banned': 0,
          'my_permissions': <String, dynamic>{'can_invite_users': 1},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 1,
          'is_banned': 1,
          'my_permissions': <String, dynamic>{'can_invite_users': 1},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'channel',
          'is_member': 1,
          'my_permissions': <String, dynamic>{'is_room_admin': 1},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'group',
          'is_member': 1,
          'is_banned': 0,
          'chat_permissions': <String, dynamic>{'allow_member_add': 1},
          'my_permissions': <String, dynamic>{},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'group',
          'is_member': 1,
          'is_banned': 1,
          'chat_permissions': <String, dynamic>{'allow_member_add': 1},
          'my_permissions': <String, dynamic>{},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomProfileRepository.canAddMembers(<String, dynamic>{
          'type': 'group',
          'is_member': 1,
          'is_banned': 0,
          'chat_permissions': <String, dynamic>{'allow_member_add': 0},
          'my_permissions': <String, dynamic>{},
        }),
        isFalse,
      );
    });
  });
}
