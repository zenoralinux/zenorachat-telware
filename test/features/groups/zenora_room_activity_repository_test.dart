import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_activity_repository.dart';

void main() {
  group('Zenora Recent Actions contract', () {
    test('only room administrators and site admins can open the log', () {
      expect(
        ZenoraRoomActivityRepository.canViewRecentActions({
          'is_member': 1,
          'my_permissions': {'is_super': 1, 'is_room_admin': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomActivityRepository.canViewRecentActions({
          'is_member': 1,
          'my_permissions': {'is_super': 0, 'is_room_admin': 1},
        }),
        isTrue,
      );
      expect(
        ZenoraRoomActivityRepository.canViewRecentActions({
          'is_member': 1,
          'my_permissions': {'is_super': 0, 'is_room_admin': 0},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomActivityRepository.canViewRecentActions({
          'is_member': 0,
          'my_permissions': {'is_super': 0, 'is_room_admin': 1},
        }),
        isFalse,
      );
      expect(
        ZenoraRoomActivityRepository.canViewRecentActions({
          'is_member': 1,
          'is_banned': 1,
          'my_permissions': {'is_super': 0, 'is_room_admin': 1},
        }),
        isFalse,
      );
    });

    test('event filters encode all, none and selected event types correctly', () {
      expect(
        ZenoraRoomActivityRepository.encodeEventTypes(null),
        isNull,
      );
      expect(
        ZenoraRoomActivityRepository.encodeEventTypes(
          ZenoraRoomActivityRepository.allEventTypes.toSet(),
        ),
        isNull,
      );
      expect(
        ZenoraRoomActivityRepository.encodeEventTypes(<String>{}),
        'none',
      );
      expect(
        ZenoraRoomActivityRepository.encodeEventTypes(
          <String>{'admin.added', 'room.photo_changed', 'unknown.event'},
        ),
        'admin.added,room.photo_changed',
      );
      expect(
        ZenoraRoomActivityRepository.allEventTypes.length,
        19,
      );
    });

    test('administrator filter encodes unique positive ids', () {
      expect(
        ZenoraRoomActivityRepository.encodeActorIds(null),
        isNull,
      );
      expect(
        ZenoraRoomActivityRepository.encodeActorIds(<int>{}),
        'none',
      );
      expect(
        ZenoraRoomActivityRepository.encodeActorIds(<int>{9, -1, 4, 9, 0}),
        '4,9',
      );
    });

    test('activity page maps audit records and pagination metadata', () {
      final page = ZenoraRoomActivityPage.fromJson({
        'ok': true,
        'room_id': 87,
        'retention_hours': 48,
        'limit': 30,
        'has_more': 1,
        'next_cursor': 412,
        'items': [
          {
            'id': 418,
            'room_id': 87,
            'event_type': 'admin.updated',
            'actor_user_id': 3,
            'actor_name': 'Moderator',
            'actor_username': 'mod',
            'target_user_id': 7,
            'target_name': 'Member',
            'summary': 'Administrator rights changed',
            'previous_data': {'can_ban': 0},
            'new_data': {'can_ban': 1},
            'event_data': {'source': 'admin-management'},
            'message_snapshot': {},
            'created_at': '2026-12-13 12:30:00',
          },
          {
            'id': 0,
            'event_type': 'invalid',
          },
        ],
      });

      expect(page.roomId, 87);
      expect(page.retentionHours, 48);
      expect(page.limit, 30);
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 412);
      expect(page.items, hasLength(1));
      expect(page.items.single.eventType, 'admin.updated');
      expect(page.items.single.actorName, 'Moderator');
      expect(page.items.single.targetName, 'Member');
      expect(page.items.single.previousData['can_ban'], 0);
      expect(page.items.single.newData['can_ban'], 1);
    });

    test('actor filter rows keep user id, display name and avatar path', () {
      final actor = ZenoraRoomActivityActor.fromJson({
        'actor_user_id': 12,
        'actor_name': 'Room Owner',
        'actor_username': 'owner',
        'actor_avatar_path': '/uploads/owner.jpg',
      });

      expect(actor.id, 12);
      expect(actor.name, 'Room Owner');
      expect(actor.username, 'owner');
      expect(actor.avatarPath, '/uploads/owner.jpg');
    });
  });
}
