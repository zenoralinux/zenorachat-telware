import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';

void main() {
  group('ForwardOrigin', () {
    test('parses a user origin without treating it as a source room', () {
      final origin = ForwardOrigin.fromMap(<String, dynamic>{
        'type': 'user',
        'id': 42,
        'user_id': 42,
        'room_id': 0,
        'name': 'Milad',
        'username': 'milad',
        'avatar_path': 'avatars/milad.jpg',
        'is_verified': 1,
        'can_open': true,
      });

      expect(origin.type, 'user');
      expect(origin.id, 42);
      expect(origin.userId, 42);
      expect(origin.roomId, 0);
      expect(origin.name, 'Milad');
      expect(origin.username, 'milad');
      expect(origin.avatarPath, 'avatars/milad.jpg');
      expect(origin.isVerified, isTrue);
      expect(origin.canOpen, isTrue);
    });

    test('parses channel identity without exposing publisher as user', () {
      final origin = ForwardOrigin.fromMap(<String, dynamic>{
        'type': 'channel',
        'id': 87,
        'user_id': 0,
        'room_id': 87,
        'name': 'Zenora News',
        'username': 'zenoranews',
        'can_open': true,
      });

      expect(origin.type, 'channel');
      expect(origin.id, 87);
      expect(origin.userId, 0);
      expect(origin.roomId, 87);
    });

    test('keeps canonical source identifiers through copyWith, outside Hive map', () {
      final origin = ForwardOrigin.fromMap(<String, dynamic>{
        'type': 'channel',
        'id': 87,
        'room_id': 87,
        'name': 'Zenora News',
        'can_open': true,
      });
      final message = MessageModel(
        senderId: '5',
        messageType: MessageType.forward,
        messageContentType: MessageContentType.text,
        content: TextContent('Forwarded body'),
        timestamp: DateTime.utc(2026, 12, 17),
        id: '950',
        userStates: <String, MessageState>{},
        isForward: true,
        forwardedFromMessageId: 125,
        forwardedFromSourceRoomId: 87,
        forwardedFromSourceRoomType: 'channel',
        forwardContent: 'Forwarded body',
        forwardOrigin: origin,
      );

      final copied = message.copyWith();
      expect(copied.forwardedFromMessageId, 125);
      expect(copied.forwardedFromSourceRoomId, 87);
      expect(copied.forwardedFromSourceRoomType, 'channel');
      expect(copied.forwardContent, 'Forwarded body');
      expect(copied.forwardOrigin, origin);

      final persisted = copied.toMap(forSender: true);
      expect(persisted.containsKey('forward_origin'), isFalse);
      expect(persisted.containsKey('forwardedFromMessageId'), isFalse);
    });
  });
}
