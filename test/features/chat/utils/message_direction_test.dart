import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/message_direction.dart';

void main() {
  group('Zenora channel message direction', () {
    test('a channel owner sees their own channel post as incoming', () {
      expect(isZenoraMessageOutgoing(
        roomType: ChatType.channel,
        senderId: '42',
        currentUserId: '42',
      ), isFalse);
    });

    test('channel posts are incoming for another subscriber too', () {
      expect(isZenoraMessageOutgoing(
        roomType: ChatType.channel,
        senderId: '17',
        currentUserId: '42',
      ), isFalse);
    });

    test('ordinary group and private messages still follow sender identity', () {
      for (final roomType in <ChatType>[ChatType.group, ChatType.private]) {
        expect(isZenoraMessageOutgoing(
          roomType: roomType,
          senderId: '42',
          currentUserId: '42',
        ), isTrue);
        expect(isZenoraMessageOutgoing(
          roomType: roomType,
          senderId: '17',
          currentUserId: '42',
        ), isFalse);
      }
    });

    test('channel-to-group mirror remains incoming even if original sender is me', () {
      expect(isZenoraMessageOutgoing(
        roomType: ChatType.group,
        senderId: '42',
        currentUserId: '42',
        isChannelGroupMirror: true,
      ), isFalse);
    });

    test('sender avatars are limited to incoming group messages', () {
      bool visible({
        required ChatType roomType,
        bool isSystemMessage = false,
        bool isOutgoingMessage = false,
      }) {
        return shouldShowMessageSenderAvatar(
          roomType: roomType,
          isSystemMessage: isSystemMessage,
          currentUserId: '42',
          isOutgoingMessage: isOutgoingMessage,
        );
      }

      expect(visible(roomType: ChatType.channel), isFalse);
      expect(visible(roomType: ChatType.group), isTrue);
      expect(visible(roomType: ChatType.group, isOutgoingMessage: true), isFalse);
      expect(visible(roomType: ChatType.group, isSystemMessage: true), isFalse);
      expect(
        shouldShowMessageSenderAvatar(
          roomType: ChatType.group,
          isSystemMessage: false,
          currentUserId: '',
          isOutgoingMessage: false,
        ),
        isFalse,
      );
    });
  });
}
